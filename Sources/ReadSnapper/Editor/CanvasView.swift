import AppKit

enum Tool: Int {
    case rectangle = 0, pencil = 1
}

@MainActor
protocol CanvasViewDelegate: AnyObject {
    func canvasDidChangeTool(_ canvas: CanvasView)
    func canvasDidChangeStyle(_ canvas: CanvasView)
    func canvasDidChangeMode(_ canvas: CanvasView)
    func canvasDidChangeCrop(_ canvas: CanvasView)
    func canvasRequestsClose(_ canvas: CanvasView)
}

/// Shows the captured region (a window onto the full frozen display image) and lets the
/// user draw on it, edit rectangles, and adjust the region itself.
///
/// All annotation geometry is in *full-image* pixel coordinates (top-left origin), so
/// changing the region never moves the annotations.
final class CanvasView: NSView {
    let fullImage: CGImage
    let scale: CGFloat
    weak var delegate: CanvasViewDelegate?

    /// The captured region, in full-image pixels.
    private(set) var cropRect: CGRect
    private(set) var annotations: [Annotation] = [] { didSet { needsDisplay = true } }
    private var current: Annotation? { didSet { needsDisplay = true } }

    // Rectangle editing
    private var selectedIndex: Int? { didSet { if oldValue != selectedIndex { needsDisplay = true } } }
    private struct EditDrag {
        let index: Int
        let original: Annotation
        let handle: Handle?     // nil = move
        let startPoint: CGPoint // image pixels
    }
    private var editDrag: EditDrag?

    // Region adjusting
    private(set) var isAdjustingRegion = false
    private var pendingCrop: CGRect = .zero { didSet { needsDisplay = true } }
    private enum RegionDragKind { case move, resize(Handle), new(anchor: CGPoint) }
    private struct RegionDrag {
        let kind: RegionDragKind
        let original: CGRect
        let startPoint: CGPoint
    }
    private var regionDrag: RegionDrag?

    private var displayCache: (region: CGRect, image: NSImage)?

    var tool: Tool = .rectangle
    private(set) var colorIndex = Prefs.colorIndex
    private(set) var widthIndex = Prefs.widthIndex

    static let padding: CGFloat = 16
    private static let handleSize: CGFloat = 8
    private static let hitSlop: CGFloat = 5
    private static let minRegion: CGFloat = 4

    init(fullImage: CGImage, cropRect: CGRect, scale: CGFloat) {
        self.fullImage = fullImage
        self.cropRect = cropRect
        self.scale = scale
        super.init(frame: .zero)
        // macOS 14+ lets views draw outside their bounds by default; keep the canvas
        // from painting over the toolbar.
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Geometry

    var fullBounds: CGRect { CGRect(x: 0, y: 0, width: fullImage.width, height: fullImage.height) }

    /// The part of the full image currently shown: the crop, or everything while adjusting.
    var visibleRegion: CGRect { isAdjustingRegion ? fullBounds : cropRect }

    func pointSize(of r: CGRect) -> NSSize {
        NSSize(width: r.width / scale, height: r.height / scale)
    }

    /// Aspect-fit rect for the visible region, never enlarged beyond 1:1.
    var imageRect: NSRect {
        let avail = bounds.insetBy(dx: Self.padding, dy: Self.padding)
        let size = pointSize(of: visibleRegion)
        let s = max(min(avail.width / size.width, avail.height / size.height, 1), 0.01)
        let w = (size.width * s).rounded(), h = (size.height * s).rounded()
        return NSRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h).integral
    }

    private var pixelsPerViewPoint: CGFloat { visibleRegion.width / imageRect.width }

    private func toImage(_ v: NSPoint, clamped: Bool = true) -> CGPoint {
        let r = imageRect
        let x = clamped ? min(max(v.x, r.minX), r.maxX) : v.x
        let y = clamped ? min(max(v.y, r.minY), r.maxY) : v.y
        let k = pixelsPerViewPoint, o = visibleRegion.origin
        return CGPoint(x: (x - r.minX) * k + o.x, y: (y - r.minY) * k + o.y)
    }

