/// Optional global audio-recording chords, distinct from both dictation and Read Aloud.
public enum AudioRecordingHotkeyChoice: String, CaseIterable, Sendable {
    case off, controlOptionShiftR, controlOptionShiftM

    public var chord: ChordHotkey.Chord? {
        switch self {
        case .off: nil
        case .controlOptionShiftR: ChordHotkey.recordAudioR
        case .controlOptionShiftM: ChordHotkey.recordAudioM
        }
    }

    public var title: String { chord?.title ?? "Off" }
}
