import AppKit
import HolosAppModel
import HolosCore
import HolosDesktop
import HolosMeeting

/// The main window (docs/design.md "Main window"): created on first use, it hosts History, Corrections, Tidy Up,
/// Meetings, People, Reading, and Settings. The menu bar menu, the main menu (⌘0, ⌘1 … ⌘6, ⌘,), and "Setup…"
/// everywhere open it.
extension HolosAppDelegate {
    func showMeetingAlert(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApplication.shared.activate()
        alert.runModal()
    }

    /// The window, made on first use.
    func mainWindowController() -> MainWindowController {
        if let mainWindow { return mainWindow }
        let window = MainWindowController { [weak self] section in
            self?.makeSection(section) ?? NSViewController()
        }
        window.onVisibilityChange = { [weak self] visible in
            self?.setDockPresence(visible, for: "main")
            if visible { self?.updateSettings() }
        }
        window.onSectionChange = { [weak self] section in self?.mainSectionChanged(section) }
        // Back from Terminal (`voiceislocal history clear --yes`) with History or Settings on screen: read it again.
        window.onBecomeKey = { [weak self] section in
            if section.map(Self.showsHistory) == true { self?.history.reload() }
        }
        mainWindow = window
        return window
    }

    func showMainWindow(_ section: MainSection) {
        mainWindowController().show(section)
        updateSettings()
    }

    private func makeSection(_ section: MainSection) -> NSViewController {
        switch section {
        case .history:
            return makeHistoryPane()
        case .corrections:
            return makeCorrectionsPane()
        case .meetings:
            guard let pane = makeMeetingsPane() else {
                return PlaceholderPane(title: "Meetings", text: "Meetings are not available: the voiceislocal tool "
                    + "could not be set up. Rebuild Voice is Local with scripts/build-app.sh.")
            }
            return pane
        case .people:
            PeopleLaunch.resumePendingForgetsOnce()
            let pane = PeoplePane()
            pane.onOpenMeetings = { [weak self] in self?.mainWindow?.show(.meetings) }
            return pane
        case .reading:
            return makeReadingPane()
        case .tidy:
            return makeTidyPane()
        case .settings:
            return SettingsPane(callbacks: SettingsPane.Callbacks(
                perform: { [weak self] action in self?.performSetup(action) },
                opacity: { [weak self] value in self?.changePreviewOpacity(value) },
                language: { [weak self] identifier in self?.changeLanguage(to: identifier) },
                shortcut: { [weak self] mode, choice in self?.changeShortcut(mode, to: choice) },
                retention: { [weak self] retention in self?.changeHistoryRetention(to: retention) },
                appearance: { [weak self] choice in self?.changeAppearance(to: choice) },
                recordingShortcut: { [weak self] choice in self?.changeAudioRecordingShortcut(choice) }))
        }
    }

    /// Settings › General › "Open the Voice is Local window when it starts" (on by default).
    var openWindowAtLaunch: Bool {
        get {
            MainWindowLaunch.opensWindow(
                saved: UserDefaults.standard.object(forKey: MainWindowLaunch.openAtLaunchKey) as? Bool)
        }
        set { UserDefaults.standard.set(newValue, forKey: MainWindowLaunch.openAtLaunchKey) }
    }

