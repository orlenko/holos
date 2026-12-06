import AppKit
import HolosAppModel
import HolosCore
import HolosMeeting
import HolosStorage

extension HolosAppDelegate {
    @objc func applicationDidFinishLaunching(_ notification: Notification) {
        applyAppearance()
        let dictationEnabled = UserDefaults.standard.bool(forKey: "dictationEnabled")
        let destination = setupAssistantLaunch(dictationEnabled: dictationEnabled)
        let showProgress = MainWindowLaunch.showsProgress(
            destination: destination, dictationEnabled: dictationEnabled, openWindowAtLaunch: openWindowAtLaunch)
        if showProgress { showStartupProgress() }
        let filesChanged: @Sendable () -> Void = { [weak self] in
            MainActor.assumeIsolated { self?.dictationFilesChanged() }
        }
        startup.task = Task { [weak self] in
            let (corrections, watcher) = await Task.detached(priority: .userInitiated) {
                let url = CorrectionList.defaultURL
                // Start watching before reading so a concurrent save cannot go unnoticed.
                let watcher = FolderWatcher(folder: url.deletingLastPathComponent(), onChange: filesChanged)
                return (Result { try CorrectionList.load(from: url) }, watcher)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.finishLaunching(dictationEnabled: dictationEnabled, destination: destination,
                                 initialCorrections: corrections, watcher: watcher)
            self.startup.finish()
            self.setDockPresence(false, for: "startup")
        }
    }

    func showStartupProgress() {
        startup.show()
        setDockPresence(true, for: "startup")
    }

    func openLaunchDestination(_ destination: SetupAssistantLaunch, dictationEnabled: Bool) {
        // The assistant shows downloads resumed from its previous run. Open the destination before enabling
        // dictation so an enable failure can reuse the open Setup window.
        resumeSetupAssistantWork(dictationEnabled: dictationEnabled)
        switch destination {
        case .assistant: showSetupAssistant(verify: false)
        case .verify: showSetupAssistant(verify: true)
        case .markDone, .normal:
            if dictationEnabled { openMainWindowAtLaunch(force: startup.reopenRequested) } else { showSetup() }
        }
        if dictationEnabled { enable() }
        startUpdates()
        let folder = FileManager.default.temporaryDirectory
        let cutoff = Date().addingTimeInterval(-3_600)
        Task.detached(priority: .utility) {
            ProcessSpawner.removeStaleFiles(in: folder, prefix: TemporaryArtifact.prefix,
                                            olderThan: cutoff)
            AccurateDictationWorker.removeAbandonedCaptures(in: folder)
        }
    }
}

/// Invariants:
/// 1. A pending launch can receive a reopen request without constructing the main window.
/// 2. The panel stays retained until the launch destination is open.
@MainActor
final class StartupProgressWindow {
    var task: Task<Void, Never>?
    var reopenRequested = false
    var correctionsChangedWhileLoading = false
    private(set) var isLoading = true
    private var panel: NSPanel?

    func show() {
        let panel = self.panel ?? Self.makePanel()
        self.panel = panel
        panel.center()
        panel.orderFrontRegardless()
        panel.display()
    }

    func finish() {
        isLoading = false
        task = nil
        panel?.close()
        panel = nil
    }

    static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 96),
                            styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.title = "Voice is Local"
        panel.titleVisibility = .hidden
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        let indicator = NSProgressIndicator()
        indicator.style = .spinning
        indicator.isIndeterminate = true
        let label = NSTextField(labelWithString: "Starting Voice is Local…")
        let row = NSStackView(views: [indicator, label])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        if let view = panel.contentView {
            view.addSubview(row)
            NSLayoutConstraint.activate([
                row.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                row.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            ])
        }
        indicator.startAnimation(nil)
        return panel
    }
}
