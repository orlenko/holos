import Foundation
import HolosDesktop
import HolosDictation
import HolosMeeting

@MainActor
protocol RecordingChordRegistration: AnyObject {
    func stop()
    func resetTap()
}

extension ChordHotkey: RecordingChordRegistration {}

/// One app-owned toggle, separate from dictation and Read Aloud.
///
/// Invariants:
/// 1. The saved choice changes only after the replacement chord registers. Only the current registration can act.
/// 2. Sleep and inactive sessions block new taps independently and discard a partial tap on either transition.
/// 3. The owned ID is saved before launch, and restored if launch is refused. Missing recorder status does not
///    disown it. A stop never uses an ID inferred from the front app, a name, or permission state.
@MainActor
final class AudioRecordingShortcut {
    typealias Register = @MainActor (ChordHotkey.Chord, @escaping @MainActor () -> Void) throws
        -> any RecordingChordRegistration

    private static let choiceKey = "audioRecordingShortcut"
    private static let recordingKey = "audioRecordingOwnedSession"
    private let defaults: UserDefaults
    private let register: Register
    private var registration: (any RecordingChordRegistration)?
    private var registrationID: UUID?
    private var interruptions: Set<DictationSessionPolicy.Interruption> = []
    private(set) var registrationProblem: String?

    init(defaults: UserDefaults = .standard, register: @escaping Register = { chord, tapped in
        let hotkey = ChordHotkey(chord, trigger: .exclusiveTap, onPress: tapped)
        try hotkey.start()
        return hotkey
    }) {
        self.defaults = defaults
        self.register = register
    }

    var choice: AudioRecordingHotkeyChoice {
        defaults.string(forKey: Self.choiceKey).flatMap(AudioRecordingHotkeyChoice.init(rawValue:)) ?? .off
    }

    var recordingID: String? { defaults.string(forKey: Self.recordingKey) }

    func restore(onTap: @escaping @MainActor () -> Void) {
        if choice != .off { configure(choice, onTap: onTap) }
    }

    func configure(_ choice: AudioRecordingHotkeyChoice, onTap: @escaping @MainActor () -> Void) {
        guard let chord = choice.chord else {
            stop()
            defaults.set(choice.rawValue, forKey: Self.choiceKey)
            registrationProblem = nil
            return
        }
        if choice == self.choice, registration != nil {
            registrationProblem = nil
            return
        }
        let id = UUID()
        do {
            let candidate = try register(chord) { [weak self] in
                guard let self, registrationID == id, interruptions.isEmpty else { return }
                onTap()
            }
            let previous = registration
            registration = candidate
            registrationID = id
            defaults.set(choice.rawValue, forKey: Self.choiceKey)
            registrationProblem = nil
            previous?.stop()
        } catch {
            registrationProblem = error.localizedDescription
        }
    }

    func stop() {
        registrationID = nil
        registration?.stop()
        registration = nil
    }

    func sessionChanged(_ reason: DictationSessionPolicy.Interruption, suspending: Bool) {
        if suspending { interruptions.insert(reason) } else { interruptions.remove(reason) }
        registration?.resetTap()
    }

    func launchOwnedRecording(_ launch: (UUID) throws -> Void) rethrows {
        let previous = recordingID
        let id = UUID()
        defaults.set(id.uuidString, forKey: Self.recordingKey)
        do { try launch(id) }
        catch {
            defaults.set(previous, forKey: Self.recordingKey)
            throw error
        }
    }
}

enum AudioRecordingShortcutIntent: Equatable {
    case start, stop, alreadyBusy, wait

    static func decide(_ state: MeetingState, recordingID: String?, stopEnabled: Bool) -> Self {
        switch state {
        case .idle, .failed: .start
        case .starting(let id, _, _) where id == recordingID: stopEnabled ? .stop : .wait
        case .active(let id, let status) where id == recordingID && status.recordsWithoutTranscript:
            stopEnabled ? .stop : .wait
        case .finishing: .wait
        case .starting, .active: .alreadyBusy
        }
    }
}
