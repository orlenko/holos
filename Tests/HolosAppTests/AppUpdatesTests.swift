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

    @Test func sparkleAsksBeforeItRelaunches() {
        let question = #selector(SPUUpdaterDelegate.updater(_:shouldPostponeRelaunchForUpdate:untilInvokingBlock:))
        #expect(AppUpdates().responds(to: question))
    }

    @Test func theRelaunchWaitsForARunningMeeting() async throws {
        let updates = AppUpdates()
        var running = true, said = 0, installs = 0
        updates.meetingRuns = { running }
        updates.onPostponed = { said += 1 }
        #expect(updates.postponesRelaunch(checkingEvery: .milliseconds(5)) { installs += 1 })
        try await Task.sleep(for: .milliseconds(100))
        #expect(said == 1 && installs == 0)
        running = false
        for _ in 0..<400 where installs == 0 { try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(said == 1 && installs == 1)
    }

    @Test func withoutAMeetingTheRelaunchGoesAhead() async throws {
        let updates = AppUpdates()
        updates.onPostponed = { Issue.record("Nothing waits.") }
        #expect(!updates.postponesRelaunch(checkingEvery: .milliseconds(5)) { Issue.record("Sparkle goes on itself.") })
        try await Task.sleep(for: .milliseconds(50))
    }
}
