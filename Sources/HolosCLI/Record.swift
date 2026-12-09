import ArgumentParser
import Darwin
import Foundation
import HolosAudio
import HolosCore
import HolosMeeting
import HolosStorage

struct Record: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Record microphone and system audio with a growing local transcript.",
        subcommands: [
            Start.self,
            Status.self,
            Stop.self,
            Pause.self,
            Resume.self,
            Marker.self,
        ])

    struct Start: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Start a foreground recording. Ctrl-C saves and stops.",
            discussion: """
                Exits 0 when the recording was saved, 1 when it failed or its transcription needs a retry (including \
                10 minutes without audio), and 3 when the audio was saved but the recording stopped by itself (low \
                disk, a long sleep, or a 6-hour pause) or speaker labelling was skipped or failed. The reason is \
                printed on stderr.

                Meetings started from Voice is Local record the system default input and system audio with \
                --others-in-room (--source mic --microphone default when system audio is off in Settings › Meetings \
                or not allowed), and with --screen display (every display) when "Capture screen" is checked in the \
                start panel. The defaults here are unchanged for scripts. With mic+system, speaker \
                labelling leaves the microphone's echo of the system audio out of the labelled transcript.
                """)
        @Option(help: "Session display name (default: Meeting).") var name: String?
        /// The app's start panel passes it when the user left the name it suggested: the Meetings list may then show a
        /// generated title instead (docs/meeting/titles-summaries.md §4.17).
        @Flag(help: .hidden) var defaultName = false
        @Option(help: """
            Audio sources: mic (the built-in microphone unless --microphone default), system, or mic+system (the \
            system default input, such as a headset, and system audio).
            """)
        var source: AudioSource = .microphoneAndSystem
        @OptionGroup var recognition: RecognitionOptions
        @OptionGroup var meetingLanguages: MeetingLanguageOptions
        @Option(help: "Session output root (default: HOLOS_DATA_DIR or Application Support/Holos/Sessions).") var directory: String?
        @Option(help: "Automatically stop after this many seconds.") var duration: Double?
        @Flag(help: "Save audio without running speech recognition.") var recordOnly = false
        @Flag(help: .hidden) var exportAudio = false
        @Flag(help: .hidden) var noMicrophonePrompt = false
        @Flag(help: "Skip post-processing (speaker labels) after the recording.") var noPostprocess = false
        @Option(help: "Capture system audio only from this running application bundle ID.") var app: String?
        @Option(help: "The new session's ID, a UUID; no session with this ID may exist yet.") var sessionId: String?
        @Flag(help: "Do not print finalized phrases while recording.") var noLiveText = false
        @Flag(help: "In a mic+system call, also label speakers on the microphone track because others share the room.")
        var othersInRoom = false
        @Option(help: """
            The input the microphone track records: built-in (the default with --source mic) or default (the \
            system default input; the default with mic+system).
            """)
        var microphone: String?
        @Option(help: "How many people are expected to speak (1-20), a hint for speaker labelling.") var expectedSpeakers: Int?
        @Option(help: "A JSON file of names and terms to recognize ({\"schemaVersion\": 1, \"strings\": [...]}); it is deleted once read.")
        var vocabularyFile: String?
        enum Screen: String, ExpressibleByArgument, CaseIterable { case off, display, main }
        @Option(help: """
            Capture the screen for on-device OCR after the recording (slides, shared screens): display (every \
            connected display, without Voice is Local's own windows; needs Screen Recording permission), main (the \
            main display only), or off. The displays are chosen when the capture starts and again whenever it \
            restarts (after a pause, sleep, or an audio device change), so a display connected later, or a new main \
            display, is captured from then on. Changed frames only, at most one every two seconds per display; \
            deleted with the meeting audio.
            """)
        var screen: Screen = .off

        mutating func validate() throws {
            if exportAudio && !recordOnly { throw ValidationError("--export-audio requires --record-only.") }
            if let duration, !duration.isFinite || duration <= 0 { throw ValidationError("Duration must be positive and finite.") }
            if source == .microphone, app != nil { throw ValidationError("--app applies to system audio, not mic-only recording.") }
            if othersInRoom, source != .microphoneAndSystem {
                throw ValidationError("--others-in-room applies only to --source mic+system.")
            }
            if let microphone {
                guard MicrophoneSelection(argument: microphone) != nil else {
                    throw ValidationError("--microphone must be default or built-in.")
                }
                if source == .system { throw ValidationError("--microphone applies to recordings with the microphone.") }
            }
            if let sessionId, UUID(uuidString: sessionId) == nil {
                throw ValidationError("--session-id must be a UUID, like \(UUID().uuidString).")
            }
            if let expectedSpeakers, !(1...20).contains(expectedSpeakers) {
                throw ValidationError("--expected-speakers must be between 1 and 20.")
            }
            try meetingLanguages.validate(with: recognition)
        }

        @MainActor mutating func run() async throws {
            let vocabulary = try readVocabulary()
            // Decision 9 (docs/meeting/recorder.md §4.12): mic records the built-in microphone (unless --microphone
            // default) and refuses to start without it ("The built-in microphone is unavailable. Open the lid and try
            // again."); mic+system records the system default input, and without any input device system audio alone.
            // With --languages, the first is transcribed live, and every one again after the recording (docs/meeting/languages.md §4.14).
            let (locale, languages) = exportAudio ? (RecordingOptions.audioOnlyLocale, [])
                : await meetingLanguages.resolved(recognition)
            var options = RecordingOptions(name: name ?? "Meeting", source: source, locale: locale,
                                           backend: recognition.backend, root: directory.map(fileURL) ?? HolosPaths.sessions,
                                           duration: duration, recordOnly: recordOnly, applicationBundleID: app,
                                           vocabulary: vocabulary, sessionID: sessionId, othersInRoom: othersInRoom,
                                           expectedSpeakers: expectedSpeakers, liveText: !noLiveText,
                                           microphone: microphone.flatMap(MicrophoneSelection.init(argument:))
                                               ?? RecordingOptions.microphone(for: source),
                                           languages: languages,
                                           screen: ScreenCaptureTarget(rawValue: screen.rawValue),
                                           nameSource: name == nil || defaultName ? .default : .user,
                                           exportAudio: exportAudio)
            options.allowMicrophonePrompt = !noMicrophonePrompt
            let dependencies = RecordingDependencies.live(stop: SignalStopController(), reporter: ConsoleReporter(),
                postProcess: noPostprocess || recordOnly ? nil : recordingPostProcessHook())
            let outcome = try await RecordingWorkflow.run(options, dependencies: dependencies)
            if let record = outcome.postProcessing, record.state == .failed || record.state == .partial,
               let message = record.message {
                Console.error(message)
            }
            Console.error("Saved \(outcome.directory.path)")
            if let warning = outcome.audioFileWarning { Console.error(warning) }
            // docs/conventions.md §1.4: 1 for failures (as before), 3 for saved audio with a warning.
            if !outcome.transcriptErrors.isEmpty {
                throw HolosError.incomplete("Audio saved; transcription needs retry: \(outcome.transcriptErrors.joined(separator: "; ")).")
            }
            if outcome.stopReason == .captureFailed {
                throw HolosError.incomplete("Audio stayed unavailable for 10 minutes, so the recording ended. The audio recorded before that is saved.")
            }
            if let explanation = Self.automaticStopExplanation(outcome.stopReason) {
                Console.error(explanation)
                throw ExitCode(3)
            }
            if let state = outcome.postProcessing?.state, state == .failed || state == .partial {
                throw ExitCode(3)
            }
            if outcome.audioFileWarning != nil { throw ExitCode(3) }
        }

        static func automaticStopExplanation(_ reason: StopReason) -> String? {
            switch reason {
            case .diskLow: "The recording stopped because free disk space fell below 500 MB; the audio up to then is saved."
            case .sleepTimeout: "The recording ended where the Mac went to sleep for 15 minutes or more."
            case .pauseTimeout: "The recording ended after staying paused for 6 hours."
            default: nil
            }
        }

        /// The vocabulary the app hands over (docs/meeting/recorder.md §4.12). The file holds private names, so once it
        /// is opened and verified as a regular file it is unlinked, whether or not it could be used; a folder,
        /// symbolic link, or other entry at the path is refused and left untouched (`VocabularyFile.consume`).
        private func readVocabulary() throws -> [String] {
            guard let vocabularyFile else { return [] }
            do {
                return try VocabularyFile.consume(fileURL(vocabularyFile))
            } catch HolosError.invalidInput(let message) {
                throw ValidationError(message)
            }
        }

        /// Post-processing after the recording, told how the recording stopped so a `diskLow` stop skips rendering.
        private func recordingPostProcessHook() -> PostProcessHook {
            { session, lease, progress in
                let reason = RecordingWorkflow.recordedStopReason(session: session)
                return await makePostProcessHook(options: PostProcessingOptions(stopReason: reason))(session, lease, progress)
            }
        }
    }

    struct Status: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "List saved and currently recording sessions.")
        @Option(help: "Session output root.") var directory: String?
        @Flag(help: "Print the sessions as JSON.") var json = false

        struct Entry: Encodable {
            var id: String
            var status: String
            var name: String
            var chunks: Int
            var phase: RecorderPhase?
            var elapsedSeconds: Double?
        }

        mutating func run() throws {
            let root = directory.map(fileURL) ?? HolosPaths.sessions
            // The catalog's state: a recorder that died shows as interrupted, a folder whose manifest cannot be read
            // as damaged (docs/meeting/recorder.md §5.6). Newest first.
            var entries: [Entry] = []
            for summary in SessionCatalog.list(root: root) {
                var entry = Entry(id: summary.id, status: summary.state.rawValue, name: summary.name,
                                  chunks: summary.chunkCount)
                if summary.liveness == .capturing || summary.liveness == .processing,
                   let recorder = try? RecorderChannel.readStatus(session: summary.directory) {
                    entry.phase = recorder.phase
                    entry.elapsedSeconds = recorder.elapsedSeconds
                }
                entries.append(entry)
            }
            guard !entries.isEmpty else {
                if json { Console.output("[]") } else { Console.output("No sessions yet.") }
                return
            }
            if json {
                try Console.json(entries)
                return
            }
            for entry in entries {
                var line = "\(entry.id)\t\(entry.status)\t\(entry.name)\t\(entry.chunks) saved chunks"
                if let phase = entry.phase {
                    line += "\tphase=\(phase.rawValue) elapsed=\(Self.clock(entry.elapsedSeconds ?? 0))"
                }
                Console.output(line)
            }
        }

        /// h:mm:ss.
        static func clock(_ seconds: Double) -> String {
            let total = seconds.isFinite ? Int(max(0, min(seconds, 1e9))) : 0
            return String(format: "%d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60)
        }
    }

    struct Stop: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Ask a running recorder to stop and save, by exact session ID.")
        @Argument(help: "The session ID from voiceislocal record status.") var sessionID: String
        @Option(help: "Session output root.") var directory: String?
        @Flag(help: "Do not wait for the recorder to confirm the request.") var noWait = false
        mutating func run() async throws {
            try await RecorderControl.send(.stop, sessionID: sessionID, directory: directory, noWait: noWait)
        }
    }
}
