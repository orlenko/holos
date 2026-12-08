import AppKit
import CoreGraphics
import HolosAudio
import HolosCore
import HolosMeeting

extension HolosAppDelegate {
    func audioRecordingItem() -> NSMenuItem {
        let audio = NSMenuItem(title: "Record Audio…", action: #selector(startAudioRecording), keyEquivalent: "")
        audio.target = self
        return audio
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

        let name = MeetingStartSettings.defaultName(now: Date(), timeZone: .current, prefix: "Recording")
        var settings = MeetingStartSettings(name: name,
            source: sources.indexOfSelectedItem == 1 ? .microphoneAndSystem : .microphone,
            microphone: .systemDefault)
        settings.audioOnly = true
        meeting.notice = nil
        do {
            try controller.start(settings)
            showMeetingsWindow(selecting: controller.state.sessionID)
        } catch {
            let failure = NSAlert(error: error)
            failure.runModal()
        }
    }

    static func savingCaptureText(_ status: RecorderStatus, name: String) -> String {
        if status.recordsWithoutTranscript {
            return "Saving \(name) — preparing the audio file…"
        }
        return "Saving \(name) — finishing the transcript…"
    }
}

extension RecorderStatus {
    var recordsWithoutTranscript: Bool {
        !tracks.isEmpty && tracks.allSatisfy { $0.transcription == .off }
    }
}