    private func toView(_ r: CGRect) -> NSRect {
        let o = imageRect.origin, k = 1 / pixelsPerViewPoint, vo = visibleRegion.origin
        return NSRect(x: o.x + (r.minX - vo.x) * k, y: o.y + (r.minY - vo.y) * k,
                      width: r.width * k, height: r.height * k)
    }

    private var displayedImage: NSImage {
        let region = visibleRegion
        if let cache = displayCache, cache.region == region { return cache.image }
        let cg = fullImage.cropping(to: region) ?? fullImage
        let image = NSImage(cgImage: cg, size: pointSize(of: region))
        displayCache = (region, image)
        return image
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.16, alpha: 1).setFill()
        bounds.intersection(dirtyRect).fill()

        let r = imageRect
        NSGraphicsContext.current?.imageInterpolation = r.width * scale >= visibleRegion.width ? .none : .high
        displayedImage.draw(in: r, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)

        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.clip(to: r)
        ctx.translateBy(x: r.minX, y: r.minY)
        let k = 1 / pixelsPerViewPoint
        ctx.scaleBy(x: k, y: k)
        ctx.translateBy(x: -visibleRegion.minX, y: -visibleRegion.minY)
        for a in annotations { a.draw(in: ctx) }
        current?.draw(in: ctx)
        ctx.restoreGState()

