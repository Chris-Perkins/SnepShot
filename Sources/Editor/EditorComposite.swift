import AppKit

extension EditorDocument {
    func compositeSource(on source: EditorSource, in area: CGRect) -> EditorSource? {
        let width = (area.width * source.scale).rounded()
        let height = (area.height * source.scale).rounded()
        guard area.minX.isFinite, area.minY.isFinite, !area.isEmpty,
              (1...65536).contains(width), (1...65536).contains(height), width * height <= 150_000_000,
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width), pixelsHigh: Int(height),
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32),
              let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        let cg = graphics.cgContext
        cg.scaleBy(x: width / area.width, y: height / area.height)
        cg.translateBy(x: -area.minX, y: -area.minY)
        if !crop.contains(area) || !source.bounds.contains(area) {
            source.drawMargin(in: area)
        }
        cg.saveGState()
        cg.clip(to: crop)
        source.image.draw(in: source.bounds, from: .zero, operation: .copy, fraction: 1)
        cg.restoreGState()
        for mark in marks where mark.tool == .image {
            mark.draw(on: source)
        }
        NSGraphicsContext.restoreGraphicsState()
        bitmap.size = area.size
        let image = NSImage(size: area.size)
        image.addRepresentation(bitmap)
        return EditorSource(image)
    }
}

extension EditorSource {
    func drawCompositeFilter(_ type: EditorRedaction, in rect: CGRect, area: CGRect, strength: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current?.cgContext.translateBy(x: area.minX, y: area.minY)
        drawFilter(type, in: rect.offsetBy(dx: -area.minX, dy: -area.minY), strength: strength)
    }
}
