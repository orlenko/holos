import AppKit
import HolosMeeting

extension MeetingsPane {
    static let noMeetings = SectionEmptyView.Content(
        symbol: "waveform", title: "No meetings yet",
        text: "Start a meeting with a live transcript, or record just the audio. Both stay on this Mac.")

    var onStartRecording: (() -> Void)? {
        get { listState.onStartRecording }
        set { listState.onStartRecording = newValue; updateButtons() }
    }

    var onStartAudioRecording: (() -> Void)? {
        get { listState.onStartAudioRecording }
        set { listState.onStartAudioRecording = newValue; updateButtons() }
    }

    @objc func startRecording() {
        guard canStartRecording else { return }
        listState.onStartRecording?()
    }

    func makeListHeader(search: NSSearchField) -> NSStackView {
        startButton.bezelStyle = .push
        startButton.bezelColor = .controlAccentColor
        startButton.target = self
        startButton.action = #selector(startRecording)
        startButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        recordAudioButton.bezelStyle = .push
        recordAudioButton.target = self
        recordAudioButton.action = #selector(recordAudio)
        recordAudioButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        selectionActions.makeMenu = { [weak self] in self?.selectionMenu() }
        selectionActions.toolTip = "Actions for the selected meetings"
        selectionActions.setAccessibilityLabel("Actions for the selected meetings")
        selectionActions.setContentCompressionResistancePriority(.required, for: .horizontal)
        search.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let header = NSStackView(views: [search, startButton, recordAudioButton, selectionActions])
        header.spacing = 8
        return header
    }

    @objc func recordAudio() {
        guard recorderIsIdle else { return }
        listState.onStartAudioRecording?()
    }

    func canTranscribeRecording(_ summary: SessionSummary) -> Bool {
        summary.state == .audioOnly && summary.chunkCount > 0
            && summary.transcriptID == nil && !summary.transcriptRefused && !summary.audioDeleted && !isBusy(summary)
    }

    /// A finished recording whose audio file is missing. An interrupted one gets its file from Recover.
    func canCreateRecordingFile(_ summary: SessionSummary) -> Bool {
        summary.isAudioRecording && !summary.hasAudioRecordingFile && !summary.audioDeleted && summary.chunkCount > 0
            && [.audioOnly, .recovered].contains(summary.state) && !MeetingActionPolicy.isLive(summary)
            && !isBusy(summary)
    }

    @objc func createRecordingFileItem(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        rowAction(.createRecordingFile, sessionID: id)
    }

    @objc func transcribeRecordingItem(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        rowAction(.transcribeRecording, sessionID: id)
    }

    @objc func revealRecordingItem(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        rowAction(.revealRecording, sessionID: id)
    }

    func addAudioRecordingItems(to menu: NSMenu, summary: SessionSummary) {
        let actions = rowActions(summary)
        for (kind, selector) in [(MeetingRowActionsView.Kind.transcribeRecording, #selector(transcribeRecordingItem)),
                                 (.createRecordingFile, #selector(createRecordingFileItem)),
                                 (.revealRecording, #selector(revealRecordingItem))] where actions.contains(kind) {
            let item = NSMenuItem(title: kind.title, action: selector, keyEquivalent: "")
            item.target = self
            item.representedObject = summary.id
            menu.addItem(item)
        }
    }

    /// A meeting's Rename action edits its name without returning to a hidden list row.
    func renameOnMeetingScreen(_ summary: SessionSummary) {
        guard let window = view.window, window.attachedSheet == nil else { return }
        let edit = MeetingRenameEdit(summary)
        let field = NSTextField(string: edit.text)
        field.frame.size = NSSize(width: 340, height: 24)
        let alert = NSAlert()
        alert.messageText = "Rename Meeting"
        alert.informativeText = "Leave the name empty to use the generated title or default name."
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] result in
            guard result == .alertFirstButtonReturn, let request = edit.request(typed: field.stringValue) else { return }
            self?.runRename?(summary, request)
        }
        window.attachedSheet?.makeFirstResponder(field)
    }

    /// Actions are rebuilt at each click so processing and destructive-action availability stay current.
    func advancedMenu(sessionID: String) -> NSMenu? {
        guard let summary = activeMeeting, summary.id == sessionID else { return nil }
        let menu = NSMenu()
        fill(menu, summary: summary)
        return menu.items.first { $0.title == "Advanced" }?.submenu
    }

    /// The ··· beside the search: the selection's Advanced items, then its deletion, which the list's other ways to it
    /// are ⌫ and the right-click menu.
    func selectionMenu() -> NSMenu? {
        let root = NSMenu()
        fill(root, clickedRow: table.selectedRow)
        guard let advanced = root.items.first(where: { $0.title == "Advanced" })?.submenu else { return nil }
        if let delete = root.items.first(where: { $0.title.hasPrefix("Delete") }) {
            root.removeItem(delete)
            advanced.addItem(.separator())
            advanced.addItem(delete)
        }
        return advanced
    }
}