    /// Settings › General › Appearance.
    var appearance: AppearanceChoice {
        get { AppearanceChoice(saved: UserDefaults.standard.string(forKey: AppearanceChoice.key)) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: AppearanceChoice.key) }
    }

    /// Sets the appearance of the whole app, so every window follows it (the main window, the dictation preview,
    /// Review, the Setup Assistant, the meeting panels, alerts): nil follows macOS.
    func applyAppearance() {
        NSApplication.shared.appearance = switch appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    func changeAppearance(to choice: AppearanceChoice) {
        appearance = choice
        applyAppearance()
        updateSettings()
    }

    /// The section the window last showed, in this run or an earlier one; History when none was saved.
    private var lastMainSection: MainSection {
        if let current = mainWindow?.current { return current }
        return UserDefaults.standard.string(forKey: MainWindowLaunch.lastSectionKey)
            .flatMap(MainSection.init(storageName:)) ?? .history
    }

    /// A launch the Setup Assistant and Settings (dictation off) left alone: the main window opens when the setting
    /// is on, on Meetings while a meeting records (the app reattached to it), else on the section it last showed.
    /// A manual launch is the user asking for the app, so the window comes forward like any app's.
    func openMainWindowAtLaunch(force: Bool = false) {
        guard force || openWindowAtLaunch else { return }
        let name = MainWindowLaunch.section(
            lastUsed: UserDefaults.standard.string(forKey: MainWindowLaunch.lastSectionKey),
            known: Set(MainSection.allCases.map(\.storageName)),
            meetingRecording: meetingRecordingAtLaunch)
        showMainWindow(MainSection(storageName: name) ?? .history)
    }

    /// A recorder is starting, recording, or saving (the app reattached to it at launch): Meetings shows its progress.
    var meetingRecordingAtLaunch: Bool {
        switch meeting.controller?.state {
        case .starting, .active, .finishing: return true
        case .idle, .failed, nil: return false
        }
    }

    /// A section came on screen (nil: the window closed).
    private func mainSectionChanged(_ section: MainSection?) {
        // Saved for the next launch, except Settings: it also opens on its own (a launch with dictation off, a refused
        // enable), and a launch opens where the user works.
        if let section, section != .settings {
            UserDefaults.standard.set(section.storageName, forKey: MainWindowLaunch.lastSectionKey)
        }
        if section == .settings {
            startSettingsRefresh()
        } else {
            stopSettingsRefresh()
        }
        if section.map(Self.showsHistory) == true { history.reload() }
        updateSettings()
    }

    /// The sections that show what the history keeps: History, and Settings' count and Clear History….
    private static func showsHistory(_ section: MainSection) -> Bool {
        section == .history || section == .settings
    }

    // MARK: - Menu actions (status menu and main menu)

    /// ⌘1 … ⌘5 in the main menu.
    @objc func showMainSection(_ sender: NSMenuItem) {
        guard let section = MainSection(rawValue: sender.tag) else { return }
        showMainWindow(section)
    }

    /// "Open Voice is Local" (⌘0), and a click on the Dock icon with the window closed: the window on the section it
    /// last showed (in this run or an earlier one), or History.
    @objc func showMainWindowFromMenu(_ sender: Any?) {
        showMainWindow(lastMainSection)
    }

    @objc func showSettingsFromMenu(_ sender: Any?) { showSetup() }

    /// ⌘F: the section's search field, while the main window is key.
    @objc func focusSearch(_ sender: Any?) {
        guard let mainWindow, mainWindow.isKey, mainWindow.focusSearch() else {
            NSSound.beep()
            return
        }
    }

    /// The status menu's window items: Stop Reading Aloud while the shortcut's reading plays, and Open Voice is Local
    /// ⌘0. History, Meetings and Settings are the window's sidebar.
    func addWindowItems(to menu: NSMenu) {
        addReadAloudItem(to: menu)
        let open = item("Open Voice is Local", #selector(showMainWindowFromMenu(_:)))
        open.keyEquivalent = "0"
        open.keyEquivalentModifierMask = .command
        menu.addItem(open)
    }

    /// A click on the Dock icon (the app is regular while one of its windows is open, the live transcript or Review
    /// included) brings back the main window: restored from the Dock when minimised, else opened on the section it
    /// last showed. With the main window on screen, AppKit's own handling brings the app forward.
    @objc func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if startup.isLoading {
            startup.reopenRequested = true
            showStartupProgress()
            return false
        }
        if let mainWindow, mainWindow.isMiniaturized {
            mainWindow.restoreFromDock()
            return false
        }
        guard mainWindow?.isVisible != true else { return true }
        showMainWindowFromMenu(nil)
        return false
    }
}
