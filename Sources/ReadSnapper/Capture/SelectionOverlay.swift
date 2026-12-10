import AppKit
import QuartzCore

/// Borderless full-screen window showing a frozen, dimmed screenshot of one display.
final class SelectionOverlayWindow: NSWindow {
    init(screen: NSScreen, image: CGImage, completion: @escaping (CaptureResult?) -> Void) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        level = .screenSaver
        isOpaque = true
        hasShadow = false
        backgroundColor = .black
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        acceptsMouseMovedEvents = true
        let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size),
                                 image: image, scale: screen.backingScaleFactor, completion: completion)
        contentView = view
        initialFirstResponder = view
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// The full frozen display image plus the selected region in its pixel space.
struct CaptureResult {
    let fullImage: CGImage
    let cropRect: CGRect
}

/// Layer-hosting view: the frozen image is the root layer's contents (GPU-composited),
/// and only the dim mask / border / size label update while dragging.
final class SelectionView: NSView {
    private let image: CGImage
    private let scale: CGFloat
    private let completion: (CaptureResult?) -> Void

    private let dimLayer = CAShapeLayer()
    private let borderLayer = CAShapeLayer()
    private let labelLayer = CATextLayer()

    private var anchor: NSPoint?
    private var selection: NSRect = .zero
    private var done = false

    init(frame: NSRect, image: CGImage, scale: CGFloat, completion: @escaping (CaptureResult?) -> Void) {
        self.image = image
        self.scale = scale
        self.completion = completion
        super.init(frame: frame)

        let root = CALayer()
        root.contents = image
        root.contentsGravity = .resize
        layer = root
        wantsLayer = true

        dimLayer.fillRule = .evenOdd
        dimLayer.fillColor = NSColor.black.withAlphaComponent(0.35).cgColor
        root.addSublayer(dimLayer)

        borderLayer.fillColor = nil
        borderLayer.strokeColor = NSColor.white.cgColor
        borderLayer.lineWidth = 1
        root.addSublayer(borderLayer)

        labelLayer.fontSize = 12
        labelLayer.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        labelLayer.foregroundColor = NSColor.white.cgColor
        labelLayer.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor
        labelLayer.cornerRadius = 4
        labelLayer.alignmentMode = .center
        labelLayer.contentsScale = scale
        labelLayer.isHidden = true
        root.addSublayer(labelLayer)

        updateLayers()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func mouseMoved(with event: NSEvent) { NSCursor.crosshair.set() }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        anchor = clamp(convert(event.locationInWindow, from: nil))
        selection = .zero
        updateLayers()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let anchor else { return }
        var p = clamp(convert(event.locationInWindow, from: nil))
        if event.modifierFlags.contains(.shift) {
            let side = max(abs(p.x - anchor.x), abs(p.y - anchor.y))
            p = clamp(NSPoint(x: anchor.x + (p.x >= anchor.x ? side : -side),
                              y: anchor.y + (p.y >= anchor.y ? side : -side)))
        }
        selection = NSRect(x: min(anchor.x, p.x), y: min(anchor.y, p.y),
                           width: abs(p.x - anchor.x), height: abs(p.y - anchor.y))
        updateLayers()
    }

    override func mouseUp(with event: NSEvent) {
        defer { anchor = nil }
        guard selection.width >= 3, selection.height >= 3 else {
            selection = .zero
            updateLayers()
            return
        }
        finish(crop())
    }

    override func rightMouseDown(with event: NSEvent) { finish(nil) }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { finish(nil) } // Esc
        else { super.keyDown(with: event) }
    }

    override func cancelOperation(_ sender: Any?) { finish(nil) }

    // MARK: Helpers

    private func finish(_ result: CaptureResult?) {
        guard !done else { return }
        done = true
        completion(result)
    }

    private func clamp(_ p: NSPoint) -> NSPoint {
        NSPoint(x: min(max(p.x, 0), bounds.width), y: min(max(p.y, 0), bounds.height))
    }

    /// View coords are bottom-left origin in points; CGImage is top-left in pixels.
    private func crop() -> CaptureResult? {
        let sx = CGFloat(image.width) / bounds.width
        let sy = CGFloat(image.height) / bounds.height
        let rect = CGRect(x: selection.minX * sx,
                          y: (bounds.height - selection.maxY) * sy,
                          width: selection.width * sx,
                          height: selection.height * sy).integral
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !rect.isEmpty else { return nil }
        return CaptureResult(fullImage: image, cropRect: rect)
    }

    private func updateLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let path = CGMutablePath()
        path.addRect(bounds)
        if !selection.isEmpty { path.addRect(selection) }
        dimLayer.frame = bounds
        dimLayer.path = path

        borderLayer.frame = bounds
        borderLayer.path = selection.isEmpty ? nil : CGPath(rect: selection.insetBy(dx: -0.5, dy: -0.5), transform: nil)

        if selection.isEmpty {
            labelLayer.isHidden = true
        } else {
            let pw = Int((selection.width * scale).rounded())
            let ph = Int((selection.height * scale).rounded())
            let text = " \(pw) × \(ph) "
            labelLayer.string = text
            let width = CGFloat(text.count) * 7.5 + 8
            let height: CGFloat = 18
            var origin = NSPoint(x: selection.minX, y: selection.maxY + 6)
            if origin.y + height > bounds.height { origin.y = selection.maxY - height - 6 }
            origin.x = min(origin.x, bounds.width - width)
            labelLayer.frame = NSRect(origin: origin, size: NSSize(width: width, height: height))
            labelLayer.isHidden = false
        }

        CATransaction.commit()
    }
}
