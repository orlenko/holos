import AppKit
import HolosAppModel
import Sparkle

/// In-app updates (docs/release.md "Updates"): Sparkle reads the appcast at SUFeedURL, accepts only an update signed
/// with the key in SUPublicEDKey, and installs it when the user says so. Only release builds carry SUFeedURL; the local
/// build (scripts/build-app.sh) leaves it out, so it never checks. Sparkle starts only when it has something to do:
/// at launch when the user chose automatic checks, else on Check for Updates…, so nothing goes online before the
/// user's answer (`UpdateCheckConsent`).
///
/// Invariants:
/// 1. Sparkle (`controller`) starts only in a build that is `available`, and only after a yes (the question or
///    Settings) or for Check for Updates…. Once started it stays for the rest of the run.
/// 2. No answer (Sparkle's key absent) and a refusal (the key saved as false) both mean no automatic checks; only
///    the absence is asked about, once.
/// 3. The answer has one home, Sparkle's key in `defaults`: written directly before Sparkle starts and through
///    `automaticallyChecksForUpdates` after, so Sparkle reschedules its checks.
/// 4. Sparkle never shows its own permission prompt (`updaterShouldPromptForPermissionToCheck`).
/// 5. While Sparkle's installer waits for the app to exit (`installsAtExit`), no quit goes ahead while `meetingRuns`
///    (`holdsQuit`), whoever asks for it: the installer then replaces the bundle, which recorders and their speaker
///    labelling run from after the app has quit. Sparkle's own question before a relaunch does not do: it comes once
///    per update, and not at all for other quits.
@MainActor
final class AppUpdates: NSObject, SPUUpdaterDelegate {
    /// Whether this build can update itself: a release build with a feed and a key.
    let available: Bool
    private let defaults: UserDefaults
    private var controller: SPUStandardUpdaterController?
    /// Whether a meeting is being recorded, saved or labelled, or a recorder may still run.
    var meetingRuns: () -> Bool = { false }
    /// Asks whether to quit once the meeting is done; false keeps the app open.
    var asksToWait: () -> Bool = { false }
    /// Quits the app, which asks `holdsQuit` again.
    var quit: () -> Void = {}
    /// Sparkle's installer runs, also for an update downloaded on its own: any exit of the app installs the update.
    var installsAtExit = false
    private var waitingQuit: Task<Void, Never>?

    init(bundle: Bundle = .main, defaults: UserDefaults = .standard) {
        available = bundle.object(forInfoDictionaryKey: "SUFeedURL") is String
            && bundle.object(forInfoDictionaryKey: "SUPublicEDKey") is String
        self.defaults = defaults
        super.init()
    }

    /// Settings › General › "Check for updates automatically"; off until the user turns it on or answers yes.
    var checksAutomatically: Bool {
        controller?.updater.automaticallyChecksForUpdates ?? (answer ?? false)
    }

    func setChecksAutomatically(_ on: Bool) {
        if let controller {  // invariant 3
            controller.updater.automaticallyChecksForUpdates = on
        } else {
            defaults.set(on, forKey: UpdateCheckConsent.automaticChecksKey)
        }
        if on { start() }
    }

    /// Called once at launch: starts Sparkle when the user chose automatic checks, and returns whether to ask now.
    func launch() -> Bool {
        guard available else { return false }
        let launchedBefore = defaults.bool(forKey: UpdateCheckConsent.launchedBeforeKey)
        defaults.set(true, forKey: UpdateCheckConsent.launchedBeforeKey)
        switch UpdateCheckConsent.launch(answer: answer, launchedBefore: launchedBefore) {
        case .wait: return false
        case .ask: return true
        case .answered(let automatic):
            if automatic { start() }  // invariant 1
            return false
        }
    }

    /// Sparkle has started: from then on it may check on its own when the user chose automatic checks.
    var started: Bool { controller != nil }

    /// Check for Updates…: Sparkle's own window shows the check and what it found.
    func checkNow() {
        start()
        controller?.checkForUpdates(nil)
    }

