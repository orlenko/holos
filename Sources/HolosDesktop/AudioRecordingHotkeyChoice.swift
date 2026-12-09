/// Optional global audio-recording chords, distinct from both dictation and Read Aloud.
public enum AudioRecordingHotkeyChoice: String, CaseIterable, Sendable {
    case off, controlShiftCommandR, controlShiftCommandM

    public var chord: ChordHotkey.Chord? {
        switch self {
        case .off: nil
        case .controlShiftCommandR: ChordHotkey.recordAudioR
        case .controlShiftCommandM: ChordHotkey.recordAudioM
        }
    }

    public var title: String { chord?.title ?? "Off" }
}
