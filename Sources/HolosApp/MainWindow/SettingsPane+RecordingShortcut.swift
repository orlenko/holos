import AppKit
import HolosDesktop

extension SettingsPane {
    func recordingShortcutRow(onChoose: @escaping (AudioRecordingHotkeyChoice) -> Void) -> NSView {
        recordingShortcutView.onChoose = onChoose
        addItem(.meetings, RecordingShortcutSettingsView.title, caption: RecordingShortcutSettingsView.hint,
                keywords: ["hotkey", "global", "keyboard", "voice memo", "mic", "start", "stop", "audio"],
                views: [recordingShortcutView], focus: recordingShortcutView.popup)
        return recordingShortcutView
    }
}

/// Shows the registered setting, including a failed attempt that did not replace the previous choice.
///
/// Invariants:
/// 1. The popup and help display the model supplied by the app. Choosing a row requests a change, not a save.
@MainActor
final class RecordingShortcutSettingsView: NSStackView {
    static let title = "Audio recording shortcut"
    static let hint = "Press once to start microphone-only recording. Press again to stop and save in Meetings."
    let popup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let detail = NSTextField(wrappingLabelWithString: hint)
    var onChoose: ((AudioRecordingHotkeyChoice) -> Void)?

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 4
        let title = NSTextField(wrappingLabelWithString: Self.title)
        title.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        detail.textColor = .secondaryLabelColor
        detail.font = .systemFont(ofSize: 11)
        for choice in AudioRecordingHotkeyChoice.allCases {
            popup.addItem(withTitle: choice.title)
            popup.lastItem?.representedObject = choice.rawValue
        }
        popup.target = self
        popup.action = #selector(chosen)
        popup.setAccessibilityLabel(Self.title)
        popup.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for view in [title, popup, detail] {
            addArrangedSubview(view)
            view.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor).isActive = true
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func update(_ choice: AudioRecordingHotkeyChoice, problem: String?) {
        if let item = popup.itemArray.first(where: { ($0.representedObject as? String) == choice.rawValue }) {
            popup.select(item)
        }
        detail.stringValue = problem ?? Self.hint
        detail.textColor = problem == nil ? .secondaryLabelColor : .systemOrange
    }

    @objc private func chosen() {
        guard let raw = popup.selectedItem?.representedObject as? String,
              let choice = AudioRecordingHotkeyChoice(rawValue: raw) else { return }
        onChoose?(choice)
    }
}
