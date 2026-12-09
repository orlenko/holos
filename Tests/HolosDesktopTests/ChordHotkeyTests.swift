import Carbon
import Testing
@testable import HolosDesktop

struct ChordHotkeyTests {
    @Test(arguments: AudioRecordingHotkeyChoice.allCases.filter { $0 != .off })
    func recordingChordsDoNotUseTheHoldToDictateKeys(choice: AudioRecordingHotkeyChoice) throws {
        let chord = try #require(choice.chord)
        #expect(chord.modifiers & UInt32(optionKey) == 0, "Right Option must not arm dictation before the chord.")
        #expect(chord.keyCode != UInt32(kVK_Space), "The other dictation shortcuts use Space.")
        #expect(chord != ChordHotkey.readSelection)
    }

    @Test func aCompletedTapActsOnceAndRepeatsDoNotToggle() {
        var tap = HotkeyTap()
        let input = [false, true, true, false, false, true, false]
        let completions = input.map { tap.receive(isPressed: $0) }
        #expect(completions == [false, false, false, true, false, false, true])
    }

    @Test func aReleaseAfterAnInterruptedTapIsIgnored() {
        var tap = HotkeyTap()
        let press = tap.receive(isPressed: true)
        #expect(!press)
        tap.interrupt()
        let completions = [true, false, true, false].map { tap.receive(isPressed: $0) }
        #expect(completions == [false, false, false, true], "Only the fresh tap after release acts.")
    }
}
