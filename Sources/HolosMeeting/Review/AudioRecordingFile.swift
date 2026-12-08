import AVFoundation
import Darwin
import Foundation
import HolosCore
import HolosStorage

/// One shareable AAC file from the saved capture, on the same timeline as meeting playback.
enum AudioRecordingFile {
    /// Caller holds the archive writer lock. It keeps the chunks in place until publication finishes.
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
