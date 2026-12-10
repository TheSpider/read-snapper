import CoreGraphics

enum Renderer {
    /// Crops the full capture to `crop` and flattens the annotations onto it at full
    /// pixel resolution. Annotations are in full-image pixel coordinates.
    static func render(_ fullImage: CGImage, crop: CGRect, annotations: [Annotation]) -> CGImage? {
        guard let base = fullImage.cropping(to: crop) else { return nil }
        if annotations.isEmpty { return base }
        let w = base.width, h = base.height
        var space = base.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        if !space.supportsOutput { space = CGColorSpace(name: CGColorSpace.sRGB)! }
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                      | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        ctx.interpolationQuality = .none
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Flip to top-left origin, then shift so full-image coordinates map onto the crop.
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: -crop.minX, y: -crop.minY)
        for annotation in annotations { annotation.draw(in: ctx) }
        return ctx.makeImage()
    }
}
