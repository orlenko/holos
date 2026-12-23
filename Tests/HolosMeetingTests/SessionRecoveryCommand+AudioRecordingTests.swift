import AVFoundation
import Foundation
import HolosAudio
import HolosCore
@testable import HolosMeeting
import HolosSpeakers
import HolosStorage
import HolosTestSupport
import Testing

struct AudioRecordingTranscriptionTests {
    @Test(.timeLimit(.minutes(1)), arguments: [false, true])
    func explicitTranscriptionUsesTheChosenLocaleAndKeepsTheRecording(hasMediaFile: Bool) async throws {
        let temp = try TemporaryDirectory("audio-recording-transcription", permissions: 0o700)
        defer { temp.remove() }
        let session = try await Self.recording(in: temp.url)
        let media = SessionPaths.audioRecording(session)
        let fixture = Data("existing shareable file".utf8)
        if hasMediaFile { try AtomicFile.create(fixture, at: media) }
        let before = try SessionArchive.readManifest(at: session)
        let factory = FakeSpeechFactory([FakeSpeechScript(segments: [
            TranscriptSegment(start: 0, end: 0.75, text: "Un exemple.")
        ])])
        let backend = SharedValue<SpeechBackend?>(nil)
        let language = SharedValue<String?>(nil)
        let request = SessionRecoveryCommand.Request(session: session, recordingLocale: "fr-CA")
        let outcome = try await SessionRecoveryCommand.run(request, voiceSamples: .none, diarizer: nil,
            makeSpeech: { locale, speechBackend, strings, update in
                language.set(locale)
                backend.set(speechBackend)
                return try await factory.factory(locale, speechBackend, strings, update)
            }, freeSpace: FixedFreeSpace(.max))
        let current = try #require(try SessionFiles.currentTranscript(session: session))
        #expect(outcome.exitCode == 0)
        #expect(language.value == "fr-CA")
        #expect(backend.value == .speech)
        #expect(current.locale == "fr-CA")
        #expect(current.segments.map(\.text) == ["Un exemple."])
        #expect(FileManager.default.fileExists(atPath: SessionPaths.export("md", in: session).path))
        let saved = try SessionArchive.readManifest(at: session)
        #expect(saved.chunks == before.chunks)
        #expect(saved.locale == "fr-CA")
        #expect(saved.backend == .speech)
        if hasMediaFile { #expect(try Data(contentsOf: media) == fixture) }
        #expect(AudioCleanupPolicy.audioNeeded(session: session, transcriptID: current.id) == "it is a saved audio recording")
        #expect(!SessionDeepTranscribeCommand.canTranscribeAutomatically(session: session))
        await #expect(throws: HolosError.self) {
            try await SessionRecoveryCommand.run(request, voiceSamples: .none, diarizer: nil,
                                                  makeSpeech: FakeSpeechFactory().factory)
        }
        #expect(try SessionArchive.currentTranscriptID(at: session) == current.id)
        let replay = FakeSpeechFactory([FakeSpeechScript(segments: current.segments)])
        let forced = SessionRecoveryCommand.Request(session: session, postProcess: false, force: true)
        let rebuilt = try await SessionRecoveryCommand.run(forced, voiceSamples: .none, diarizer: nil,
            makeSpeech: { locale, backend, strings, update in
                #expect(locale == "fr-CA")
                return try await replay.factory(locale, backend, strings, update)
            })
        #expect(rebuilt.exitCode == 0)
        #expect(try SessionFiles.currentTranscript(session: session)?.locale == "fr-CA")
        if hasMediaFile { #expect(try Data(contentsOf: media) == fixture) }
    }

    @Test(.timeLimit(.minutes(1)))
    func silenceLeavesTheRecordingAvailableToTranscribeAgain() async throws {
        let temp = try TemporaryDirectory("audio-recording-silence", permissions: 0o700)
        defer { temp.remove() }
        let session = try await Self.recording(in: temp.url)
        let request = SessionRecoveryCommand.Request(session: session, recordingLocale: "en-CA")
        await #expect(throws: HolosError.self) {
            try await SessionRecoveryCommand.run(request, voiceSamples: .none, diarizer: nil,
                                                  makeSpeech: FakeSpeechFactory().factory)
        }
        #expect(try SessionArchive.readManifest(at: session).status == ArchiveStatus.audioOnly)
        #expect(try SessionArchive.readManifest(at: session).locale == "en-US")
        #expect(try SessionArchive.currentTranscriptID(at: session) == nil)
    }

