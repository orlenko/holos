import AppKit
import Foundation
import Testing
@testable import HolosApp

/// The same windows with scroll bars that are always shown, as with a mouse attached or "Show scroll bars: Always":
/// they take their width from what scrolls. The tests in MainWindowNarrowTests.swift use this Mac's own style.
extension MainWindowNarrowTests {
    @Test(arguments: MainSection.allCases, [true, false])
    func everySectionFitsTheNarrowestWindowBesideAScrollBar(section: MainSection, sidebarHidden: Bool) throws {
        let controller = try Self.window(on: section, sidebarHidden: sidebarHidden)
        let content = try #require(controller.window.contentView)
        let width = Self.minimumWidth(controller, sidebarHidden: sidebarHidden)
        Self.alwaysShowScrollBars(in: content)
        controller.window.setContentSize(NSSize(width: width, height: MainWindowController.minimumHeight))
        content.layoutSubtreeIfNeeded()
        #expect(content.frame.width == width)
        let broken = Self.brokenConstraints(in: content)
        #expect(broken.isEmpty, "Broken constraints: \(broken)")
        let problems = Self.layoutProblems(in: try #require(controller.existingController(for: section)).view)
        #expect(problems.isEmpty, "\(section): \(problems)")
    }

    @Test(arguments: [CGFloat(400), 480, 560, 700, 900], [true, false])
    func aLongDictationIsNotCutShortBesideAScrollBar(width: CGFloat, sidebarHidden: Bool) throws {
        let suite = "VoiceIsLocalHistoryTest-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let (controller, pane) = try Self.history(sidebarHidden: sidebarHidden, defaults: defaults)
        let content = try #require(controller.window.contentView)
        Self.alwaysShowScrollBars(in: content)
        let extra = Self.minimumWidth(controller, sidebarHidden: sidebarHidden) - MainWindowController.contentMinimumWidth
        controller.window.setContentSize(NSSize(width: width + extra, height: MainWindowController.minimumHeight))
        content.layoutSubtreeIfNeeded()
        #expect(Self.brokenConstraints(in: content).isEmpty)
        let problems = Self.layoutProblems(in: pane.view) + Self.rowProblems(in: pane.view)
        #expect(problems.isEmpty, "\(problems)")
    }

    private static func alwaysShowScrollBars(in root: NSView) {
        for case let scroll as NSScrollView in allViews(root) { scroll.scrollerStyle = .legacy }
    }
}
