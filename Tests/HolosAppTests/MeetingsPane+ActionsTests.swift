import AppKit
import HolosCore
import HolosMeeting
import HolosStorage
import HolosTestSupport
import Testing
@testable import HolosApp

@MainActor
struct MeetingsPaneActionsTests {
    @Test func renameShortcutSavesWhileTheMeetingIsTranscribing() throws {
        let temp = try TemporaryDirectory("meeting-rename-processing")
        defer { temp.remove() }
        let (window, pane) = try LiveMeetingViewTests.meetings(size: .init(width: 1000, height: 700), root: temp.url)
        let summary = SessionSummary(id: "generated-id", directory: temp.url, name: "Generated recording",
                                     createdAt: .now, source: .system, state: .processing,
                                     manifestStatus: "processing", liveness: .processing)
        pane.show([summary], people: [:], freeBytes: nil)
        pane.update(running: [summary.id: "Transcribing…"])
        let table = try #require(MainWindowNarrowTests.allViews(pane.view).compactMap { $0 as? KeyTableView }.first)
        table.selectRowIndexes(IndexSet(integer: try #require(pane.rowIndex(of: summary.id))), byExtendingSelection: false)
        var saved: MeetingRenameRequest?
        pane.runRename = { selected, request in
            #expect(selected.id == summary.id)
            saved = request
        }
        let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "r",
            charactersIgnoringModifiers: "r", isARepeat: false, keyCode: 15))
        table.keyDown(with: key)
        let row = try #require(table.view(atColumn: 0, row: table.selectedRow, makeIfNecessary: true) as? MeetingRowView)
        let editor = try #require(MainWindowNarrowTests.allViews(row).compactMap { $0 as? NSTextField }
            .first { $0.isEditable && !$0.isHidden })
        editor.stringValue = "Generated updated title"
        #expect(row.control(editor, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:))))
        #expect(saved == .user("Generated updated title"))
        let menu = NSMenu()
        pane.fill(menu, summary: summary)
        #expect(menu.items.first { $0.title == "Advanced" }?.submenu?.items
            .first { $0.title == "Rename…" }?.isEnabled == true)
    }

    @Test func startRecordingUsesTheInjectedMenuActionAndFollowsRecorderAvailability() throws {
        let temp = try TemporaryDirectory("meeting-start-action")
        defer { temp.remove() }
        let (window, pane) = try LiveMeetingViewTests.meetings(size: .init(width: 601, height: 560), root: temp.url)
        var starts = 0
        pane.onStartRecording = { starts += 1 }
        var audioStarts = 0
        pane.onStartAudioRecording = { audioStarts += 1 }
        pane.show([], people: [:], freeBytes: nil)
        let button = pane.startButton
        let audio = pane.recordAudioButton
        #expect(!button.isHidden && !audio.isHidden)
        #expect(audio.isEnabled)
        audio.performClick(nil)
        #expect(audioStarts == 1)
        #expect(button.isEnabled)
        button.performClick(nil)
        #expect(starts == 1)
        pane.update(meetingState: MeetingRecordingControlsTests.active(.recording))
        #expect(!button.isEnabled)
        #expect(!audio.isEnabled)
        pane.startRecording()
        pane.recordAudio()
        #expect(starts == 1, "An action arriving after recording starts is refused.")
        #expect(audioStarts == 1)
        pane.update(meetingState: .idle)
        #expect(button.isEnabled)
        button.performClick(nil)
        #expect(starts == 2)
        window.contentView?.layoutSubtreeIfNeeded()
        #expect(MainWindowNarrowTests.brokenConstraints(in: pane.view).isEmpty)
    }

    @Test func onlyAnIdleUntranscribedRecordingOffersTheTranscribeAction() throws {
        let temp = try TemporaryDirectory("meeting-transcribe-action")
        defer { temp.remove() }
        var invoked: String?
        let (_, pane) = try LiveMeetingViewTests.meetings(size: .init(width: 780, height: 560), root: temp.url) {
            action, summary in if action == .transcribeRecording { invoked = summary.id }
        }
        var summary = SessionSummary(id: "recording", directory: temp.url, name: "Recording",
            createdAt: .now, source: .microphone, state: .audioOnly, manifestStatus: ArchiveStatus.audioOnly,
            chunkCount: 1, liveness: .exited, hasAudioRecordingFile: true)
        pane.show([summary], people: [:], freeBytes: nil)
        #expect(pane.rowActions(summary).contains(.transcribeRecording))
        let menu = NSMenu()
        pane.fill(menu, clickedRow: try #require(pane.rowIndex(of: summary.id)))
        #expect(pane.selectionMenu()?.items.first?.title == "Transcribe Recording…")
        pane.rowAction(.transcribeRecording, sessionID: summary.id)
        #expect(invoked == summary.id)
        pane.update(running: [summary.id: "Transcribing recording…"])
        #expect(!pane.rowActions(summary).contains(.transcribeRecording))
        pane.update(running: [:])
        summary.state = .recovered
        summary.transcriptID = "transcript"
        #expect(!pane.rowActions(summary).contains(.transcribeRecording))
        #expect(pane.rowActions(summary).contains(.revealRecording))
    }

    @Test func onlyAFinishedRecordingWithoutItsFileOffersToCreateIt() throws {
        let temp = try TemporaryDirectory("meeting-create-recording-file")
        defer { temp.remove() }
        var invoked: String?
        let (_, pane) = try LiveMeetingViewTests.meetings(size: .init(width: 780, height: 560), root: temp.url) {
            action, summary in if action == .createRecordingFile { invoked = summary.id }
        }
        let recording = SessionSummary(id: "recording", directory: temp.url, name: "Recording",
            createdAt: .now, source: .microphone, state: .audioOnly, manifestStatus: ArchiveStatus.audioOnly,
            chunkCount: 1, liveness: .exited, isAudioRecording: true)
        pane.show([recording], people: [:], freeBytes: nil)
        #expect(pane.rowActions(recording).contains(.createRecordingFile))
        #expect(!pane.rowActions(recording).contains(.revealRecording))
        pane.fill(NSMenu(), clickedRow: try #require(pane.rowIndex(of: recording.id)))
        #expect(pane.selectionMenu()?.items.map(\.title).contains("Create Audio File") == true)
        pane.rowAction(.createRecordingFile, sessionID: recording.id)
        #expect(invoked == recording.id)
        let changes: [(String, (inout SessionSummary) -> Void)] = [
            ("it has its file", { $0.hasAudioRecordingFile = true }),
            ("it is a meeting", { $0.isAudioRecording = false }),
            ("its audio is deleted", { $0.audioDeleted = true }),
            ("it has no audio", { $0.chunkCount = 0 }),
            ("Recover makes the file", { $0.state = .interrupted }),
            ("its recorder still saves it", { $0.liveness = .processing }),
        ]
        for (reason, change) in changes {
            var other = recording
            change(&other)
            #expect(!pane.rowActions(other).contains(.createRecordingFile), "\(reason)")
        }
    }

    @Test func anOpenMeetingKeepsItsAdvancedActionsWhenItsTitleLeavesTheSearch() throws {
        let temp = try TemporaryDirectory("meeting-menu-search")
        defer { temp.remove() }
        let (_, pane) = try LiveMeetingViewTests.meetings(size: .init(width: 1000, height: 700), root: temp.url)
        var summary = SessionSummary(id: "generated-id", directory: temp.url, name: "First title", createdAt: .now,
                                     source: .system, state: .complete, manifestStatus: "complete", liveness: .exited)
        pane.show([summary], people: [:], freeBytes: nil)
        let search = try #require(pane.searchField)
        search.stringValue = "First"
        _ = NSApplication.shared.sendAction(try #require(search.action), to: search.target, from: search)
        pane.showLive(sessionID: summary.id, directory: temp.url)
        summary.name = "Second title"
        pane.show([summary], people: [:], freeBytes: nil)
        let menu = try #require(pane.advancedMenu(sessionID: summary.id))
        #expect(menu.items.contains { $0.title == "Clean Up" })
        #expect(menu.items.contains { $0.title == "Rename…" })
        #expect(pane.selectedSessionIDs == [summary.id])
        pane.showList()
    }

    @Test(.timeLimit(.minutes(1)))
    func aForegroundJobShowsProgressEvenWhenTheSavedManifestIsComplete() async throws {
        let temp = try TemporaryDirectory("meeting-foreground-progress")
        defer { temp.remove() }
        let archive = try SessionArchive.create(root: temp.url, name: "Generated meeting", source: .system,
                                                locale: "en-CA", backend: .speech)
        try await archive.finish(status: ArchiveStatus.complete)
        let progress = PostProcessingProgress(stage: .diarize, fraction: 0.4, message: "Processing")
        let record = PostProcessingRecord(sessionID: archive.id, state: .running, progress: progress,
                                          pid: 1, startedAt: .now, updatedAt: .now)
        try AtomicFile.writeJSON(record, to: SessionPaths.postprocess(archive.directory))
        let (_, pane) = try LiveMeetingViewTests.meetings(size: .init(width: 1000, height: 700), root: temp.url)
        defer { pane.sectionDidHide() }
        pane.update(running: [archive.id: "Labelling speakers"])
        pane.refresh()
        #expect(await eventually { pane.listState.progress[archive.id] == progress })
    }

    @Test func theMeetingScreenAdoptsReviewWhenAnExternalJobReleasesIt() throws {
        let temp = try TemporaryDirectory("meeting-external-job")
        defer { temp.remove() }
        NSApplication.shared.setActivationPolicy(.prohibited)
        var opens = 0
        let pane = MeetingsPane(root: temp.url, perform: { _, _ in }, openReview: { _ in opens += 1 },
                                beginUsing: { _, _ in true }, endUsing: { _ in },
                                liveHeader: { _, _ in .init(name: "Generated meeting", phase: .saved, detail: "") })
        pane.sectionDidShow()
        defer { pane.sectionDidHide(); pane.showList() }
        var summary = SessionSummary(id: "generated-id", directory: temp.url, name: "Generated meeting",
                                     createdAt: .now, source: .system, state: .complete, manifestStatus: "complete",
                                     speakerState: .labelled, runID: "generated-run", liveness: .exited,
                                     jobInProgress: "Generated processing job")
        pane.show([summary], people: [:], freeBytes: nil)
        pane.showLive(sessionID: summary.id, directory: temp.url)
        pane.refreshLiveHeader()
        #expect(opens == 0)
        #expect(pane.live?.contentState.requestedReview == false)
        summary.jobInProgress = nil
        pane.show([summary], people: [:], freeBytes: nil)
        pane.refreshLiveHeader()
        #expect(opens == 1)
    }

    @Test func rowTooltipOffersRenameByTheRenameRuleWithoutTheMeetingsFiles() throws {
        let temp = try TemporaryDirectory("meeting-tooltip-absent")
        defer { temp.remove() }
        let (_, pane) = try LiveMeetingViewTests.meetings(size: .init(width: 1000, height: 700), root: temp.url)
        let absent = temp.url.appendingPathComponent("absent.holos")
        let summary = SessionSummary(id: "generated-id", directory: absent, name: "Generated meeting",
                                     createdAt: .now, source: .system, state: .complete,
                                     manifestStatus: "complete", liveness: .exited)
        let hint = "Press ⌘R to rename."
        #expect(pane.toolTip(summary, isLive: false).contains(hint))

        pane.show([summary], people: [:], freeBytes: nil)
        pane.update(running: [summary.id: "Transcribing…"])
        #expect(pane.toolTip(summary, isLive: false).contains(hint))
        #expect(pane.enabledActions(summary).contains(.rename))

        var damaged = summary
        damaged.state = .damaged
        #expect(!pane.toolTip(damaged, isLive: false).contains(hint))
        #expect(!pane.enabledActions(damaged).contains(.rename))

        var metadataProblem = summary
        metadataProblem.metadataProblem = "Generated read error"
        #expect(!pane.toolTip(metadataProblem, isLive: false).contains(hint))
        #expect(!pane.enabledActions(metadataProblem).contains(.rename))

        #expect(!pane.toolTip(summary, isLive: true).contains(hint))
    }
}
