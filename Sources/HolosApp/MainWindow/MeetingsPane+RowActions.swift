import AppKit
import HolosMeeting
import HolosStorage

/// The Meetings grid's row actions, Copy Path, and the rename a click on a selected meeting's name starts.
extension MeetingsPane {
    static func openTitle(for summary: SessionSummary) -> String {
        summary.state == .audioOnly && summary.transcriptID == nil && !summary.audioDeleted ? "Open Recording" : "Open"
    }

    func openMeetingRow(_ summary: SessionSummary) {
        guard summary.state == .audioOnly, summary.transcriptID == nil, !summary.audioDeleted else {
            showLive(sessionID: summary.id, directory: summary.directory)
            return
        }
        revealRecordingFile(summary, orOpenMeeting: true)
    }

    private func revealRecordingFile(_ summary: SessionSummary, orOpenMeeting: Bool = false) {
        let file = SessionPaths.audioRecording(summary.directory)
        // Older archives and failed exports still open in the normal meeting view.
        Task { [weak self] in
            let exists = await Task.detached { (try? AtomicFile.openForReading(file)) != nil }.value
            guard let self, !orOpenMeeting || selectedSession?.id == summary.id else { return }
            if exists { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            else if orOpenMeeting { showLive(sessionID: summary.id, directory: summary.directory) }
            else { NSSound.beep(); refresh() }
        }
    }

    /// The row actions each meeting offers (`MeetingRowActionsView`): Open and Copy Path always, View with a saved
    /// transcript, Delete Audio and Delete Meeting when `MeetingActionPolicy` allows them. Read from the catalog's snapshot only, since rows
    /// are drawn on the main actor; View checks the file when clicked.
    func rowActions(_ summary: SessionSummary) -> Set<MeetingRowActionsView.Kind> {
        var kinds: Set<MeetingRowActionsView.Kind> = [.open, .copyPath]
        if canTranscribeRecording(summary) { kinds.insert(.transcribeRecording) }
        if canCreateRecordingFile(summary) { kinds.insert(.createRecordingFile) }
        if summary.hasAudioRecordingFile && !summary.audioDeleted { kinds.insert(.revealRecording) }
        if summary.transcriptID != nil { kinds.insert(.view) }
        if SessionCompareRecognitionCommand.finished(summary.manifestStatus), summary.chunkCount > 0,
           !summary.audioDeleted, !isBusy(summary) { kinds.insert(.compare) }
        let allowed = MeetingActionPolicy.enabled(summary, inUse: isBusy(summary), hasExport: false, transcriptFiles: false)
        if allowed.contains(.deleteAudio) { kinds.insert(.deleteAudio) }
        if allowed.contains(.deleteMeeting) { kinds.insert(.deleteMeeting) }
        return kinds
    }

    /// VoiceOver's way to a row's actions (VO-⌘-Space), on any row: Open and ··· show only on the selected row or the one
    /// under the pointer, and a hidden control is not in the accessibility tree.
    func accessibilityActions(_ summary: SessionSummary) -> [NSAccessibilityCustomAction] {
        let offered = rowActions(summary), handler = actionHandler(summary.id)
        return MeetingRowActionsView.Kind.allCases.filter(offered.contains).map { kind in
            NSAccessibilityCustomAction(name: kind.title) {
                handler(kind)
                return true
            }
        }
    }

    /// The selection changed: a row may have become, or stopped being, the only one selected.
    func revealRowActions() {
        table.enumerateAvailableRowViews { row, _ in (row as? MeetingTableRowView)?.revealActions() }
    }

    /// What a row's Open and ··· call: `rowAction` on that row's meeting.
    func actionHandler(_ sessionID: String) -> (MeetingRowActionsView.Kind) -> Void {
        { [weak self] kind in self?.rowAction(kind, sessionID: sessionID) }
    }

    /// A row's action, on that row's meeting whatever is selected. A click on Open or ··· does not go through the table,
    /// so it cancels a pending rename here (`MeetingListState` invariant 2).
    func rowAction(_ kind: MeetingRowActionsView.Kind, sessionID: String) {
        listState.cancelPendingRename()
        guard let summary = sessions.first(where: { $0.id == sessionID }) else { return }
        switch kind {
        case .open:
            if let index = rowIndex(of: sessionID) {
                table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            }
            openMeetingRow(summary)
        case .transcribeRecording:
            guard canTranscribeRecording(summary) else { return NSSound.beep() }
            perform(.transcribeRecording, summary)
        case .createRecordingFile:
            guard canCreateRecordingFile(summary) else { return NSSound.beep() }
            perform(.createRecordingFile, summary)
        case .revealRecording:
            guard summary.hasAudioRecordingFile, !summary.audioDeleted else { return NSSound.beep() }
            revealRecordingFile(summary)
        case .compare:
            guard rowActions(summary).contains(.compare), let window = view.window,
                  let app = NSApp.delegate as? HolosAppDelegate else { return NSSound.beep() }
            app.compareRecognition(summary, in: window)
        case .view:
            let url = SessionPaths.export("md", in: summary.directory)
            guard Self.isRegularFile(url) else { return NSSound.beep() }
            NSWorkspace.shared.open(url)
        case .deleteAudio:
            guard enabledActions(summary).contains(.deleteAudio) else { return NSSound.beep() }
            perform(.deleteAudio, summary)
            updateButtons()
        case .deleteMeeting:
            guard enabledActions(summary).contains(.deleteMeeting) else { return NSSound.beep() }
            perform(.deleteMeeting, summary)
            updateButtons()
        case .copyPath:
            listState.pasteboard.clearContents()
            listState.pasteboard.setString(summary.directory.path, forType: .string)
        }
    }

    /// A click on the title of the meeting that was already the only one selected renames it once no second click
    /// follows, as in the Finder; a double-click opens it instead, and so does anything that opens a meeting
    /// meanwhile (Return, a row's Open).
    @objc func rowClicked() {
        listState.cancelPendingRename()
        let candidate = listState.renameCandidate
        listState.renameCandidate = nil
        let column = table.clickedColumn
        guard NSApp.currentEvent?.clickCount == 1, column >= 0, column < table.tableColumns.count,
              MeetingGridColumn(table.tableColumns[column]) == .name,
              let summary = session(at: table.clickedRow), summary.id == candidate,
              table.selectedRowIndexes.count == 1, let point = NSApp.currentEvent?.locationInWindow,
              let cell = table.view(atColumn: column, row: table.clickedRow, makeIfNecessary: false) as? MeetingRowView,
              cell.titleTextContains(point) else { return }
        let id = summary.id
        listState.pendingRename = Task { [weak self] in
            try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
            // Leaving the list (another section, the search field, another app) cancels it, as in the Finder.
            guard let self, !Task.isCancelled, self.live == nil, self.view.window?.isKeyWindow == true,
                  self.view.window?.firstResponder === self.table,
                  self.selectedSession?.id == id,
                  let current = self.sessions.first(where: { $0.id == id }),
                  self.enabledActions(current).contains(.rename) else { return }
            self.listState.pendingRename = nil
            self.beginRename(current)
        }
    }

    /// Fits the grid's columns to the list each time its width changes (`MeetingGridColumn.fit`).
    func fitColumnsToWidth() {
        guard let clip = table.enclosingScrollView?.contentView else { return }
        clip.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(listWidthChanged),
                                               name: NSView.frameDidChangeNotification, object: clip)
    }

    @objc private func listWidthChanged(_ notification: Notification) {
        guard let clip = notification.object as? NSView else { return }
        fitList(to: clip.bounds.width)
    }

    /// The menu's View Transcript: the Markdown transcript in the app that opens Markdown.
    @objc func viewTranscript(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        rowAction(.view, sessionID: id)
    }

    /// The menu's Copy Path: the meeting's folder.
    @objc func copyPath(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        rowAction(.copyPath, sessionID: id)
    }
}
