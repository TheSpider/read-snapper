import AppKit

import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var captureItem: NSMenuItem?
    private let capture = CaptureController()
    private var editors: [EditorWindowController] = []
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.registerDefaults()
        NSApp.mainMenu = makeMainMenu()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "camera.viewfinder",
                                           accessibilityDescription: "ReadSnapper")
        let menu = NSMenu()
        captureItem = menu.addItem(withTitle: "Capture Region", action: #selector(captureFromMenu), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        menu.addItem(withTitle: "About ReadSnapper", action: #selector(showAbout), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit ReadSnapper", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) {
            item.target = self
        }
        menu.delegate = self
        statusItem.menu = menu

        capture.onCapture = { [weak self] result, scale, screen in
            self?.openEditor(result, scale: scale, screen: screen)
        }
        if DebugSnapshot.runIfRequested(open: { [weak self] result, scale in
            self?.openEditor(result, scale: scale, screen: NSScreen.main)
            return self?.editors.last?.window
        }) { return }

        HotkeyManager.shared.action = { [weak self] in self?.capture.start() }
        if !HotkeyManager.shared.activate() {
            NSLog("ReadSnapper: capture shortcut is already in use by another app")
        }
    }

    /// Opening the app again (Spotlight, Finder, Launchpad) shows Settings. This is the
    /// fallback when the menu-bar icon is hidden, e.g. behind the notch on MacBooks.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    /// Show the current capture shortcut next to "Capture Region" each time the menu opens.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let item = captureItem else { return }
        if let shortcut = HotkeyManager.shared.shortcut {
            item.keyEquivalent = shortcut.menuKeyEquivalent
            item.keyEquivalentModifierMask = shortcut.modifierFlags
        } else {
            item.keyEquivalent = ""
            item.keyEquivalentModifierMask = []
        }
    }

    @objc private func captureFromMenu() {
        // Let the status menu finish closing so it isn't in the screenshot.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.capture.start()
        }
    }

    private func openEditor(_ capture: CaptureResult, scale: CGFloat, screen: NSScreen?) {
        let editor = EditorWindowController(capture: capture, scale: scale, screen: screen)
        editor.onClose = { [weak self] closed in
            guard let self else { return }
            self.editors.removeAll { $0 === closed }
            self.returnFocusIfIdle()
        }
        editors.append(editor)
        NSApp.activate(ignoringOtherApps: true)
        editor.showWindow(nil)
        editor.window?.makeKeyAndOrderFront(nil)
    }

    /// Hand focus back to the previous app once we have no visible windows,
    /// so ⌘V works immediately after copying.
    func returnFocusIfIdle() {
        DispatchQueue.main.async {
            let visible = NSApp.windows.contains { $0.isVisible && !($0 is SelectionOverlayWindow) && $0.level == .normal }
            if !visible { NSApp.hide(nil) }
        }
    }

    @objc func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            window.title = "ReadSnapper Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    /// Accessory apps never show a menu bar, but the main menu still routes
    /// key equivalents (⌘C, ⌘S, ⌘Z…) through the responder chain.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: "Quit ReadSnapper", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "Save", action: #selector(EditorWindowController.save(_:)), keyEquivalent: "s")
        fileMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu
        main.addItem(fileItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Copy", action: #selector(EditorWindowController.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        main.addItem(editItem)

        return main
    }
}
