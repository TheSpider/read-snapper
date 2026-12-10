import AppKit
import Carbon.HIToolbox

/// A global keyboard shortcut (Carbon key code + Carbon modifier mask).
struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32
    var keyName: String

    static let `default` = Shortcut(keyCode: UInt32(kVK_ANSI_2),
                                    carbonModifiers: UInt32(cmdKey | shiftKey),
                                    keyName: "2")

    var displayString: String {
        var s = ""
        if carbonModifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + keyName
    }

    /// Builds a shortcut from a key event; nil if it has no usable modifier
    /// (bare function keys F1–F20 are allowed).
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }

        let code = Int(event.keyCode)
        let name = Self.specialKeyNames[code]
            ?? event.charactersIgnoringModifiers?.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ""
        guard !name.isEmpty else { return nil }

        let isFunctionKey = Self.functionKeyCodes.contains(code)
        let hasPrimaryModifier = mods & UInt32(cmdKey | optionKey | controlKey) != 0
        guard hasPrimaryModifier || isFunctionKey else { return nil }

        self.init(keyCode: UInt32(code), carbonModifiers: mods, keyName: name)
    }

    init(keyCode: UInt32, carbonModifiers: UInt32, keyName: String) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.keyName = keyName
    }

    private static let functionKeyCodes: Set<Int> = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    private static let specialKeyNames: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17",
        kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]
}

extension Shortcut {
    var modifierFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if carbonModifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        if carbonModifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        if carbonModifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if carbonModifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        return flags
    }

    /// The string NSMenuItem needs to display this key as a shortcut.
    var menuKeyEquivalent: String {
        func fn(_ code: Int) -> String { String(UnicodeScalar(UInt16(code)).map(Character.init) ?? " ") }
        let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                            kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
        let code = Int(keyCode)
        if let n = functionKeys.firstIndex(of: code) { return fn(NSF1FunctionKey + n) }
        switch code {
        case kVK_Space: return " "
        case kVK_Return: return "\r"
        case kVK_Tab: return "\t"
        case kVK_Delete: return "\u{8}"
        case kVK_ForwardDelete: return fn(NSDeleteFunctionKey)
        case kVK_LeftArrow: return fn(NSLeftArrowFunctionKey)
        case kVK_RightArrow: return fn(NSRightArrowFunctionKey)
        case kVK_UpArrow: return fn(NSUpArrowFunctionKey)
        case kVK_DownArrow: return fn(NSDownArrowFunctionKey)
        case kVK_Home: return fn(NSHomeFunctionKey)
        case kVK_End: return fn(NSEndFunctionKey)
        case kVK_PageUp: return fn(NSPageUpFunctionKey)
        case kVK_PageDown: return fn(NSPageDownFunctionKey)
        default: return keyName.lowercased()
        }
    }
}

/// Registers one global hotkey through Carbon. No Accessibility permission needed.
@MainActor
final class HotkeyManager {
    static let shared = HotkeyManager()
    private static let defaultsKey = "captureShortcut"

    var action: (() -> Void)?
    private var hotKeyRef: EventHotKeyRef?
    private var handlerInstalled = false

    /// The saved shortcut (nil = disabled).
    var shortcut: Shortcut? {
        get {
            let defaults = UserDefaults.standard
            guard let data = defaults.data(forKey: Self.defaultsKey) else {
                return defaults.bool(forKey: Self.defaultsKey + ".disabled") ? nil : .default
            }
            return try? JSONDecoder().decode(Shortcut.self, from: data)
        }
        set {
            let defaults = UserDefaults.standard
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Self.defaultsKey)
                defaults.set(false, forKey: Self.defaultsKey + ".disabled")
            } else {
                defaults.removeObject(forKey: Self.defaultsKey)
                defaults.set(true, forKey: Self.defaultsKey + ".disabled")
            }
        }
    }

    /// Registers the saved shortcut. Returns false if macOS refused it (already taken).
    @discardableResult
    func activate() -> Bool {
        installHandlerIfNeeded()
        suspend()
        guard let shortcut else { return true }
        let id = EventHotKeyID(signature: OSType(0x5253_6E70), id: 1) // 'RSnp'
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.carbonModifiers, id,
                                         GetApplicationEventTarget(), 0, &hotKeyRef)
        return status == noErr
    }

    /// Temporarily unregisters (e.g. while recording a new shortcut).
    func suspend() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
    }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            // Carbon delivers hotkey events on the main thread.
            MainActor.assumeIsolated { HotkeyManager.shared.action?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
