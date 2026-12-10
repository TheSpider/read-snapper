import AppKit
import ScreenCaptureKit

/// Developer aid: `READSNAPPER_DEBUG_EDITOR=/path/out.png` opens an editor on a synthetic
/// capture, screenshots that window (using ReadSnapper's own permission), and quits.
enum DebugSnapshot {
    @MainActor
    static func runIfRequested(open: (CaptureResult, CGFloat) -> NSWindow?) -> Bool {
        guard let out = ProcessInfo.processInfo.environment["READSNAPPER_DEBUG_EDITOR"] else { return false }
        let adjust = ProcessInfo.processInfo.environment["READSNAPPER_DEBUG_ADJUST"] != nil
        let full = syntheticImage(width: 2400, height: 1600)
        let result = CaptureResult(fullImage: full, cropRect: CGRect(x: 400, y: 300, width: 1000, height: 600))
        guard let window = open(result, 2) else { exit(1) }
        if adjust, let canvas = window.firstResponder {
            canvas.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                  windowNumber: window.windowNumber, context: nil, characters: "c",
                                                  charactersIgnoringModifiers: "c", isARepeat: false, keyCode: 8)!)
        }
        if ProcessInfo.processInfo.environment["READSNAPPER_DEBUG_STROKE"] != nil,
           let canvas = window.firstResponder as? CanvasView {
            // Draw a rectangle, then a pencil stroke, then grab the stroke by its line and move it.
            canvas.debugDrag(from: CGPoint(x: 500, y: 350), to: CGPoint(x: 900, y: 600))
            canvas.tool = .pencil
            canvas.debugDrag(from: CGPoint(x: 600, y: 750), to: CGPoint(x: 1200, y: 800))
            canvas.debugDrag(from: CGPoint(x: 900, y: 775), to: CGPoint(x: 950, y: 600))
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let scWindow = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) })
                else { print("window not found"); exit(1) }
                let filter = SCContentFilter(desktopIndependentWindow: scWindow)
                let config = SCStreamConfiguration()
                config.width = Int(scWindow.frame.width * 2)
                config.height = Int(scWindow.frame.height * 2)
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
                try data.write(to: URL(fileURLWithPath: out))
                print("wrote \(out)")
            } catch {
                print("snapshot failed: \(error)")
            }
            exit(0)
        }
        return true
    }

    private static func syntheticImage(width: Int, height: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
        for x in stride(from: 0, to: width, by: 100) {
            for y in stride(from: 0, to: height, by: 100) {
                let on = ((x + y) / 100) % 2 == 0
                ctx.setFillColor(on ? CGColor(red: 0.85, green: 0.9, blue: 1, alpha: 1)
                                    : CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                ctx.fill(CGRect(x: x, y: y, width: 100, height: 100))
            }
        }
        return ctx.makeImage()!
    }
}