    /// How a Record Audio recorder can leave its session: killed while capturing, killed after it, or stopped by an
    /// error. Its status.json says no track was transcribed.
    enum Ending: CaseIterable {
        case capturing, saving, failed, unfinished

        var status: String? {
            switch self {
            case .capturing: nil
            case .saving: ArchiveStatus.processing
            case .failed: ArchiveStatus.incomplete
            case .unfinished: ArchiveStatus.transcriptionIncomplete
            }
        }
    }

    @Test(.timeLimit(.minutes(1)), arguments: Ending.allCases)
    func anInterruptedRecordingIsSavedAsAudioAndNeverTranscribed(ending: Ending) async throws {
        let temp = try TemporaryDirectory("audio-recording-interrupted", permissions: 0o700)
        defer { temp.remove() }
        let session = try await Self.stoppedRecording(in: temp.url, ending: ending)
        for _ in 1...2 {
            let outcome = try await Self.recover(session)
            #expect(outcome.exitCode == 0)
            #expect(outcome.rebuild == nil)
            #expect(outcome.status == ArchiveStatus.audioOnly)
            #expect(try SessionArchive.currentTranscriptID(at: session) == nil)
        }
        let duration = try await AVURLAsset(url: SessionPaths.audioRecording(session)).load(.duration).seconds
        #expect(duration >= 0.99)
        let summary = SessionCatalog.summary(session: session)
        #expect(summary.state == .audioOnly && summary.hasAudioRecordingFile)
        #expect(!MeetingActionPolicy.recovers(summary))
    }

    @Test(.timeLimit(.minutes(1)))
    func recoveringAgainMakesTheFileAFailedExportDidNot() async throws {
        let temp = try TemporaryDirectory("audio-recording-export-again", permissions: 0o700)
        defer { temp.remove() }
        let session = try await Self.stoppedRecording(in: temp.url, ending: .capturing)
        let file = SessionPaths.audioRecording(session)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        let failed = try await Self.recover(session)
        #expect(failed.exitCode == 3)
        #expect(failed.warnings.count == 1)
        #expect(failed.status == ArchiveStatus.audioOnly, "The audio is saved whatever became of the file.")
        #expect(!SessionCatalog.summary(session: session).hasAudioRecordingFile)
        try FileManager.default.removeItem(at: file)
        let again = try await Self.recover(session)
        #expect(again.exitCode == 0)
        #expect(SessionCatalog.summary(session: session).hasAudioRecordingFile)
    }

    /// The recorder was killed before it wrote status.json or any audio; only meeting.json says what it was.
    @Test(.timeLimit(.minutes(1)))
    func aRecordingThatSavedNoAudioIsNotTurnedIntoAMeeting() async throws {
        let temp = try TemporaryDirectory("audio-recording-empty", permissions: 0o700)
        defer { temp.remove() }
        let archive = try SessionArchive.create(root: temp.url, name: "Recording", source: .microphone,
            locale: "en-US", backend: .speech)
        try AtomicFile.writeJSON(MeetingInfo(sessionID: archive.id, mode: .inPerson, othersInRoom: false,
                                             audioRecording: true), to: SessionPaths.meetingInfo(archive.directory))
        await archive.releaseLock()
        let outcome = try await Self.recover(archive.directory)
        #expect(outcome.exitCode == 0)
        #expect(outcome.summary.contains("No audio was saved"))
        #expect(try SessionArchive.currentTranscriptID(at: archive.directory) == nil)
        #expect(SessionCatalog.summary(session: archive.directory).state == .interrupted)
    }

