import AppKit
import Testing
@testable import HolosApp

@Test @MainActor func startupPanelShowsIndeterminateProgress() throws {
    let panel = StartupProgressWindow.makePanel()
    defer { panel.close() }
    let row = try #require(panel.contentView?.subviews.first as? NSStackView)
    let indicator = try #require(row.arrangedSubviews.first as? NSProgressIndicator)
    #expect(indicator.style == .spinning && indicator.isIndeterminate)
    #expect((row.arrangedSubviews.last as? NSTextField)?.stringValue == "Starting Voice is Local…")
}