    /// The question still needs an answer: none came from Settings while it waited.
    var unanswered: Bool { available && answer == nil }

    private var answer: Bool? { defaults.object(forKey: UpdateCheckConsent.automaticChecksKey) as? Bool }

    private func start() {
        guard available, controller == nil else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self,
                                                  userDriverDelegate: nil)
    }

    /// The app asks its own question (`askAboutUpdateChecks`), worded for what it fetches; never Sparkle's.
    func updaterShouldPromptForPermissionToCheck(forUpdates updater: SPUUpdater) -> Bool { false }

    /// Called when the installer has started; it waits for the app to exit from here on.
    func updater(_ updater: SPUUpdater, didExtractUpdate item: SUAppcastItem) { installsAtExit = true }

    func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
        if Self.endsInstaller(error) { installsAtExit = false }
    }

    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate updateItem: SUAppcastItem,
                 state: SPUUserUpdateState) {
        if choice == .skip, state.stage == .installing { installsAtExit = false }
    }

    /// Whether the installer is gone after `error`: Sparkle's codes for unpacking (3000s) and installing (4000s). A
    /// failed check or download says nothing about an installer that waits already.
    static func endsInstaller(_ error: any Error) -> Bool { (3_000..<5_000).contains((error as NSError).code) }

    /// Whether this quit must not go ahead now (invariant 5). The user chooses whether the app quits by itself once the
    /// meeting is done; every later quit asks again, and Cancel then ends that wait too.
    func holdsQuit(checkingEvery interval: Duration = .seconds(2)) -> Bool {
        waitingQuit?.cancel()
        waitingQuit = nil
        guard installsAtExit, meetingRuns() else { return false }
        guard asksToWait() else { return true }
        waitingQuit = Task {
            while meetingRuns(), !Task.isCancelled { try? await Task.sleep(for: interval) }
            if !Task.isCancelled { quit() }
        }
        return true
    }
}

extension HolosAppDelegate {
    /// At launch: the second launch of a release build asks once, after the window has opened. While the Setup
    /// Assistant is open, a dictation runs, or a meeting records, the question waits for a later launch: its alert is
    /// modal.
    func startUpdates() {
        updates.meetingRuns = { [weak self] in self?.meeting.controller?.worksOnMeeting ?? false }
        updates.asksToWait = {
            let alert = NSAlert()
            alert.messageText = "Voice is Local is still working on a meeting."
            alert.informativeText = """
                An update installs as soon as Voice is Local quits, and would replace the files that recording, saving \
                and labelling run from. Quit When Done keeps Voice is Local open until the meeting is done, then quits \
                and installs the update.
                """
            alert.addButton(withTitle: "Quit When Done")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate()
            return alert.runModal() == .alertFirstButtonReturn
        }
        updates.quit = {
            // From the run loop, not from the task that waited: a quit answered later (`terminateLater`) needs the main
            // queue, which stays blocked while a task on it runs.
            RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        }
        guard updates.launch() else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, self.updates.unanswered, self.assistantWindow?.isVisible != true, !self.isBusy,
                  !self.meetingRecordingAtLaunch else { return }
            self.askAboutUpdateChecks()
        }
    }

    func askAboutUpdateChecks() {
        let alert = NSAlert()
        alert.messageText = "Check for updates automatically?"
        alert.informativeText = """
            Voice is Local can look for a new version about once a day. Each check downloads one small file from \
            voiceislocal.com and sends only the app's name and version. An update downloads only when you choose to \
            install it. You can change this in Settings › General, and Check for Updates… in the Voice is Local \
            menu works either way.
            """
        alert.addButton(withTitle: "Check Automatically")
        alert.addButton(withTitle: "Don't Check")
        NSApp.activate()
        updates.setChecksAutomatically(alert.runModal() == .alertFirstButtonReturn)
        updateSettings()
    }

    @objc func checkForUpdates() {
        updates.checkNow()
    }
}
