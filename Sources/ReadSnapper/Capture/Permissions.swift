import AppKit

enum Permissions {
    private static let askedKey = "didRequestScreenCapture"

    /// Returns true if we may capture. Otherwise triggers the system prompt
    /// (first time) or explains how to enable it (subsequent times).
    @MainActor
    static func ensureScreenCapture() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }

        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: askedKey) {
            defaults.set(true, forKey: askedKey)
            if CGRequestScreenCaptureAccess() { return true }
            return false
        }

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "ReadSnapper needs Screen Recording permission"
        alert.informativeText = """
        Turn on ReadSnapper in System Settings → Privacy & Security → \
        Screen & System Audio Recording, then quit and reopen ReadSnapper.
        """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        return false
    }
}
