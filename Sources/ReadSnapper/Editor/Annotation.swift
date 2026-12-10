import CoreGraphics

/// A single mark on the image. All geometry is in image pixel space, top-left origin.
struct Annotation {
    enum Kind {
        case rect(from: CGPoint, to: CGPoint)
        case stroke([CGPoint])
    }

    var kind: Kind
    var color: CGColor
    /// Line width in image pixels.
    var width: CGFloat

    var path: CGPath {
        let path = CGMutablePath()
        switch kind {
        case let .rect(a, b):
            path.addRect(CGRect(x: min(a.x, b.x), y: min(a.y, b.y),
                                width: abs(b.x - a.x), height: abs(b.y - a.y)))
        case let .stroke(points):
            guard let first = points.first else { break }
            path.move(to: first)
            if points.count == 1 {
                path.addLine(to: CGPoint(x: first.x + 0.01, y: first.y)) // renders as a dot
            } else {
                // Midpoint quadratic smoothing.
                for i in 1..<points.count {
                    let prev = points[i - 1], cur = points[i]
                    let mid = CGPoint(x: (prev.x + cur.x) / 2, y: (prev.y + cur.y) / 2)
                    path.addQuadCurve(to: mid, control: prev)
                }
                path.addLine(to: points[points.count - 1])
            }
        }
        return path
    }

    func draw(in ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        switch kind {
        case .rect:
            ctx.setLineJoin(.miter)
            ctx.setLineCap(.square)
        case .stroke:
            ctx.setLineJoin(.round)
            ctx.setLineCap(.round)
        }
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// Whether the mark is big enough to keep.
    var isMeaningful: Bool {
        switch kind {
        case let .rect(a, b): return abs(b.x - a.x) >= 2 && abs(b.y - a.y) >= 2
        case let .stroke(points): return !points.isEmpty
        }
    }
}

extension Annotation {
    /// Normalized rectangle for `.rect` annotations, nil for strokes.
    var rect: CGRect? {
        get {
            guard case let .rect(a, b) = kind else { return nil }
            return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        }
        set {
            guard let r = newValue, case .rect = kind else { return }
            kind = .rect(from: CGPoint(x: r.minX, y: r.minY), to: CGPoint(x: r.maxX, y: r.maxY))
        }
    }
}

extension Annotation {
    /// Bounding box of the geometry, ignoring line width.
    var pathBounds: CGRect { path.boundingBoxOfPath }

    /// Whether `p` (image pixels) is on the drawn line, within `tolerance` pixels.
    func hitTest(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        path.copy(strokingWithWidth: width + 2 * tolerance, lineCap: .round, lineJoin: .round, miterLimit: 10)
            .contains(p)
    }

    func offsetBy(dx: CGFloat, dy: CGFloat) -> Annotation {
        var a = self
        switch kind {
        case let .rect(from, to):
            a.kind = .rect(from: CGPoint(x: from.x + dx, y: from.y + dy), to: CGPoint(x: to.x + dx, y: to.y + dy))
        case let .stroke(points):
            a.kind = .stroke(points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) })
        }
        return a
    }
}
