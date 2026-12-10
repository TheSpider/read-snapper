import AppKit

/// SnagIt-style editor: toolbar on top, canvas below.
@MainActor
final class EditorWindowController: NSWindowController, NSWindowDelegate, CanvasViewDelegate {
    var onClose: ((EditorWindowController) -> Void)?

    private let canvas: CanvasView
    private let undo = UndoManager()
    private let toolControl = NSSegmentedControl()
    private let widthControl = NSSegmentedControl()
    private var swatches: [NSButton] = []
    private let statusLabel = NSTextField(labelWithString: "")
    private let regionButton = NSButton()
    private let copyButton = NSButton()
    private let screen: NSScreen?
    private static let toolbarHeight: CGFloat = 48
    private static let minContent = NSSize(width: 720, height: 240)

    init(capture: CaptureResult, scale: CGFloat, screen: NSScreen?) {
        canvas = CanvasView(fullImage: capture.fullImage, cropRect: capture.cropRect, scale: scale)
        self.screen = screen

        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.minContent),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentMinSize = Self.minContent
        super.init(window: window)

        window.delegate = self
        canvas.delegate = self
        buildUI(in: window, toolbarHeight: Self.toolbarHeight)
        syncControls()
        updateTitle()
        let visible = visibleFrame
        window.setContentSize(fittingContentSize(in: visible))
        window.setFrameOrigin(NSPoint(x: visible.midX - window.frame.width / 2,
                                      y: visible.midY - window.frame.height / 2))
        window.initialFirstResponder = canvas
        window.makeFirstResponder(canvas)
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: UI

    private func buildUI(in window: NSWindow, toolbarHeight: CGFloat) {
        let root = NSView()
        window.contentView = root

        toolControl.segmentCount = 2
        toolControl.trackingMode = .selectOne
        toolControl.setImage(symbol("rectangle", "Rectangle"), forSegment: 0)
        toolControl.setImage(symbol("pencil.tip", "Pencil"), forSegment: 1)
        toolControl.setToolTip("Rectangle (R)", forSegment: 0)
        toolControl.setToolTip("Pencil (P)", forSegment: 1)
        toolControl.setWidth(36, forSegment: 0)
        toolControl.setWidth(36, forSegment: 1)
        toolControl.target = self
        toolControl.action = #selector(toolChanged)

        for (i, entry) in Palette.colors.enumerated() {
            let b = NSButton(image: NSImage(), target: self, action: #selector(colorChanged(_:)))
            b.isBordered = false
            b.tag = i
            b.toolTip = "\(entry.name) (\(i + 1))"
            b.setButtonType(.momentaryChange)
            b.widthAnchor.constraint(equalToConstant: 22).isActive = true
            b.heightAnchor.constraint(equalToConstant: 22).isActive = true
            swatches.append(b)
        }

        widthControl.segmentCount = Palette.widths.count
        widthControl.trackingMode = .selectOne
        for (i, entry) in Palette.widths.enumerated() {
            widthControl.setImage(lineImage(entry.points), forSegment: i)
            widthControl.setToolTip("\(entry.name) ([ / ])", forSegment: i)
            widthControl.setWidth(34, forSegment: i)
        }
        widthControl.target = self
        widthControl.action = #selector(widthChanged)

        let undoButton = iconButton("arrow.uturn.backward", "Undo (⌘Z)", #selector(undoAction))
        let redoButton = iconButton("arrow.uturn.forward", "Redo (⇧⌘Z)", #selector(redoAction))

        regionButton.image = symbol("crop", "Adjust Region")
        regionButton.setButtonType(.pushOnPushOff)
        regionButton.bezelStyle = .texturedRounded
        regionButton.toolTip = "Adjust Region (C)"
        regionButton.target = self
        regionButton.action = #selector(toggleRegionAdjust)

        let saveButton = NSButton(title: "Save", target: self, action: #selector(save(_:)))
        saveButton.toolTip = "Save PNG (⌘S)"
        copyButton.title = "Copy"
        copyButton.bezelStyle = .rounded
        copyButton.target = self
        copyButton.action = #selector(copy(_:))
        copyButton.toolTip = "Copy to clipboard (⌘C or Return)"
        copyButton.keyEquivalent = "\r"
        copyButton.bezelColor = .controlAccentColor

        statusLabel.textColor = .secondaryLabelColor
        statusLabel.font = .systemFont(ofSize: 12)

        let colorStack = NSStackView(views: swatches)
        colorStack.spacing = 4

        let bar = NSStackView()
        bar.orientation = .horizontal
        bar.spacing = 14
        bar.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        for v in [toolControl, colorStack, widthControl, regionButton, undoButton, redoButton] as [NSView] {
            bar.addView(v, in: .leading)
        }
        bar.setCustomSpacing(4, after: undoButton)
        for v in [statusLabel, saveButton, copyButton] as [NSView] {
            bar.addView(v, in: .trailing)
        }
        bar.setCustomSpacing(8, after: saveButton)

        let separator = NSBox()
        separator.boxType = .separator

        for v in [bar, separator, canvas] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: root.topAnchor),
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: toolbarHeight - 1),
            separator.topAnchor.constraint(equalTo: bar.bottomAnchor),
            separator.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            canvas.topAnchor.constraint(equalTo: separator.bottomAnchor),
            canvas.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
    }

    private func symbol(_ name: String, _ label: String) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: label) ?? NSImage()
    }

    private func iconButton(_ name: String, _ tip: String, _ action: Selector) -> NSButton {
        let b = NSButton(image: symbol(name, tip), target: self, action: action)
        b.bezelStyle = .texturedRounded
        b.toolTip = tip
        return b
    }