    @Test func whatMakesASessionAnAudioRecording() {
        func info(_ audioRecording: Bool?) -> MeetingInfo {
            MeetingInfo(sessionID: "fixture", mode: .inPerson, othersInRoom: false, audioRecording: audioRecording)
        }
        func status(_ states: TranscriptionState...) -> RecorderStatus {
            RecorderStatus(sessionID: "fixture", name: "Recording", pid: 0, phase: .exited, sequence: 1, startedAt: .now,
                           updatedAt: .now, source: .microphone,
                           tracks: states.map { TrackStatus(track: "mic", transcription: $0) })
        }
        let placeholder = RecordingOptions.audioOnlyLocale
        let cases: [(MeetingInfo?, RecorderStatus?, String, Bool)] = [
            // meeting.json says it, whatever the rest shows.
            (info(true), nil, "fr-CA", true),
            (info(false), status(.off), placeholder, false),
            // Older sessions.
            (info(nil), status(.off, .off), placeholder, true),
            (nil, status(.off), placeholder, true),
            (info(nil), status(.off), "en-CA", false),
            (info(nil), status(.live), placeholder, false),
            (info(nil), status(.off, .live), placeholder, false),
            (info(nil), status(), placeholder, false),
            (info(nil), nil, placeholder, false),
        ]
        for (index, (info, status, locale, expected)) in cases.enumerated() {
            #expect(AudioRecordingFile.isAudioRecording(info, status: status, locale: locale,
                                                        transcribedOnRequest: false) == expected, "Case \(index)")
        }
        #expect(AudioRecordingFile.isAudioRecording(info(nil), status: status(.off), locale: "fr-CA",
                                                    transcribedOnRequest: true))
        #expect(!AudioRecordingFile.isAudioRecording(info(nil), status: status(.live), locale: "fr-CA",
                                                     transcribedOnRequest: true))
    }

    /// Earlier versions transcribed an interrupted recording as an en-US meeting and labelled its speakers.
    @Test(.timeLimit(.minutes(1)))
    func aRecordingRecoveredAsAMeetingKeepsItsAudioAndCanStillGetItsFile() async throws {
        let temp = try TemporaryDirectory("audio-recording-as-meeting", permissions: 0o700)
        defer { temp.remove() }
        // Recovered as a meeting first, then given the status.json its recorder really left.
        let session = try await Self.stoppedRecording(in: temp.url, ending: .capturing, transcription: .live)
        let words = SessionFixtures.segment(["An", "example"], track: "mic", start: 0, wordSeconds: 0.3)
        let speech = FakeSpeechFactory([FakeSpeechScript(segments: [words])])
        let speaker = FakeDiarizer.alternating(speakers: ["S1"], turnSeconds: 1, duration: 1)
        _ = try await SessionRecoveryCommand.run(.init(session: session), voiceSamples: .none,
            diarizer: FakeDiarizer(outputs: ["mic": speaker]), makeSpeech: speech.factory,
            freeSpace: FixedFreeSpace(.max))
        let transcriptID = try #require(try SessionArchive.currentTranscriptID(at: session))
        try Self.writeStatus(session, transcription: .off)

        let summary = SessionCatalog.summary(session: session)
        #expect(summary.state == .recovered && summary.speakerState == .labelled)
        #expect(AudioCleanupPolicy.refusal(summary, now: .now.addingTimeInterval(30 * 86_400), days: 7, pending: [],
            audioNeeded: AudioCleanupPolicy.audioNeeded(session: session, transcriptID: transcriptID))
            == "it is a saved audio recording")
        let outcome = try await Self.recover(session)
        #expect(outcome.exitCode == 0)
        #expect(try SessionArchive.currentTranscriptID(at: session) == transcriptID)
        #expect(SessionCatalog.summary(session: session).hasAudioRecordingFile)
    }

    /// Transcribing it replaced the placeholder language that tells an older recording apart.
    @Test(.timeLimit(.minutes(1)))
    func anOlderRecordingTranscribedInAnotherLanguageCanStillGetItsFile() async throws {
        let temp = try TemporaryDirectory("audio-recording-older-language", permissions: 0o700)
        defer { temp.remove() }
        let session = try await Self.recording(in: temp.url)
        try Self.writeStatus(session, transcription: .off)
        let speech = FakeSpeechFactory([FakeSpeechScript(segments: [
            TranscriptSegment(start: 0, end: 0.75, text: "Un exemple.")
        ])])
        _ = try await SessionRecoveryCommand.run(.init(session: session, postProcess: false, recordingLocale: "fr-CA"),
            voiceSamples: .none, diarizer: nil, makeSpeech: speech.factory, freeSpace: FixedFreeSpace(.max))
        try? FileManager.default.removeItem(at: SessionPaths.audioRecording(session))
        #expect(try SessionArchive.readManifest(at: session).locale == "fr-CA")
        #expect(SessionCatalog.summary(session: session).isAudioRecording)
        let outcome = try await Self.recover(session, audioFileOnly: true)
        #expect(outcome.exitCode == 0)
        #expect(SessionCatalog.summary(session: session).hasAudioRecordingFile)
    }

    /// Its transcript was rebuilt without transcribing (`--no-transcribe`), so a plain Recover would transcribe it.
    @Test(.timeLimit(.minutes(1)))
    func makingTheFileNeverTouchesTheTranscript() async throws {
        let temp = try TemporaryDirectory("audio-recording-file-only", permissions: 0o700)
        defer { temp.remove() }
        let session = try await Self.stoppedRecording(in: temp.url, ending: .capturing, transcription: .live)
        _ = try await SessionRecoveryCommand.run(.init(session: session, transcribe: false, postProcess: false),
            voiceSamples: .none, diarizer: nil, freeSpace: FixedFreeSpace(.max))
        let transcriptID = try #require(try SessionArchive.currentTranscriptID(at: session))
        try Self.writeStatus(session, transcription: .off)
        let outcome = try await Self.recover(session, audioFileOnly: true)
        #expect(outcome.exitCode == 0)
        #expect(outcome.rebuild == nil && outcome.postProcessing == nil)
        #expect(try SessionArchive.currentTranscriptID(at: session) == transcriptID)
        #expect(SessionCatalog.summary(session: session).hasAudioRecordingFile)
    }

    @Test(.timeLimit(.minutes(1)))
    func aMeetingGetsNoAudioFile() async throws {
        let temp = try TemporaryDirectory("audio-recording-file-only-meeting", permissions: 0o700)
        defer { temp.remove() }
        let session = try await Self.stoppedRecording(in: temp.url, ending: .failed, transcription: .live)
        await #expect(throws: HolosError.self) { try await Self.recover(session, audioFileOnly: true) }
        #expect(try SessionArchive.currentTranscriptID(at: session) == nil)
        #expect(!SessionCatalog.summary(session: session).hasAudioRecordingFile)
    }

    @Test(.timeLimit(.minutes(1)))
    func anInterruptedMeetingInTheSameLanguageIsStillTranscribed() async throws {
        let temp = try TemporaryDirectory("audio-recording-meeting", permissions: 0o700)
        defer { temp.remove() }
        let session = try await Self.stoppedRecording(in: temp.url, ending: .capturing, transcription: .live)
        let speech = FakeSpeechFactory([FakeSpeechScript(segments: [
            TranscriptSegment(start: 0, end: 0.75, text: "An example.")
        ])])
        let outcome = try await SessionRecoveryCommand.run(.init(session: session, postProcess: false),
            voiceSamples: .none, diarizer: nil, makeSpeech: speech.factory, freeSpace: FixedFreeSpace(.max))
        #expect(outcome.status == ArchiveStatus.recovered)
        #expect(try SessionFiles.currentTranscript(session: session)?.segments.map(\.text) == ["An example."])
        #expect(!SessionCatalog.summary(session: session).hasAudioRecordingFile)
    }

    private static func recover(_ session: URL,
                                audioFileOnly: Bool = false) async throws -> SessionRecoveryCommand.Outcome {
        try await SessionRecoveryCommand.run(.init(session: session, audioFileOnly: audioFileOnly), voiceSamples: .none, diarizer: nil,
            makeSpeech: { _, _, _, _ in
                Issue.record("An audio-only recording must not create a speech recognizer.")
                throw HolosError.unavailable("Speech disabled in fixture.")
            }, freeSpace: FixedFreeSpace(.max))
    }

    /// A recording whose recorder is gone, with the status.json it left.
    private static func stoppedRecording(in root: URL, ending: Ending,
                                         transcription: TranscriptionState = .off) async throws -> URL {
        let session = try await recording(in: root, finish: ending == .capturing ? nil : ending.status)
        try writeStatus(session, transcription: transcription)
        return session
    }

    private static func writeStatus(_ session: URL, transcription: TranscriptionState) throws {
        let long = Date(timeIntervalSinceNow: -3_600)
        try AtomicFile.writeJSON(
            RecorderStatus(sessionID: session.deletingPathExtension().lastPathComponent, name: "Recording", pid: 0,
                           phase: .recording, sequence: 3, startedAt: long, updatedAt: long, source: .microphone,
                           tracks: [TrackStatus(track: "mic", transcription: transcription)]),
            to: SessionPaths.status(session))
    }

    private static func recording(in root: URL, finish: String? = ArchiveStatus.audioOnly) async throws -> URL {
        let archive = try SessionArchive.create(root: root, name: "Recording", source: .microphone,
            locale: "en-US", backend: .speech)
        let info = MeetingInfo(sessionID: archive.id, mode: .inPerson, othersInRoom: false)
        try AtomicFile.writeJSON(info, to: SessionPaths.meetingInfo(archive.directory))
        let writer = AudioChunkWriter(archive: archive)
        let frame = try PCMFrame(samples: Array(repeating: 0.01, count: 16_000), sampleRate: 16_000,
                                channels: 1, startTime: 0)
        try await writer.append(CapturedAudio(track: "mic", frame: frame))
        try await writer.finish()
        if let finish { try await archive.finish(status: finish) }
        return archive.directory
    }
}
