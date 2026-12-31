import AppKit

struct EditorCrop {
    let original: EditorDocument
    let tool: EditorTool
    var color: NSColor
    var ratio: CGFloat?
    var snap = prefs.bool(forKey: "snapCropEdges") {
        didSet { prefs.set(snap, forKey: "snapCropEdges") }
    }

    static func color(of image: NSImage) -> NSColor {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let sample = cg.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1)),
              let ink = NSBitmapImageRep(cgImage: sample).colorAt(x: 0, y: 0) else { return .white }
        return ink
    }

    static func handles(_ r: CGRect) -> [CGPoint] {
        r.editorCorners + [CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.midY),
                           CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.minX, y: r.midY)]
    }

    static func fit(_ ratio: CGFloat, in rect: CGRect) -> CGRect {
        let width = min(rect.width, rect.height * ratio)
        let height = width / ratio
        return CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
    }

    func dragged(_ point: CGPoint, anchor: CGPoint, before: CGRect?, handle: Int?, bounds: CGRect, zoom: CGFloat, flags: NSEvent.ModifierFlags) -> CGRect {
        var p = point
        if snap != flags.contains(.command) {
            for x in [bounds.minX, bounds.maxX] where abs(x - point.x) < 8 / zoom { p.x = x }
            for y in [bounds.minY, bounds.maxY] where abs(y - point.y) < 8 / zoom { p.y = y }
        }
        let scale = ratio ?? (flags.contains(.shift) ? 1 : nil)
        if let base = before, let handle, handle >= 4 {
            if handle == 4 || handle == 6 {
                let other = handle == 4 ? base.maxY : base.minY
                let h = abs(p.y - other)
                let w = scale.map { h * $0 } ?? base.width
                return CGRect(x: base.midX - w / 2, y: min(p.y, other), width: w, height: h)
            }
            let other = handle == 5 ? base.minX : base.maxX
            let w = abs(p.x - other)
            let h = scale.map { w / $0 } ?? base.height
            return CGRect(x: min(p.x, other), y: base.midY - h / 2, width: w, height: h)
        }
        if let scale {
            let w = min(abs(p.x - anchor.x), abs(p.y - anchor.y) * scale)
            p.x = anchor.x + (p.x < anchor.x ? -w : w)
            p.y = anchor.y + (p.y < anchor.y ? -w : w) / scale
        }
        return editorRect(anchor, p)
    }

    func draw(_ crop: CGRect, zoom: CGFloat, canvas: CGRect) {
        let mask = NSBezierPath(rect: canvas.union(crop))
        mask.appendRect(crop)
        mask.windingRule = .evenOdd
        NSColor(white: 0.06, alpha: 0.54).setFill()
        mask.fill()
        let grid = NSBezierPath()
        let unit = 1 / zoom
        for k: CGFloat in [1 / 3, 2 / 3] {
            grid.move(to: CGPoint(x: crop.minX + crop.width * k, y: crop.minY))
            grid.line(to: CGPoint(x: crop.minX + crop.width * k, y: crop.maxY))
            grid.move(to: CGPoint(x: crop.minX, y: crop.minY + crop.height * k))
            grid.line(to: CGPoint(x: crop.maxX, y: crop.minY + crop.height * k))
        }
        grid.lineWidth = unit
        NSColor.white.withAlphaComponent(0.72).setStroke()
        grid.stroke()
        let border = NSBezierPath(rect: crop)
        border.lineWidth = unit
        NSColor.white.setStroke()
        border.stroke()
        let grips = NSBezierPath()
        grips.lineWidth = 4 * unit
        grips.lineCapStyle = .round
        grips.lineJoinStyle = .round
        let d = min(unit * 14, crop.width / 5, crop.height / 5)
        for (i, c) in Self.handles(crop).enumerated() {
            if i < 4 {
                grips.move(to: CGPoint(x: c.x + (c.x < crop.midX ? d : -d), y: c.y))
                grips.line(to: c)
                grips.line(to: CGPoint(x: c.x, y: c.y + (c.y < crop.midY ? d : -d)))
            } else {
                let dx = i.isMultiple(of: 2) ? d / 2 : 0
                let dy = i.isMultiple(of: 2) ? 0 : d / 2
                grips.move(to: CGPoint(x: c.x - dx, y: c.y - dy))
                grips.line(to: CGPoint(x: c.x + dx, y: c.y + dy))
            }
        }
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 2
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
        shadow.shadowOffset = CGSize(width: 0, height: -1)
        shadow.set()
        grips.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }

    func expanded(_ rect: CGRect, from source: EditorSource, crop: CGRect) -> EditorSource? {
        let w = Int((rect.width * source.scale).rounded()), h = Int((rect.height * source.scale).rounded())
        guard w > 0, h > 0, w <= 65536, h <= 65536, w * h <= 150_000_000,
              let buffer = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        buffer.size = rect.size
        guard let context = NSGraphicsContext(bitmapImageRep: buffer) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        color.setFill()
        CGRect(origin: .zero, size: rect.size).fill()
        context.cgContext.translateBy(x: -rect.minX, y: -rect.minY)
        NSBezierPath(rect: crop).addClip()
        source.image.draw(in: source.bounds, from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        let next = NSImage(size: rect.size)
        next.addRepresentation(buffer)
        return EditorSource(next)
    }
}
