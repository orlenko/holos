import ArgumentParser
import Foundation
import HolosCore
import HolosMeeting
import HolosStorage
import Synchronization

struct Session: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Inspect and reprocess a portable .holos audio archive.",
        subcommands: [
            Inspect.self,
            List.self,
            Recover.self,
            Retranscribe.self,
            Diarize.self,
            EchoAnalyze.self,
            EchoLabelCounts.self,
            Import.self,
            Export.self,
            Score.self,
            Delete.self,
            CleanAudio.self,
            Languages.self,
            FixWords.self,
            DeepTranscribe.self,
            CompareRecognition.self,
            Summarize.self,
            Rename.self,
        ])

    struct Inspect: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Validate an archive and report interrupted or damaged files without changing it.")
        @Argument(help: "Path to a .holos directory.") var path: String
        mutating func run() throws {
            if try SessionArchive.isActive(at: fileURL(path)) {
                let manifest = try SessionArchive.readManifest(at: fileURL(path))
                Console.output("\(MeetingNaming.currentName(session: fileURL(path), manifest: manifest)) — \(manifest.status); writer active, \(manifest.chunks.count) finalized chunks.")
                Console.output("Run the full integrity check after processing stops.")
                return
            }
            let report = try SessionArchive.inspectRecovery(at: fileURL(path))
            if let manifest = report.manifest {
                Console.output("\(MeetingNaming.currentName(session: fileURL(path), manifest: manifest)) (\(manifest.id)) — \(manifest.status)")
                Console.output("\(manifest.chunks.count) finalized chunks")
                if try AudioDeletedRecord.isDeleted(session: fileURL(path), sessionID: manifest.id) {
                    Console.output("The audio was deleted (voiceislocal session delete --audio-only); its chunks are "
                        + "expected to be missing.")
                }
            }
            if let error = report.manifestError { Console.output("Manifest error: \(error)") }
            if report.tornFinalJournalLine { Console.output("Incomplete final journal entry (earlier entries remain readable).") }
            if let note = SessionRecoveryCommand.journalNote(report.unreadableEventLines) { Console.output(note) }
            for path in report.missingChunks { Console.output("Missing: \(path)") }
            for path in report.corruptChunks { Console.output("Checksum mismatch: \(path)") }
            for path in report.unindexedChunks { Console.output("Unindexed audio: \(path)") }
            for path in report.unrecoveredChunks { Console.output("Unrecovered audio: \(path)") }
            if report.needsAttention { throw HolosError.incomplete("Archive needs attention; no files were changed.") }
            Console.output("Archive checks passed.")
        }
    }

    struct Recover: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Recover an interrupted session: index its saved audio, rebuild its transcript, and label its speakers.",
            discussion: """
                Saved audio is never rewritten, and a torn journal is backed up before it is repaired. The \
                transcript is rebuilt from the phrases live transcription saved; only the audio they do not cover \
                is transcribed again. A session that was not interrupted, or was interrupted after it stopped \
                capturing and saved its transcript, keeps that transcript unless --force is given. A recording made \
                with --record-only --export-audio stays audio only and gets its audio file, also when an earlier \
                export failed; --recording-locale transcribes it. Running recover \
                again changes nothing. Exits 0 when done (also when speaker models are not \
                installed), 3 when the transcript was rebuilt but speaker labelling failed or was skipped for \
                another reason (it is printed) or the audio file could not be made, and 1 when recovery or the rebuild failed or some saved audio \
                could not be recovered.
                """)
        @Argument(help: "Path to an inactive .holos folder, or a session ID.") var path: String
        @Flag(help: "Rebuild the transcript from the saved phrases only; do not transcribe any audio.")
        var noTranscribe = false
        @Flag(help: "Do not label speakers or rewrite the transcript files afterwards.") var noPostprocess = false
        @Flag(help: "Rebuild the transcript even if it was rebuilt already or the session was not interrupted.")
        var force = false
        @Option(help: "Transcribe a saved audio-only recording in this language, for example en-CA.")
        var recordingLocale: String?
        @Flag(help: "Only make a recording's missing audio file; its transcript stays as it is.")
        var audioFileOnly = false
        @Flag(help: ArgumentHelp(
            "Transcribe missed audio with today's word list, names and corrections, not the saved vocabulary.",
            discussion: "Only audio transcribed again uses it; saved phrases stay as heard. For this run only: "
                + "vocabulary.json keeps the vocabulary the meeting was recorded with, so a rebuild without this flag "
                + "replays as the recording heard. Speakers are then labelled on the rebuilt transcript as it is: a "
                + "meeting in several languages is not transcribed again in each."))
        var currentVocabulary = false
        @Flag(help: "Print the result as JSON.") var json = false

        struct Result: Encodable {
            struct Rebuild: Encodable {
                var transcriptID: String
                var journalSegments: Int
                var coverageEnd: [String: Double]
                var replayedSeconds: [String: Double]
                var reused: Bool
            }

            var sessionID: String?
            /// The manifest status once recover ended (for example "recovered").
            var status: String?
            var chunks: Int
            var savedSeconds: Double
            var unindexedChunks: [String]
            var unrecoveredChunks: [String]
            var unreadableEventLines: Int
            var rebuild: Rebuild?
            var postProcessing: PostProcessingRecord?
            var summary: String
            var warnings: [String]
            var exitCode: Int32
        }

        mutating func run() async throws {
            let session = try SessionLocator.resolve(path)
            var vocabulary: [String]?
            if currentVocabulary {
                let corrections: CorrectionList
                let wordList: WordList
                do {
                    corrections = try CorrectionList.load(from: CorrectionList.defaultURL)
                    wordList = try WordListStore().load()
                } catch {
                    throw ValidationError("--current-vocabulary: \(error.localizedDescription)")
                }
                vocabulary = SessionRecoveryCommand.currentVocabulary(
                    session: session, wordList: wordList.terms,
                    names: VoiceProfileService.profileNames().values.sorted(), corrections: corrections)
            }
            let request = SessionRecoveryCommand.Request(session: session, transcribe: !noTranscribe,
                                                         postProcess: !noPostprocess, force: force,
                                                         vocabulary: vocabulary, recordingLocale: recordingLocale,
                                                         audioFileOnly: audioFileOnly)
            let outcome = try await SessionRecoveryCommand.run(
                request, voiceSamples: cliVoiceSamples, diarizer: noPostprocess ? nil : makeDiarizer(engineOverrides: [:]),
                profiles: SpeakerProfileStore(),
                wordFixes: makeWordFixDependencies(),
                progress: Self.progressPrinter())
            if json {
                let recovery = outcome.recovery
                try Console.json(Result(
                    sessionID: recovery.manifest?.id, status: outcome.status ?? recovery.manifest?.status,
                    chunks: recovery.manifest?.chunks.count ?? 0, savedSeconds: recovery.manifest?.savedSeconds ?? 0,
                    unindexedChunks: recovery.unindexedChunks, unrecoveredChunks: recovery.unrecoveredChunks,
                    unreadableEventLines: recovery.unreadableEventLines,
                    rebuild: outcome.rebuild.map {
                        Result.Rebuild(transcriptID: $0.transcriptID, journalSegments: $0.journalSegments,
                                       coverageEnd: $0.coverageEnd, replayedSeconds: $0.replayedSeconds,
                                       reused: $0.reused)
                    },
                    postProcessing: outcome.postProcessing, summary: outcome.summary, warnings: outcome.warnings,
                    exitCode: outcome.exitCode))
            } else {
                Console.output(outcome.summary)
            }
            for warning in outcome.warnings { Console.error(warning) }
            if outcome.exitCode != 0 { throw ExitCode(outcome.exitCode) }
        }

        /// Prints each new progress message once to stderr.
        private static func progressPrinter() -> @Sendable (String) -> Void {
            let last = Mutex<String?>(nil)
            return { message in
                let isNew = last.withLock { previous in
                    guard previous != message else { return false }
                    previous = message
                    return true
                }
                if isNew { Console.error(message) }
            }
        }
    }

    struct Retranscribe: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Reprocess finalized archive chunks into a new JSON transcript.",
            discussion: "Without --locale, the session is transcribed in the locale it was recorded with.")
        @Argument(help: "Path to a .holos directory.") var path: String
        @Option(name: .shortAndLong, help: "New JSON transcript output path; required to preserve original revisions.") var output: String
        @OptionGroup var recognition: RecognitionOptions
        mutating func run() async throws {
            let directory = fileURL(path)
            guard try !SessionArchive.isActive(at: directory) else { throw HolosError.invalidInput("Stop recording/processing before reprocessing this archive.") }
            let report = try SessionArchive.inspectRecovery(at: directory)
            guard !report.needsAttention, let manifest = report.manifest else {
                throw HolosError.incomplete("Inspect the archive first; missing, damaged, or unindexed audio needs attention.")
            }
            // The language the session was recorded in, unless --locale asks for another.
            let locale = recognition.locale ?? manifest.locale
            var segments: [TranscriptSegment] = []
            for track in Set(manifest.chunks.map(\.track)).sorted() {
                Console.error("Transcribing \(track)…")
                segments += try await TrackReplayer.replay(directory: directory, track: track,
                    locale: locale, backend: recognition.backend)
            }
            segments.sort { $0.start < $1.start }
            let transcript = Transcript(source: directory.path, locale: locale, backend: recognition.backend, segments: segments)
            try writeJSON(transcript, to: fileURL(output))
            Console.output(fileURL(output).path)
        }
    }
}
