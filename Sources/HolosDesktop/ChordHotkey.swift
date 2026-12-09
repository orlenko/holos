import Carbon
import Foundation

/// Why a key chord could not be registered.
public enum ChordHotkeyError: Error, LocalizedError, Equatable, Sendable {
    /// Another app holds the same chord.
    case taken(String)
    case failed(String, OSStatus)

    public var errorDescription: String? {
        switch self {
        case .taken(let chord): "\(chord) is already used by another app."
        case .failed(let chord, let status): "\(chord) could not be set up as a shortcut (error \(status))."
        }
    }
}

/// A complete tap is a matching press and release. Repeat presses only arm one release.
struct HotkeyTap {
    private enum Phase { case idle, pressed, discardThroughRelease }
    private var phase = Phase.idle

    mutating func receive(isPressed: Bool) -> Bool {
        if isPressed {
            if phase == .idle { phase = .pressed }
            return false
        }
        let completesTap = phase == .pressed
        phase = .idle
        return completesTap
    }

    mutating func interrupt() {
        if phase == .pressed { phase = .discardThroughRelease }
    }
}

/// A registered global key chord through Carbon (`RegisterEventHotKey`), whichever app is in front.
/// Unlike the hold-to-talk tap (`GlobalHotkeyMonitor`) it needs no
/// Accessibility or Input Monitoring permission.
///
/// Invariants:
/// 1. While registered (`isRunning`), the monitor is retained by its event handler's context, and `stop` releases it.
/// 2. Each monitor answers only its own hot key ID; other hot keys' events go on to their handlers.
/// 3. An exclusive tap acts on a matched release, at most once per physical press.
@MainActor public final class ChordHotkey {
    public enum Trigger: Sendable { case press, exclusiveTap }

    public struct Chord: Sendable, Equatable {
        public let keyCode: UInt32
        /// Carbon modifier flags (`cmdKey`, `optionKey`, …).
        public let modifiers: UInt32
        /// As menus write it ("⌃⌥⌘R").
        public let title: String
    }

    /// ⌃⌥⌘R: read the selection aloud.
    nonisolated public static let readSelection = Chord(keyCode: UInt32(kVK_ANSI_R),
                                            modifiers: UInt32(controlKey | optionKey | cmdKey), title: "⌃⌥⌘R")
    // No Option modifier: the hold-to-dictate tap can reserve Right Option before later modifiers go down.
    nonisolated public static let recordAudioR = Chord(keyCode: UInt32(kVK_ANSI_R),
                                            modifiers: UInt32(controlKey | shiftKey | cmdKey), title: "⌃⇧⌘R")
    nonisolated public static let recordAudioM = Chord(keyCode: UInt32(kVK_ANSI_M),
                                            modifiers: UInt32(controlKey | shiftKey | cmdKey), title: "⌃⇧⌘M")
    /// "HLOS": the signature of this app's hot key IDs.
    private static let signature: OSType = 0x484C_4F53
    private static var lastID: UInt32 = 0

    public let chord: Chord
    private let id: UInt32
    private let onPress: @MainActor () -> Void
    private let trigger: Trigger
    private var tap = HotkeyTap()
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var retainedContext: UnsafeMutableRawPointer?

    public var isRunning: Bool { hotKey != nil }

    public init(_ chord: Chord, trigger: Trigger = .press, onPress: @escaping @MainActor () -> Void) {
        self.chord = chord
        self.trigger = trigger
        self.onPress = onPress
        Self.lastID += 1
        self.id = Self.lastID
    }

    public func start() throws {
        guard hotKey == nil else { return }
        let context = Unmanaged.passRetained(self).toOpaque()  // invariant 1
        var specs = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))]
        if trigger == .exclusiveTap {
            specs.append(EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)))
        }
        var installed: EventHandlerRef?
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var pressed = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed) == noErr else {
                return OSStatus(eventNotHandledErr)
            }
            let isPressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            // Carbon calls application event handlers on the main thread.
            return MainActor.assumeIsolated {
                Unmanaged<ChordHotkey>.fromOpaque(userData).takeUnretainedValue().handle(pressed, isPressed: isPressed)
            }
        }, specs.count, &specs, context, &installed)
        guard status == noErr, let installed else {
            Unmanaged<ChordHotkey>.fromOpaque(context).release()
            throw ChordHotkeyError.failed(chord.title, status)
        }
        var registered: EventHotKeyRef?
        let registration = RegisterEventHotKey(chord.keyCode, chord.modifiers,
                                               EventHotKeyID(signature: Self.signature, id: id),
                                               GetApplicationEventTarget(),
                                               trigger == .exclusiveTap ? UInt32(kEventHotKeyExclusive) : 0, &registered)
        guard registration == noErr, let registered else {
            RemoveEventHandler(installed)
            Unmanaged<ChordHotkey>.fromOpaque(context).release()
            throw registration == OSStatus(eventHotKeyExistsErr)
                ? ChordHotkeyError.taken(chord.title) : ChordHotkeyError.failed(chord.title, registration)
        }
        handler = installed
        hotKey = registered
        retainedContext = context
    }

    public func stop() {
        tap = HotkeyTap()
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
        if let retainedContext {
            Unmanaged<ChordHotkey>.fromOpaque(retainedContext).release()
            self.retainedContext = nil
        }
    }

    public func resetTap() { tap.interrupt() }

    /// Invariant 2: only this monitor's hot key.
    private func handle(_ pressed: EventHotKeyID, isPressed: Bool) -> OSStatus {
        guard pressed.signature == Self.signature, pressed.id == id else { return OSStatus(eventNotHandledErr) }
        if trigger == .press ? isPressed : tap.receive(isPressed: isPressed) { onPress() }
        return noErr
    }
}
