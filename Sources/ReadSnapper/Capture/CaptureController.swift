import AppKit

/// Orchestrates: permission → freeze all screens → selection overlays → cropped image.
@MainActor
final class CaptureController {
    /// (full display image + selected region, backing scale of the source screen, source screen)
    var onCapture: ((CaptureResult, CGFloat, NSScreen?) -> Void)?

    private var overlays: [SelectionOverlayWindow] = []
    private var busy = false

    func start() {
        guard !busy else { return }
        guard Permissions.ensureScreenCapture() else { return }
        busy = true

        Task { @MainActor in
            do {
                let shots = try await ScreenGrabber.grabAll()
                guard !shots.isEmpty else { throw CaptureError.noDisplays }
                self.showOverlays(shots)
            } catch {
                self.busy = false
                self.report(error)
            }
        }
    }

    private func showOverlays(_ shots: [FrozenScreen]) {
        let mouse = NSEvent.mouseLocation
        var keyWindow: SelectionOverlayWindow?

        for shot in shots {
            let window = SelectionOverlayWindow(screen: shot.screen, image: shot.image) { [weak self] result in
                self?.finish(result, screen: shot.screen)
            }
            overlays.append(window)
            window.orderFrontRegardless()
            if shot.screen.frame.contains(mouse) { keyWindow = window }
        }

        NSApp.activate(ignoringOtherApps: true)
        (keyWindow ?? overlays.first)?.makeKey()
        NSCursor.crosshair.set()
    }

    private func finish(_ result: CaptureResult?, screen: NSScreen) {
        for window in overlays { window.orderOut(nil) }
        overlays.removeAll()
        busy = false
        NSCursor.arrow.set()

        if let result {
            onCapture?(result, screen.backingScaleFactor, screen)
        } else {
            (NSApp.delegate as? AppDelegate)?.returnFocusIfIdle()
        }
    }

    private func report(_ error: Error) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Screen capture failed"
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }

    enum CaptureError: LocalizedError {
        case noDisplays
        var errorDescription: String? { "No displays could be captured." }
    }
}
