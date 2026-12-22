import AppKit
import CoreGraphics
import HolosAudio
import HolosCore
import HolosDesktop
import HolosMeeting
import HolosSpeech

extension HolosAppDelegate {
    func audioRecordingItem() -> NSMenuItem {
        let audio = NSMenuItem(title: "Record Audio…", action: #selector(startAudioRecording), keyEquivalent: "")
        audio.target = self
        return audio
    }

    func chooseAudioRecordingLanguage(_ summary: SessionSummary) {
        Task { [weak self] in
            guard let self else { return }
            await loadLanguages()
            guard let pane = meeting.meetingsPane, pane.view.window?.isVisible == true else { return }
            let locales = meetingLocaleGroups.flatMap { $0 }
            guard !locales.isEmpty else {
                showMeetingAlert("No transcription languages available", "Try again when the speech languages finish loading.")
                return
            }
            let picker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26), pullsDown: false)
            picker.setAccessibilityLabel("Recording language")
            for locale in locales {
                let item = NSMenuItem(title: DictationLanguage.name(of: locale), action: nil, keyEquivalent: "")
                item.representedObject = locale
                picker.menu?.addItem(item)
            }
            if let preferred = meetingLocales?.first, let index = locales.firstIndex(of: preferred) {
                picker.selectItem(at: index)
            }
            let alert = NSAlert()
            alert.messageText = "Transcribe “\(Self.short(summary.displayTitle))”?"
            alert.informativeText = "Choose the language spoken in the recording. Transcription stays on this Mac and leaves the audio unchanged."
            alert.accessoryView = picker
            alert.addButton(withTitle: "Transcribe")
            alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
            guard alert.runModal() == .alertFirstButtonReturn, let locale = picker.selectedItem?.representedObject as? String else {
                return
            }
            guard await prepareRecordingSpeechModel(locale, sessionID: summary.id) else { return }
            startMeetingCommand(.transcribeRecording, summary,
                arguments: ["session", "recover", summary.directory.path, "--recording-locale=\(locale)", "--json"],
                doing: "Transcribing recording…")
        }
    }

    private func prepareRecordingSpeechModel(_ locale: String, sessionID: String) async -> Bool {
        guard let controller = meeting.controller,
              controller.beginUsing(sessionID, for: "Checking speech model…") else { return false }
        defer { controller.endUsing(sessionID) }
        do {
            let status = try await AppleSpeechEngine.assetStatus(locale: locale, backend: .speech)
            if status == "installed" { return true }
            guard status == "supported" || status == "downloading" else {
                showMeetingAlert("Speech model unavailable", "Choose a different language and try again.")
                return false
            }
            let alert = NSAlert()
            alert.messageText = "Download \(DictationLanguage.name(of: locale)) speech model?"
            alert.informativeText = "The audio stays local. Voice is Local will transcribe it when the model is installed."
            alert.addButton(withTitle: "Download and Transcribe")
            alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
            guard alert.runModal() == .alertFirstButtonReturn else { return false }
            guard controller.continueUsing(sessionID, for: "Downloading speech model…") else { return false }
            try await AppleSpeechEngine.installAssets(locale: locale, backend: .speech)
            return true
        } catch {
            showMeetingAlert("Could not prepare the speech model", error.localizedDescription)
            return false
        }
    }

    func showTranscribedRecording(_ summary: SessionSummary) {
        guard let pane = meeting.meetingsPane, pane.canPresentReview,
              pane.selectedSessionIDs == [summary.id] else { return }
        pane.showLive(sessionID: summary.id, directory: summary.directory)
    }

    static func recordingFileTitle(name: String, code: Int32) -> String {
        code == 0 ? "The audio file of “\(name)” is ready." : "Voice is Local could not make the audio file of “\(name)”."
    }

    /// What Recover does to an interrupted recording, for the question after launch and the one in Meetings.
    static func recoveryExplanation(_ summary: SessionSummary) -> String {
        summary.isAudioRecording
            ? "Voice is Local indexes the saved audio and makes the audio file. Nothing is transcribed."
            : "Voice is Local indexes the saved audio, rebuilds the transcript from what was transcribed while recording, transcribes the rest, and labels speakers. Saved audio is never changed."
    }

    /// Recover makes a recording's missing file; nothing is transcribed or labelled.
    func createRecordingFile(_ summary: SessionSummary) {
        startMeetingCommand(.createRecordingFile, summary,
            arguments: ["session", "recover", summary.directory.path, "--no-postprocess", "--json"],
            doing: "Preparing the audio file…")
    }

    static func recordingTranscriptTitle(name: String, code: Int32) -> String {
        switch code {
        case 0: "Transcribed “\(name)”."
        case 3: "Transcribed “\(name)”, with a warning."
        default: "Voice is Local could not transcribe “\(name)”."
        }
    }

    @objc func startAudioRecording() {
        guard let controller = meeting.controller else { return }
        let sources = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 242, height: 26), pullsDown: false)
        sources.addItem(withTitle: "Microphone")
        if CGPreflightScreenCaptureAccess() { sources.addItem(withTitle: "Microphone and computer audio") }
        sources.setAccessibilityLabel("Audio source")

        let alert = NSAlert()
        alert.messageText = "Record Audio"
        alert.informativeText = "Save a recording without a transcript. Tell everyone you are recording."
        alert.accessoryView = sources
        alert.addButton(withTitle: "Record Audio")
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        NSApplication.shared.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        do {
            try beginAudioRecording(controller, source: sources.indexOfSelectedItem == 1 ? .microphoneAndSystem : .microphone)
            showMeetingsWindow(selecting: controller.state.sessionID)
        } catch {
            let failure = NSAlert(error: error)
            failure.runModal()
        }
    }

    private func beginAudioRecording(_ controller: MeetingController, source: AudioSource,
                                     allowMicrophonePrompt: Bool = true) throws {
        let name = MeetingStartSettings.defaultName(now: Date(), timeZone: .current, prefix: "Recording")
        var settings = MeetingStartSettings(name: name, source: source, microphone: .systemDefault)
        settings.audioOnly = true
        settings.allowMicrophonePrompt = allowMicrophonePrompt
        meeting.notice = nil
        try meeting.recordingShortcut.launchOwnedRecording { try controller.start(settings, id: $0) }
    }

    func setUpAudioRecordingShortcut() {
        meeting.recordingShortcut.restore { [weak self] in self?.toggleAudioRecordingFromShortcut() }
    }

    func changeAudioRecordingShortcut(_ choice: AudioRecordingHotkeyChoice) {
        meeting.recordingShortcut.configure(choice) { [weak self] in self?.toggleAudioRecordingFromShortcut() }
        updateSettings()
    }

    private func toggleAudioRecordingFromShortcut() {
        guard let controller = meeting.controller else { return }
        let intent = AudioRecordingShortcutIntent.decide(controller.state, recordingID: meeting.recordingShortcut.recordingID,
            stopEnabled: MeetingRecordingControls(controller).stopEnabled)
        switch intent {
        case .stop:
            // No confirmation for the explicitly enabled toggle. Permission is never checked on stop.
            controller.confirmStop()
        case .start:
            guard NSApp.modalWindow == nil else { return }
            guard AudioCapture.microphonePermission == "authorized" else {
                audioRecordingShortcutProblem("Allow microphone access in Voice is Local Settings before using the recording shortcut.")
                return
            }
            do {
                try beginAudioRecording(controller, source: .microphone, allowMicrophonePrompt: false)
            } catch {
                audioRecordingShortcutProblem(error.localizedDescription)
            }
        case .alreadyBusy:
            audioRecordingShortcutProblem("The recording shortcut does not stop the current meeting or an external recording.")
        case .wait:
            break
        }
    }

    private func audioRecordingShortcutProblem(_ message: String) {
        meeting.notice = message
        if isBusy { rebuildMenu() } else { show(message, attention: true) }
    }

    static func savingCaptureText(_ status: RecorderStatus, name: String) -> String {
        if status.recordsWithoutTranscript {
            return "Saving \(name) — preparing the audio file…"
        }
        return "Saving \(name) — finishing the transcript…"
    }
}
