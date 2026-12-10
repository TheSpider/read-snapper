import AppKit

enum ImageEncoder {
    /// Bitmap rep whose point size reflects the capture's scale (e.g. 144 dpi on Retina),
    /// matching what macOS's own screenshots do.
    static func rep(for image: CGImage, scale: CGFloat) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        return rep
    }

    static func png(_ image: CGImage, scale: CGFloat) -> Data? {
        rep(for: image, scale: scale).representation(using: .png, properties: [:])
    }
}

enum Clipboard {
    @discardableResult
    static func copy(_ image: CGImage, scale: CGFloat) -> Bool {
        let rep = ImageEncoder.rep(for: image, scale: scale)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareTypes([.png, .tiff], owner: nil)
        pasteboard.setData(png, forType: .png)
        if let tiff = rep.tiffRepresentation { pasteboard.setData(tiff, forType: .tiff) }
        return true
    }
}
