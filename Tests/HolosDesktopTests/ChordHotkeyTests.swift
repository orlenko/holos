import Testing
@testable import HolosDesktop

struct ChordHotkeyTests {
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
