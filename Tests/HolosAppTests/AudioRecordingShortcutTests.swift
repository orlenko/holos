import AppKit
import HolosCore
import HolosDesktop
import HolosMeeting
import Testing
@testable import HolosApp

@MainActor
struct AudioRecordingShortcutTests {
    @Test func offRegistersNothingAndAConflictKeepsTheWorkingChord() throws {
        let suite = "holos-audio-shortcut-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var installed: [FakeChord] = []
        let shortcut = AudioRecordingShortcut(defaults: defaults) { chord, activate in
            guard chord != ChordHotkey.recordAudioM else { throw ChordHotkeyError.taken(chord.title) }
            let fake = FakeChord(activate)
            installed.append(fake)
            return fake
        }
        var presses = 0
        let press: @MainActor () -> Void = { presses += 1 }
        shortcut.restore(onTap: press)
        #expect(shortcut.choice == .off && installed.isEmpty)
        shortcut.configure(.controlShiftCommandR, onTap: press)
        let chord = try #require(installed.first)
        shortcut.configure(.controlShiftCommandM, onTap: press)
        #expect(shortcut.choice == .controlShiftCommandR)
        #expect(shortcut.registrationProblem?.contains("another app") == true)
        #expect(!chord.stopped)
        chord.activate()
        #expect(presses == 1)
        shortcut.configure(.off, onTap: press)
        #expect(chord.stopped)
        chord.activate()
        #expect(presses == 1, "An event from a former registration is ignored.")
        #expect(AudioRecordingShortcut(defaults: defaults).choice == .off)
    }

    @Test func bothSessionInterruptionsMustEndBeforeATapCanAct() throws {
        let suite = "holos-audio-interruptions-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var installed: FakeChord?
        let shortcut = AudioRecordingShortcut(defaults: defaults) { _, activate in
            let chord = FakeChord(activate)
            installed = chord
            return chord
        }
        var presses = 0
        shortcut.configure(.controlShiftCommandR) { presses += 1 }
        let chord = try #require(installed)
        shortcut.sessionChanged(.sleep, suspending: true)
        shortcut.sessionChanged(.inactiveSession, suspending: true)
        chord.activate()
        shortcut.sessionChanged(.sleep, suspending: false)
        chord.activate()
        #expect(presses == 0)
        shortcut.sessionChanged(.inactiveSession, suspending: false)
        chord.activate()
        #expect(presses == 1)
        #expect(chord.resets == 4)
    }

    @Test func theOwnedIDIsDurableBeforeLaunchAndRestoredOnRefusal() throws {
        let suite = "holos-audio-owned-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let shortcut = AudioRecordingShortcut(defaults: defaults)
        shortcut.launchOwnedRecording { id in
            #expect(AudioRecordingShortcut(defaults: defaults).recordingID == id.uuidString)
        }
        let previous = try #require(shortcut.recordingID)
        #expect(throws: HolosError.self) {
            try shortcut.launchOwnedRecording { id in
                #expect(shortcut.recordingID == id.uuidString && id.uuidString != previous)
                throw HolosError.unavailable("Another recording is active.")
            }
        }
        #expect(shortcut.recordingID == previous)
    }

    @Test func onlyTheExactAudioRecordingCanBeStoppedAndSavingDoesNotStartAnother() {
        let id = "owned"
        var status = RecorderStatus(sessionID: id, name: "Recording", pid: 123, phase: .recording,
            sequence: 1, startedAt: .now, updatedAt: .now, source: .microphone)
        status.tracks = [TrackStatus(track: "mic", transcription: .off)]
        func intent(_ state: MeetingState, _ owner: String? = "owned", stop: Bool = true) -> AudioRecordingShortcutIntent {
            .decide(state, recordingID: owner, stopEnabled: stop)
        }
        let active = MeetingState.active(sessionID: id, status: status)
        #expect(intent(.idle) == .start)
        #expect(intent(active) == .stop)
        #expect(intent(active, "external") == .alreadyBusy)
        #expect(intent(active, nil) == .alreadyBusy)
        #expect(intent(active, stop: false) == .wait)
        #expect(intent(.starting(sessionID: id, since: .now, pid: nil)) == .stop)
        #expect(intent(.starting(sessionID: "external", since: .now, pid: nil)) == .alreadyBusy)
        #expect(intent(.finishing(sessionID: id, status: status)) == .wait)
        status.tracks = [TrackStatus(track: "mic", transcription: .live)]
        #expect(intent(.active(sessionID: id, status: status)) == .alreadyBusy, "Never stop a transcribed meeting.")
    }

    @Test func settingsOffersOffAndReportsTheSelectedChord() throws {
        let view = RecordingShortcutSettingsView()
        #expect(view.popup.selectedItem?.title == "Off")
        var chosen: AudioRecordingHotkeyChoice?
        view.onChoose = { chosen = $0 }
        view.popup.selectItem(at: 1)
        NSApplication.shared.sendAction(try #require(view.popup.action), to: view.popup.target, from: view.popup)
        #expect(chosen == .controlShiftCommandR)
        view.update(.off, problem: "In use")
        #expect(view.popup.selectedItem?.title == "Off")
    }
}

@MainActor
private final class FakeChord: RecordingChordRegistration {
    let activate: @MainActor () -> Void
    private(set) var stopped = false
    private(set) var resets = 0

    init(_ activate: @escaping @MainActor () -> Void) { self.activate = activate }
    func stop() { stopped = true }
    func resetTap() { resets += 1 }
}
