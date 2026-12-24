import AVFoundation
import Darwin
import Foundation
import HolosCore
import HolosStorage

/// One shareable AAC file from the saved capture, on the same timeline as meeting playback.
enum AudioRecordingFile {
    /// Whether the session is a Record Audio recording: its meeting.json says so. One older than that field shows it by
    /// a recorder that transcribed no track, with the language that stands in for none or, once that was replaced, a
    /// transcript made with Transcribe Recording (`transcribedOnRequest`); a file that cannot be read shows nothing.
    static func isAudioRecording(_ info: MeetingInfo?, status: RecorderStatus?, locale: String,
                                 transcribedOnRequest: @autoclosure () -> Bool) -> Bool {
        info?.audioRecording ?? (status?.recordsWithoutTranscript == true
            && (locale == RecordingOptions.audioOnlyLocale || transcribedOnRequest()))
    }

    /// Reads the whole journal.
    static func transcribedOnRequest(session: URL) -> Bool {
        (try? SessionArchive.readEvents(at: session)).map {
            TranscriptRebuilder.startedAudioRecordingTranscript($0.events)
        } ?? false
    }

    static func isAudioRecording(session: URL, manifest: SessionManifest) -> Bool {
        isAudioRecording(try? SessionFiles.meetingInfo(session: session, manifest: manifest),
                         status: try? RecorderChannel.readStatus(session: session), locale: manifest.locale,
                         transcribedOnRequest: transcribedOnRequest(session: session))
    }

    static func exists(session: URL) -> Bool {
        (try? AtomicFile.openForReading(SessionPaths.audioRecording(session))) != nil
    }

    /// Caller holds the archive writer lock or the processing lease. Either keeps the chunks in place until publication
    /// finishes.
    @concurrent
    static func export(session: URL) async throws {
        let staged = TemporaryArtifact(kind: "m4a")
        defer { staged.remove() }
        let manifest = try SessionArchive.readManifest(at: session)
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await encode(session: session, manifest: manifest, to: staged.url) }
            group.addTask {
                try await Task.sleep(for: .seconds(3600))
                throw HolosError.io("Preparing the audio file did not finish in time.")
            }
            defer { group.cancelAll() }
            try await group.next()
        }
        try Task.checkCancellation()
        guard let file = try AtomicFile.openForReading(staged.url) else {
            throw HolosError.io("The audio encoder returned no file.")
        }
        try AtomicFile.writeStream(to: SessionPaths.audioRecording(session), exclusive: true) { output in
            guard fcopyfile(file.fileDescriptor, output, nil, copyfile_flags_t(COPYFILE_DATA)) == 0 else {
                throw HolosError.io("Could not copy the encoded audio.")
            }
            try Task.checkCancellation()
        }
    }

    private static func encode(session: URL, manifest: SessionManifest, to url: URL) async throws {
        let composition = try await SessionAudioComposition.make(session: session, manifest: manifest,
                                                                 requireReadableChunks: true)
        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
            throw HolosError.io("Could not prepare the audio encoder.")
        }
        try await exporter.export(to: url, as: .m4a)
    }
}

extension RecorderStatus {
    /// The recorder transcribes none of its tracks (`--record-only`).
    public var recordsWithoutTranscript: Bool {
        !tracks.isEmpty && tracks.allSatisfy { $0.transcription == .off }
    }
}
