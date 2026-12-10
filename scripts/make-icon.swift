// Renders the app icon. Usage: swift scripts/make-icon.swift Resources/AppIcon.icns
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.icns"

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let inset = s * 0.1
    let rect = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let shape = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.225, yRadius: rect.width * 0.225)
    NSGradient(starting: NSColor(srgbRed: 1.0, green: 0.42, blue: 0.33, alpha: 1),
               ending: NSColor(srgbRed: 0.80, green: 0.10, blue: 0.16, alpha: 1))!
        .draw(in: shape, angle: -90)

    // Viewfinder corner brackets.
    NSColor.white.setStroke()
    let b = rect.insetBy(dx: rect.width * 0.18, dy: rect.width * 0.18)
    let arm = b.width * 0.28
    let path = NSBezierPath()
    path.lineWidth = s * 0.045
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    for (cx, cy, dx, dy) in [(b.minX, b.minY, 1.0, 1.0), (b.maxX, b.minY, -1.0, 1.0),
                             (b.minX, b.maxY, 1.0, -1.0), (b.maxX, b.maxY, -1.0, -1.0)] {
        path.move(to: NSPoint(x: cx, y: cy + dy * arm))
        path.line(to: NSPoint(x: cx, y: cy))
        path.line(to: NSPoint(x: cx + dx * arm, y: cy))
    }
    path.stroke()

    // Annotation rectangle inside.
    let mark = NSBezierPath(rect: b.insetBy(dx: b.width * 0.24, dy: b.height * 0.3))
    mark.lineWidth = s * 0.03
    NSColor(srgbRed: 1, green: 0.85, blue: 0.2, alpha: 1).setStroke()
    mark.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try render(size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", out]
try task.run()
task.waitUntilExit()
print(task.terminationStatus == 0 ? "Wrote \(out)" : "iconutil failed")