        if isAdjustingRegion { drawRegionOverlay() } else { drawSelection() }
    }

    /// Handles are drawn in view space so they stay the same size at any zoom.
    private func drawHandles(around v: NSRect) {
        for handle in Handle.allCases {
            let box = handleRect(handle, in: v)
            NSColor.white.setFill()
            NSBezierPath(rect: box).fill()
            NSColor.controlAccentColor.setStroke()
            let border = NSBezierPath(rect: box.insetBy(dx: 0.5, dy: 0.5))
            border.lineWidth = 1
            border.stroke()
        }
    }

    private func drawSelection() {
        guard let i = selectedIndex else { return }
        let a = annotations[i]
        let box: NSRect
        if let rect = a.rect {
            box = toView(rect).insetBy(dx: -0.5, dy: -0.5)
        } else {
            // Strokes: dashed box around the drawn line, a little padded.
            box = toView(a.pathBounds.insetBy(dx: -a.width / 2, dy: -a.width / 2)).insetBy(dx: -4, dy: -4)
        }
        let outline = NSBezierPath(rect: box)
        outline.lineWidth = 1
        outline.setLineDash([4, 3], count: 2, phase: 0)
        NSColor.controlAccentColor.withAlphaComponent(0.8).setStroke()
        outline.stroke()
        if let rect = a.rect { drawHandles(around: toView(rect)) }
    }

    private func drawRegionOverlay() {
        let v = toView(pendingCrop)
        let dim = NSBezierPath(rect: imageRect)
        dim.append(NSBezierPath(rect: v))
        dim.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.5).setFill()
        dim.fill()

        NSColor.white.setStroke()
        let border = NSBezierPath(rect: v.insetBy(dx: -0.5, dy: -0.5))
        border.lineWidth = 1
        border.stroke()
        drawHandles(around: v)

        let text = " \(Int(pendingCrop.width)) × \(Int(pendingCrop.height)) " as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white,
            .backgroundColor: NSColor.black.withAlphaComponent(0.75),
        ]
        let size = text.size(withAttributes: attrs)
        var origin = NSPoint(x: v.minX, y: v.minY - size.height - 6)
        if origin.y < imageRect.minY { origin.y = v.minY + 6 }
        origin.x = min(max(origin.x, imageRect.minX), imageRect.maxX - size.width)
        text.draw(at: origin, withAttributes: attrs)
    }

    // MARK: Handles & hit testing

    enum Handle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

        var movesLeft: Bool { [.topLeft, .left, .bottomLeft].contains(self) }
        var movesRight: Bool { [.topRight, .right, .bottomRight].contains(self) }
        var movesTop: Bool { [.topLeft, .top, .topRight].contains(self) }
        var movesBottom: Bool { [.bottomLeft, .bottom, .bottomRight].contains(self) }
        var isCorner: Bool { [.topLeft, .topRight, .bottomLeft, .bottomRight].contains(self) }
    }

    private func handleRect(_ h: Handle, in v: NSRect) -> NSRect {
        let x: CGFloat = h.movesLeft ? v.minX : (h.movesRight ? v.maxX : v.midX)
        let y: CGFloat = h.movesTop ? v.minY : (h.movesBottom ? v.maxY : v.midY)
        let s = Self.handleSize
        return NSRect(x: (x - s / 2).rounded(), y: (y - s / 2).rounded(), width: s, height: s)
    }

    private func handle(at p: NSPoint, around v: NSRect) -> Handle? {
        Handle.allCases.first { handleRect($0, in: v).insetBy(dx: -3, dy: -3).contains(p) }
    }

    private func selectedHandle(at p: NSPoint) -> Handle? {
        guard let i = selectedIndex, let rect = annotations[i].rect else { return nil }
        return handle(at: p, around: toView(rect))
    }

    /// Topmost annotation whose line (rectangle border or pencil stroke) is under the point (view coords).
    private func annotationIndex(at p: NSPoint) -> Int? {
        guard imageRect.contains(p) else { return nil }
        let ip = toImage(p)
        let tolerance = Self.hitSlop * pixelsPerViewPoint
        return annotations.indices.reversed().first { annotations[$0].hitTest(ip, tolerance: tolerance) }
    }

    /// Delta clamped so the annotation's geometry stays inside the full image.
    private func clampedDelta(for a: Annotation, dx: CGFloat, dy: CGFloat) -> CGPoint {
        let b = a.pathBounds, limit = fullBounds
        return CGPoint(x: min(max(dx, limit.minX - b.minX), limit.maxX - b.maxX),
                       y: min(max(dy, limit.minY - b.minY), limit.maxY - b.maxY))
    }

    /// Applies a handle drag of (dx, dy) image pixels to `r`, clamped to `limit`.
    private func resized(_ r: CGRect, handle h: Handle, dx: CGFloat, dy: CGFloat,
                         within limit: CGRect, square: Bool, minSize: CGFloat) -> CGRect {
        var minX = r.minX, maxX = r.maxX, minY = r.minY, maxY = r.maxY
        if h.movesLeft { minX += dx }
        if h.movesRight { maxX += dx }
        if h.movesTop { minY += dy }
        if h.movesBottom { maxY += dy }
        minX = min(max(minX, limit.minX), limit.maxX); maxX = min(max(maxX, limit.minX), limit.maxX)
        minY = min(max(minY, limit.minY), limit.maxY); maxY = min(max(maxY, limit.minY), limit.maxY)
        // Normalize: dragging past the opposite edge flips.
        var out = CGRect(x: min(minX, maxX), y: min(minY, maxY), width: abs(maxX - minX), height: abs(maxY - minY))
        if square, h.isCorner {
            let side = max(out.width, out.height)
            out.size = CGSize(width: side, height: side)
        }
        out.size.width = max(out.width, minSize)
        out.size.height = max(out.height, minSize)
        return out
    }

    private func clampedOrigin(_ r: CGRect, within limit: CGRect) -> CGRect {
        var r = r
        r.origin.x = min(max(r.minX, limit.minX), limit.maxX - r.width)
        r.origin.y = min(max(r.minY, limit.minY), limit.maxY - r.height)
        return r
    }

    // MARK: Cursor

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseMoved, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }

    override func cursorUpdate(with event: NSEvent) { updateCursor(event) }
    override func mouseMoved(with event: NSEvent) { updateCursor(event) }

    private func updateCursor(_ event: NSEvent) {
        cursor(at: convert(event.locationInWindow, from: nil)).set()
    }

    private func cursor(at p: NSPoint) -> NSCursor {
        guard imageRect.insetBy(dx: -Self.padding, dy: -Self.padding).contains(p) else { return .arrow }
        if isAdjustingRegion {
            let v = toView(pendingCrop)
            if let h = handle(at: p, around: v) { return resizeCursor(h) }
            if v.contains(p) { return .openHand }
        } else {
            if let h = selectedHandle(at: p) { return resizeCursor(h) }
            if annotationIndex(at: p) != nil { return .openHand }
        }
        return imageRect.contains(p) ? .crosshair : .arrow
    }

    private func resizeCursor(_ h: Handle) -> NSCursor {
        if #available(macOS 15.0, *) {
            let pos: NSCursor.FrameResizePosition = switch h {
            case .topLeft: .topLeft
            case .top: .top
            case .topRight: .topRight
            case .right: .right
            case .bottomRight: .bottomRight
            case .bottom: .bottom
            case .bottomLeft: .bottomLeft
            case .left: .left
            }
            return .frameResize(position: pos, directions: .all)
        }
        switch h {
        case .left, .right: return .resizeLeftRight
        case .top, .bottom: return .resizeUpDown
        default: return .crosshair
        }
    }

    // MARK: Mouse

    private var currentColor: CGColor { Palette.colors[colorIndex].color.cgColor }
    private var currentWidthPixels: CGFloat { Palette.widths[widthIndex].points * scale }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let viewPoint = convert(event.locationInWindow, from: nil)
        let p = toImage(viewPoint)

        if isAdjustingRegion {
            let v = toView(pendingCrop)
            if event.clickCount == 2, v.contains(viewPoint) {
                endRegionAdjust(apply: true)
            } else if let h = handle(at: viewPoint, around: v) {
                regionDrag = RegionDrag(kind: .resize(h), original: pendingCrop, startPoint: p)
            } else if v.contains(viewPoint) {
                regionDrag = RegionDrag(kind: .move, original: pendingCrop, startPoint: p)
                NSCursor.closedHand.set()
            } else {
                regionDrag = RegionDrag(kind: .new(anchor: p), original: pendingCrop, startPoint: p)
                pendingCrop = CGRect(origin: p, size: .zero)
            }
            return
        }

        if let i = selectedIndex, let h = selectedHandle(at: viewPoint) {
            editDrag = EditDrag(index: i, original: annotations[i], handle: h, startPoint: p)
            return
        }
        if let i = annotationIndex(at: viewPoint) {
            selectedIndex = i
            editDrag = EditDrag(index: i, original: annotations[i], handle: nil, startPoint: p)
            NSCursor.closedHand.set()
            return
        }

        selectedIndex = nil
        switch tool {
        case .rectangle:
            current = Annotation(kind: .rect(from: p, to: p), color: currentColor, width: currentWidthPixels)
        case .pencil:
            current = Annotation(kind: .stroke([p]), color: currentColor, width: currentWidthPixels)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let viewPoint = convert(event.locationInWindow, from: nil)
        let shift = event.modifierFlags.contains(.shift)

        if let drag = regionDrag {
            continueRegionDrag(drag, viewPoint: viewPoint, shift: shift)
            return
        }
        if let drag = editDrag {
            continueEdit(drag, to: toImage(viewPoint, clamped: false), shift: shift)
            return
        }

        guard var a = current else { return }
        var p = toImage(viewPoint)
        switch a.kind {
        case let .rect(from, _):
            if shift { p = squared(from: from, to: p) }
            a.kind = .rect(from: from, to: p)
        case var .stroke(points):
            if let last = points.last, hypot(p.x - last.x, p.y - last.y) < 1.5 { return }
            points.append(p)
            a.kind = .stroke(points)
        }
        current = a
    }

    override func mouseUp(with event: NSEvent) {
        if let drag = regionDrag {
            regionDrag = nil
            if pendingCrop.width < Self.minRegion || pendingCrop.height < Self.minRegion {
                pendingCrop = drag.original
            }
            pendingCrop = pendingCrop.integral.intersection(fullBounds)
            updateCursor(event)
            return
        }

        if let drag = editDrag {
            editDrag = nil
            let edited = annotations[drag.index]
            if edited.pathBounds != drag.original.pathBounds {
                // Restore, then apply through the undo-registering path.
                annotations[drag.index] = drag.original
                replace(at: drag.index, with: edited, actionName: drag.handle == nil ? "Move" : "Resize")
            }
            updateCursor(event)
            return
        }

        guard let a = current else { return }
        current = nil
        if a.isMeaningful {
            add(a)
            if a.rect != nil { selectedIndex = annotations.count - 1 }
        }
    }

    private func squared(from a: CGPoint, to p: CGPoint) -> CGPoint {
        let side = max(abs(p.x - a.x), abs(p.y - a.y))
        return CGPoint(x: a.x + (p.x >= a.x ? side : -side), y: a.y + (p.y >= a.y ? side : -side))
    }

    private func continueEdit(_ drag: EditDrag, to p: CGPoint, shift: Bool) {
        let dx = p.x - drag.startPoint.x, dy = p.y - drag.startPoint.y
        if let h = drag.handle, let r = drag.original.rect {
            var a = drag.original
            a.rect = resized(r, handle: h, dx: dx, dy: dy, within: fullBounds, square: shift, minSize: 2)
            annotations[drag.index] = a
        } else {
            let d = clampedDelta(for: drag.original, dx: dx, dy: dy)
            annotations[drag.index] = drag.original.offsetBy(dx: d.x, dy: d.y)
            NSCursor.closedHand.set()
        }
    }

    private func continueRegionDrag(_ drag: RegionDrag, viewPoint: NSPoint, shift: Bool) {
        switch drag.kind {
        case .move:
            let p = toImage(viewPoint, clamped: false)
            pendingCrop = clampedOrigin(drag.original.offsetBy(dx: p.x - drag.startPoint.x,
                                                               dy: p.y - drag.startPoint.y), within: fullBounds)
            NSCursor.closedHand.set()
        case let .resize(h):
            let p = toImage(viewPoint, clamped: false)
            pendingCrop = resized(drag.original, handle: h, dx: p.x - drag.startPoint.x, dy: p.y - drag.startPoint.y,
                                  within: fullBounds, square: shift, minSize: Self.minRegion)
        case let .new(anchor):
            var p = toImage(viewPoint)
            if shift { p = squared(from: anchor, to: p) }
            pendingCrop = CGRect(x: min(anchor.x, p.x), y: min(anchor.y, p.y),
                                 width: abs(p.x - anchor.x), height: abs(p.y - anchor.y)).intersection(fullBounds)
        }
    }

    // MARK: Region adjusting

    func beginRegionAdjust() {
        guard !isAdjustingRegion else { return }
        current = nil
        editDrag = nil
        selectedIndex = nil
        pendingCrop = cropRect
        isAdjustingRegion = true
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
        delegate?.canvasDidChangeMode(self)
    }

    func endRegionAdjust(apply: Bool) {
        guard isAdjustingRegion else { return }
        isAdjustingRegion = false
        regionDrag = nil
        let newCrop = pendingCrop.integral.intersection(fullBounds)
        if apply, !newCrop.isEmpty, newCrop != cropRect {
            setCrop(newCrop)
        }
        needsDisplay = true
        delegate?.canvasDidChangeMode(self)
    }

    private func setCrop(_ r: CGRect) {
        let old = cropRect
        cropRect = r
        undoManager?.registerUndo(withTarget: self) { $0.setCrop(old) }
        undoManager?.setActionName("Adjust Region")
        needsDisplay = true
        delegate?.canvasDidChangeCrop(self)
    }

    // MARK: Undo-able edits

    func add(_ a: Annotation) {
        insert(a, at: annotations.count, actionName: "Draw")
    }

    private func insert(_ a: Annotation, at i: Int, actionName: String) {
        annotations.insert(a, at: i)
        undoManager?.registerUndo(withTarget: self) { $0.remove(at: i, actionName: actionName) }
        undoManager?.setActionName(actionName)
    }

    private func remove(at i: Int, actionName: String) {
        guard annotations.indices.contains(i) else { return }
        let a = annotations.remove(at: i)
        if let s = selectedIndex {
            selectedIndex = s == i ? nil : (s > i ? s - 1 : s)
        }
        undoManager?.registerUndo(withTarget: self) { $0.insert(a, at: i, actionName: actionName) }
        undoManager?.setActionName(actionName)
    }

    private func replace(at i: Int, with a: Annotation, actionName: String) {
        guard annotations.indices.contains(i) else { return }
        let old = annotations[i]
        annotations[i] = a
        undoManager?.registerUndo(withTarget: self) { $0.replace(at: i, with: old, actionName: actionName) }
        undoManager?.setActionName(actionName)
    }

    // MARK: Style

    /// Sets the drawing color; also recolors the selected mark.
    func setColorIndex(_ i: Int) {
        colorIndex = i
        if let s = selectedIndex, annotations[s].color != currentColor {
            var a = annotations[s]
            a.color = currentColor
            replace(at: s, with: a, actionName: "Change Color")
        }
        delegate?.canvasDidChangeStyle(self)
    }

    /// Sets the line width; also applies it to the selected mark.
    func setWidthIndex(_ i: Int) {
        widthIndex = min(max(i, 0), Palette.widths.count - 1)
        if let s = selectedIndex, annotations[s].width != currentWidthPixels {
            var a = annotations[s]
            a.width = currentWidthPixels
            replace(at: s, with: a, actionName: "Change Width")
        }
        delegate?.canvasDidChangeStyle(self)
    }

    @objc func delete(_ sender: Any?) {
        guard let s = selectedIndex else { NSSound.beep(); return }
        remove(at: s, actionName: "Delete")
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard mods.subtracting([.shift, .capsLock, .numericPad, .function]).isEmpty else {
            return super.keyDown(with: event)
        }
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if isAdjustingRegion {
            switch Int(event.keyCode) {
            case 36, 76: endRegionAdjust(apply: true) // Return / Enter
            default:
                if chars == "c" { endRegionAdjust(apply: true) } else { super.keyDown(with: event) }
            }
            return
        }

        if event.keyCode == 51 || event.keyCode == 117 { // Delete / Forward Delete
            delete(nil)
            return
        }
        if let s = selectedIndex, let arrow = arrowDelta(event) {
            // Nudge selection: 1pt, or 10pt with Shift.
            let step = (mods.contains(.shift) ? 10 : 1) * scale
            let a = annotations[s]
            let d = clampedDelta(for: a, dx: arrow.x * step, dy: arrow.y * step)
            if d != .zero { replace(at: s, with: a.offsetBy(dx: d.x, dy: d.y), actionName: "Move") }
            return
        }

        switch chars {
        case "r": tool = .rectangle; delegate?.canvasDidChangeTool(self)
        case "p": tool = .pencil; delegate?.canvasDidChangeTool(self)
        case "c": beginRegionAdjust()
        case "1", "2", "3", "4", "5", "6": setColorIndex(Int(chars)! - 1)
        case "[": setWidthIndex(widthIndex - 1)
        case "]": setWidthIndex(widthIndex + 1)
        default: super.keyDown(with: event)
        }
    }

    private func arrowDelta(_ event: NSEvent) -> CGPoint? {
        switch Int(event.keyCode) {
        case 123: return CGPoint(x: -1, y: 0)
        case 124: return CGPoint(x: 1, y: 0)
        case 125: return CGPoint(x: 0, y: 1)
        case 126: return CGPoint(x: 0, y: -1)
        default: return nil
        }
    }

    override func cancelOperation(_ sender: Any?) {
        if isAdjustingRegion {
            endRegionAdjust(apply: false)
        } else if current != nil || editDrag != nil {
            if let drag = editDrag { annotations[drag.index] = drag.original; editDrag = nil }
            current = nil
        } else if selectedIndex != nil {
            selectedIndex = nil
        } else {
            delegate?.canvasRequestsClose(self)
        }
    }
}

// MARK: - Debug support (used only by DebugSnapshot)

extension CanvasView {
    /// Sends a synthetic mouse down/drag/up from one image-pixel point to another.
    func debugDrag(from a: CGPoint, to b: CGPoint) {
        guard let window else { return }
        func event(_ type: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
            let r = imageRect, k = visibleRegion.width / r.width
            let v = NSPoint(x: r.minX + (p.x - visibleRegion.minX) / k, y: r.minY + (p.y - visibleRegion.minY) / k)
            return NSEvent.mouseEvent(with: type, location: convert(v, to: nil), modifierFlags: [], timestamp: 0,
                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                      clickCount: 1, pressure: 1)!
        }
        mouseDown(with: event(.leftMouseDown, a))
        mouseDragged(with: event(.leftMouseDragged, CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)))
        mouseDragged(with: event(.leftMouseDragged, b))
        mouseUp(with: event(.leftMouseUp, b))
    }
}
