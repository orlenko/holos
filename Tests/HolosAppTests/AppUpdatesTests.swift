import AppKit
import Foundation
import HolosAppModel
import HolosTestSupport
import Sparkle
import Testing
@testable import HolosApp

/// In-app updates (`AppUpdates`): what each launch does before the user answers. None of these starts Sparkle, which
/// would look for updates to the test runner.
@MainActor
struct AppUpdatesTests {
    /// A bundle in `folder` with only an Info.plist, with the update keys or without them.
    private static func bundle(in folder: TemporaryDirectory, feed: Bool) throws -> Bundle {
        let app = folder.url.appendingPathComponent("Test.app")
        let contents = app.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        var info: [String: Any] = ["CFBundleIdentifier": "ca.orlenko.holos.updates-test", "CFBundlePackageType": "APPL"]
        if feed {
            info["SUFeedURL"] = "https://voiceislocal.com/downloads/appcast.xml"
            info["SUPublicEDKey"] = "Rudq/cCOJ+qirxsmdeEgQ4bfS2gbx0diVv0D8YFp3KE="
        }
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        return try #require(Bundle(url: app))
    }

    @Test func aLocalBuildNeverOffersUpdates() throws {
        let suite = "VoiceIsLocalUpdatesTest-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = try TemporaryDirectory("updates")
        defer { folder.remove() }
        let bundle = try Self.bundle(in: folder, feed: false)
        let updates = AppUpdates(bundle: bundle, defaults: defaults)
        #expect(!updates.available)
        #expect(!updates.unanswered)
        #expect(!updates.launch())
        #expect(!updates.launch())
        updates.checkNow()
        #expect(!updates.started)
        #expect(defaults.object(forKey: UpdateCheckConsent.launchedBeforeKey) == nil)
    }

    @Test func theSecondLaunchAsksAndNothingStartsBeforeTheAnswer() throws {
        let suite = "VoiceIsLocalUpdatesTest-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = try TemporaryDirectory("updates")
        defer { folder.remove() }
        let bundle = try Self.bundle(in: folder, feed: true)
        #expect(AppUpdates(bundle: bundle, defaults: defaults).available)
        let first = AppUpdates(bundle: bundle, defaults: defaults)
        #expect(!first.launch())
        #expect(!first.started)
        let second = AppUpdates(bundle: bundle, defaults: defaults)
        #expect(second.launch())
        #expect(!second.started)
        #expect(!second.checksAutomatically)
        #expect(second.unanswered)
        // No (from the question or from Settings while it waited): saved as Sparkle's own setting, never asked again.
        second.setChecksAutomatically(false)
        #expect(!second.unanswered)
        #expect(defaults.object(forKey: UpdateCheckConsent.automaticChecksKey) as? Bool == false)
        #expect(!second.started)
        let third = AppUpdates(bundle: bundle, defaults: defaults)
        #expect(!third.launch())
        #expect(!third.started)
    }

    @Test func sparkleReportsWhenAQuitInstallsTheUpdate() {
        let updates = AppUpdates()
        #expect(updates.responds(to: #selector(SPUUpdaterDelegate.updater(_:didExtractUpdate:))))
        #expect(updates.responds(to: #selector(SPUUpdaterDelegate.updater(_:didAbortWithError:))))
        #expect(updates.responds(to: #selector(SPUUpdaterDelegate.updater(_:userDidMake:forUpdate:state:))))
        for (code, ends) in [(SUError.validationError, true), (.installationError, true), (.noUpdateError, false),
                             (.downloadError, false)] {
            #expect(AppUpdates.endsInstaller(NSError(domain: SUSparkleErrorDomain, code: Int(code.rawValue))) == ends)
        }
    }

    /// Updates whose installer waits for the app to exit, with the answers to give and what happened.
    @MainActor private final class Quits {
        let updates = AppUpdates()
        var running = true, answer = true, questions = 0, quits = 0

        init(installsAtExit: Bool = true) {
            updates.installsAtExit = installsAtExit
            // Weak: a wait can outlive its test.
            updates.meetingRuns = { [weak self] in self?.running ?? false }
            updates.asksToWait = { [weak self] in
                self?.questions += 1
                return self?.answer ?? false
            }
            updates.quit = { [weak self] in self?.quits += 1 }
        }

        func quit() -> Bool { updates.holdsQuit(checkingEvery: .milliseconds(5)) }
        func settle() async throws { try await Task.sleep(for: .milliseconds(100)) }
    }

    @Test func aQuitWithAnUpdateWaitsForTheMeeting() async throws {
        let app = Quits()
        #expect(app.quit())
        try await app.settle()
        #expect(app.questions == 1 && app.quits == 0)
        app.running = false
        for _ in 0..<400 where app.quits == 0 { try await Task.sleep(for: .milliseconds(5)) }
        try await app.settle()
        #expect(app.questions == 1 && app.quits == 1)
        #expect(!app.quit(), "The quit it asked for goes ahead.")
    }

    /// Install and Relaunch with no meeting, cancelled by another question, then tried again while a meeting is saved.
    @Test func aRetriedRelaunchWaitsForAMeetingStartedMeanwhile() {
        let app = Quits()
        app.running = false
        #expect(!app.quit())
        app.running = true
        #expect(app.quit())
        #expect(app.quit(), "Every attempt is held.")
        #expect(app.questions == 2)
    }

    @Test func cancellingKeepsTheAppOpenAndEndsAnEarlierWait() async throws {
        let app = Quits()
        #expect(app.quit())
        app.answer = false
        #expect(app.quit())
        app.running = false
        try await app.settle()
        #expect(app.questions == 2 && app.quits == 0)
    }

    @Test func aQuitWithNoUpdateWaitingAsksNothing() async throws {
        let app = Quits(installsAtExit: false)
        #expect(!app.quit())
        try await app.settle()
        #expect(app.questions == 0 && app.quits == 0)
    }
}