    private func lineImage(_ points: CGFloat) -> NSImage {
        let img = NSImage(size: NSSize(width: 20, height: 14), flipped: false) { rect in
            NSColor.black.setFill()
            NSRect(x: 1, y: (rect.height - points) / 2, width: rect.width - 2, height: points).fill()
            return true
        }
        img.isTemplate = true
        return img
    }

    private func swatchImage(_ color: NSColor, selected: Bool) -> NSImage {
        NSImage(size: NSSize(width: 22, height: 22), flipped: false) { rect in
            if selected {
                NSColor.controlAccentColor.setStroke()
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
                ring.lineWidth = 2
                ring.stroke()
            }
            let dot = NSBezierPath(ovalIn: rect.insetBy(dx: 4, dy: 4))
            color.setFill()
            dot.fill()
            NSColor.black.withAlphaComponent(0.25).setStroke()
            dot.lineWidth = 1
            dot.stroke()
            return true
        }
    }

    private func syncControls() {
        toolControl.selectedSegment = canvas.tool.rawValue
        widthControl.selectedSegment = canvas.widthIndex
        for (i, b) in swatches.enumerated() {
            b.image = swatchImage(Palette.colors[i].color, selected: i == canvas.colorIndex)
        }
    }

    private var visibleFrame: NSRect {
        (window?.screen ?? screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    /// Content size that shows the canvas's visible region at 1:1, capped to the screen.
    private func fittingContentSize(in visible: NSRect) -> NSSize {
        let size = canvas.pointSize(of: canvas.visibleRegion)
        let pad = CanvasView.padding * 2
        return NSSize(
            width: min(max(size.width + pad, Self.minContent.width), visible.width * 0.9),
            height: min(max(size.height + pad, Self.minContent.height - Self.toolbarHeight) + Self.toolbarHeight,
                        visible.height * 0.9)
        )
    }

    /// Resizes the window around its current center to fit the visible region.
    private func refitWindow() {
        guard let window else { return }
        let visible = visibleFrame
        let content = fittingContentSize(in: visible)
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: content))
        frame.origin = NSPoint(x: window.frame.midX - frame.width / 2, y: window.frame.maxY - frame.height)
        frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
        frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        window.setFrame(frame, display: true, animate: true)
    }

    private func updateTitle() {
        let r = canvas.cropRect
        window?.title = "ReadSnapper — \(Int(r.width)) × \(Int(r.height))"
    }

    private func flash(_ text: String) {
        statusLabel.stringValue = text
        let current = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if self?.statusLabel.stringValue == current { self?.statusLabel.stringValue = "" }
        }
    }

    // MARK: Actions

    @objc private func toolChanged() {
        canvas.tool = Tool(rawValue: toolControl.selectedSegment) ?? .rectangle
        canvas.needsDisplay = true
        window?.makeFirstResponder(canvas)
    }

    @objc private func colorChanged(_ sender: NSButton) {
        canvas.setColorIndex(sender.tag)
        window?.makeFirstResponder(canvas)
    }

    @objc private func widthChanged() {
        canvas.setWidthIndex(widthControl.selectedSegment)
        window?.makeFirstResponder(canvas)
    }

    @objc private func toggleRegionAdjust() {
        if canvas.isAdjustingRegion { canvas.endRegionAdjust(apply: true) } else { canvas.beginRegionAdjust() }
        window?.makeFirstResponder(canvas)
    }

    @objc private func undoAction() { undo.undo() }
    @objc private func redoAction() { undo.redo() }

    private func renderedImage() -> CGImage? {
        canvas.endRegionAdjust(apply: true)
        return Renderer.render(canvas.fullImage, crop: canvas.cropRect, annotations: canvas.annotations)
    }

    @objc func copy(_ sender: Any?) {
        guard let image = renderedImage(), Clipboard.copy(image, scale: canvas.scale) else {
            NSSound.beep()
            return
        }
        if Prefs.closeAfterCopy {
            window?.close()
        } else {
            flash("Copied")
        }
    }

    @objc func save(_ sender: Any?) {
        guard let image = renderedImage() else { NSSound.beep(); return }
        do {
            let url = try FileSaver.save(image, scale: canvas.scale)
            flash("Saved \(url.lastPathComponent)")
        } catch {
            let alert = NSAlert(error: error)
            alert.beginSheetModal(for: window!)
        }
    }

    // MARK: CanvasViewDelegate

    func canvasDidChangeTool(_ canvas: CanvasView) { syncControls() }
    func canvasDidChangeStyle(_ canvas: CanvasView) { syncControls() }
    func canvasRequestsClose(_ canvas: CanvasView) { window?.performClose(nil) }

    func canvasDidChangeMode(_ canvas: CanvasView) {
        let adjusting = canvas.isAdjustingRegion
        regionButton.state = adjusting ? .on : .off
        // Return applies the region while adjusting; otherwise it copies.
        copyButton.keyEquivalent = adjusting ? "" : "\r"
        for control in [toolControl, widthControl] as [NSControl] + swatches { control.isEnabled = !adjusting }
        statusLabel.stringValue = adjusting ? "Drag to adjust · Return to apply · Esc to cancel" : ""
        refitWindow()
    }

    func canvasDidChangeCrop(_ canvas: CanvasView) {
        updateTitle()
        refitWindow()
    }

    // MARK: NSWindowDelegate

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { undo }

    func windowWillClose(_ notification: Notification) {
        onClose?(self)
    }
}
