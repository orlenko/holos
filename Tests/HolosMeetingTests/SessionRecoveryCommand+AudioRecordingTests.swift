import Foundation
import HolosAudio
import HolosCore
@testable import HolosMeeting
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

    private static func recording(in root: URL) async throws -> URL {
        let archive = try SessionArchive.create(root: root, name: "Recording", source: .microphone,
            locale: "en-US", backend: .speech)
        let info = MeetingInfo(sessionID: archive.id, mode: .inPerson, othersInRoom: false)
        try AtomicFile.writeJSON(info, to: SessionPaths.meetingInfo(archive.directory))
        let writer = AudioChunkWriter(archive: archive)
        let frame = try PCMFrame(samples: Array(repeating: 0.01, count: 16_000), sampleRate: 16_000,
                                channels: 1, startTime: 0)
        try await writer.append(CapturedAudio(track: "mic", frame: frame))
        try await writer.finish()
        try await archive.finish(status: ArchiveStatus.audioOnly)
        return archive.directory
    }
}
