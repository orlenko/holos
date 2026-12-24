import AVFoundation
import Darwin
import Foundation
import HolosCore
@testable import HolosMeeting
import HolosStorage
import HolosTestSupport
import Testing

@MainActor
struct AudioRecordingFileTests {
    @Test(.timeLimit(.minutes(1)), arguments: [false, true])
    func audioOnlyStopPublishesOneFileOrKeepsTheOriginalAudio(blocksPublication: Bool) async throws {
        let root = try TemporaryDirectory("audio-recording", permissions: 0o700)
        defer { root.remove() }
        let frames = FakeFrame.run(count: 10) + FakeFrame.run(track: "system", from: 0.25, count: 10)
        let capture = FakeCaptureFactory([FakeCaptureScript(frames: frames)])
        let stop = ManualStopSource()
        var options = RecordingOptions.testing(root: root.url, source: .microphoneAndSystem, recordOnly: true)
        options.exportAudio = true
        options.allowMicrophonePrompt = false
        let id = UUID().uuidString
        options.sessionID = id
        let file = SessionPaths.audioRecording(SessionPaths.folder(for: id, in: root.url))
        let run = Task {
            try await RecordingWorkflow.run(options, dependencies: recorderDependencies(captures: capture,
                speech: { _, _, _, _ in
                    Issue.record("An audio-only recording must not create a speech recognizer.")
                    throw HolosError.unavailable("Speech disabled in fixture.")
                }, postProcess: { session, _, _ in
                    Issue.record("An audio-only recording must not run post-processing.")
                    return PostProcessingRecord(sessionID: session.deletingPathExtension().lastPathComponent,
                                                state: .failed, pid: getpid(), startedAt: .now, updatedAt: .now)
                }, stop: stop))
        }
        #expect(await eventually { (capture.captures.first?.consumedFrames ?? 0) >= frames.count })
        let preexisting = Data("do not replace existing file".utf8)
        if blocksPublication { try AtomicFile.create(preexisting, at: file) }
        stop.requestStop()
        let outcome = try await run.value
        #expect(outcome.archiveStatus == ArchiveStatus.audioOnly)
        #expect(capture.requests.first?.allowMicrophonePrompt == false)
        #expect(outcome.transcriptID == nil)
        #expect(!SessionDeepTranscribeCommand.canTranscribeAutomatically(session: outcome.directory))
        let manifest = try SessionArchive.readManifest(at: outcome.directory)
        #expect(Set(manifest.chunks.map(\.track)) == ["mic", "system"])
        #expect(try SessionFiles.meetingInfo(session: outcome.directory, manifest: manifest).audioRecording == true)
        if blocksPublication {
            let warning = try #require(outcome.audioFileWarning)
            #expect(try RecorderChannel.readStatus(session: outcome.directory)?.exit?.message == warning)
            #expect(try Data(contentsOf: file) == preexisting)
            return
        }
        #expect(outcome.audioFileWarning == nil)
        let asset = AVURLAsset(url: file)
        #expect(try await asset.loadTracks(withMediaType: .audio).count == 1)
        let duration = try await asset.load(.duration).seconds
        #expect(duration >= 1.24, "The file contains the late end of the computer-audio track.")
        let perm = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
        #expect(perm?.intValue == 0o600)
    }

    @Test
    func appLaunchesAudioRecordingWithTheSameOptionsInBothRecorderModes() async throws {
        let root = try TemporaryDirectory("audio-launcher")
        defer { root.remove() }
        var settings = MeetingStartSettings(name: "Recording", source: .microphone, microphone: .systemDefault)
        settings.audioOnly = true
        settings.allowMicrophonePrompt = false
        let arguments = ChildProcessLauncher.arguments(settings, sessionID: "fixture", root: root.url, vocabularyFile: nil)
        #expect(arguments.contains("--record-only"))
        #expect(arguments.contains("--export-audio"))
        #expect(arguments.contains("--no-microphone-prompt"))
        let options = await RecordingOptions(settings: settings, sessionID: "fixture", root: root.url, vocabulary: []) {
            Issue.record("Audio-only needs no default speech-recognition locale.")
            return "en-CA"
        }
        #expect(options.recordOnly && options.exportAudio)
        #expect(!options.allowMicrophonePrompt)
        let saved = try HolosJSON.decoder().decode(MeetingStartSettings.self, from: HolosJSON.encoder().encode(settings))
        #expect(!saved.audioOnly, "This action does not change the next regular meeting.")
        #expect(saved.allowMicrophonePrompt, "A manual meeting retains its normal permission behavior.")
    }
}
