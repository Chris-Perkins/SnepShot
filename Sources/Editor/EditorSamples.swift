import AppKit
import CoreText

enum EditorSamples {
    static func drawTextStyle(_ style: EditorTextBackground, in rect: NSRect, color: NSColor) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.midX, y: rect.midY)
        context.scaleBy(x: rect.width / 52, y: rect.height / 26)
        context.setFillColor(color.cgColor)

        var sample = EditorStyle(.text)
        sample.textBackground = style
        let frame: CGRect
        switch style {
        case .mono:
            sample.width = 20
            frame = CGRect(x: -22.75, y: -7, width: 46.5, height: 14.25)
        case .monoBox:
            sample.width = 18
            frame = CGRect(x: -21.5, y: -6, width: 42, height: 13)
        case .roundedBox:
            sample.width = 14
            frame = CGRect(x: -16, y: -5, width: 31, height: 10)
        default:
            sample.width = 19
            frame = CGRect(x: -19.5, y: sample.textFill == nil ? -7.5 : -6.5, width: 40, height: 13.75)
        }
        let text = lettering("Text", font: sample.textFont, in: frame)
        if style == .outlined {
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.addPath(text.copy(strokingWithWidth: 5, lineCap: .round, lineJoin: .round, miterLimit: 1))
            context.fillPath()
            context.setBlendMode(.clear)
            context.addPath(text)
            context.fillPath()
            context.endTransparencyLayer()
        } else if sample.textFill != nil {
            let radius: CGFloat = style == .roundedBox ? 13 : (style == .monoBox ? 0 : 5)
            let box = style == .monoBox
                ? CGRect(x: -25, y: -10, width: 50, height: 21)
                : CGRect(x: -26, y: -13, width: 52, height: 26)
            context.addPath(CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.addPath(text)
            context.fillPath(using: .evenOdd)
        } else {
            context.addPath(text)
            context.fillPath()
        }
    }

    static func drawTextSize(_ size: CGFloat, in rect: NSRect, color: NSColor) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        let sizes = EditorTool.text.sizes
        let index = sizes.firstIndex { $0 >= size } ?? (sizes.count - 1)
        let fraction = CGFloat(index) / CGFloat(sizes.count - 1)
        let width = (9 + 24 * fraction) * rect.width / 34
        let height = (6 + 15.75 * fraction) * rect.height / 30
        let frame = CGRect(x: rect.minX + 0.25, y: rect.midY - 1 - height / 2, width: width, height: height)
        let font = NSFont.systemFont(ofSize: 30, weight: .medium)
        context.setFillColor(color.cgColor)
        context.addPath(lettering("Aa", font: font, in: frame))
        context.fillPath()
    }

    private static func lettering(_ label: String, font: NSFont, in frame: CGRect) -> CGPath {
        let attributed = NSAttributedString(string: label, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(attributed as CFAttributedString)
        let path = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &positions)
            for (glyph, point) in zip(glyphs, positions) {
                if let shape = CTFontCreatePathForGlyph(font as CTFont, glyph, nil) {
                    path.addPath(shape, transform: CGAffineTransform(translationX: point.x, y: point.y))
                }
            }
        }
        let bounds = path.boundingBoxOfPath
        guard !bounds.isEmpty else { return path }
        var transform = CGAffineTransform(translationX: frame.minX, y: frame.maxY)
            .scaledBy(x: frame.width / bounds.width, y: -frame.height / bounds.height)
            .translatedBy(x: -bounds.minX, y: -bounds.minY)
        return path.copy(using: &transform) ?? path
    }

    static func drawArrow(_ arrow: EditorArrow, in rect: NSRect, color: NSColor) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.midX, y: rect.midY)
        context.scaleBy(x: rect.width / 42, y: rect.height / 20)
        context.setFillColor(color.cgColor)
        context.setStrokeColor(color.cgColor)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineWidth(2.7)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        switch arrow {
        case .straight:
            context.move(to: p(19, -1.3))
            context.addLine(to: p(-5, -3.4))
            context.addArc(tangent1End: p(-4.25, -9), tangent2End: p(-22, -0.5), radius: 1)
            context.addArc(tangent1End: p(-22, -0.5), tangent2End: p(-4.25, 8), radius: 1)
            context.addArc(tangent1End: p(-4.25, 8), tangent2End: p(-5, 2.4), radius: 1)
            context.addLine(to: p(-5, 2.4))
            context.addLine(to: p(19, 0.3))
            context.addCurve(to: p(19, -1.3), control1: p(19.9, 0.2), control2: p(19.9, -1.2))
            context.fillPath()
        case .tapered:
            context.addLines(between: [p(-21, -0.5), p(-4, -9), p(-7, -4), p(20.5, -0.9)])
            context.addCurve(to: p(20.5, -0.1), control1: p(21.1, -0.8), control2: p(21.1, -0.2))
            context.addLine(to: p(-7, 3))
            context.addLine(to: p(-4, 8))
            context.fillPath()
        case .open:
            context.move(to: p(-18.25, 4.9))
            context.addCurve(to: p(18.75, 4.9), control1: p(-5, -6.5), control2: p(9, -6.5))
            context.addLines(between: [p(-17, -3.6), p(-18.25, 4.9), p(-9.9, 6.2)])
            context.strokePath()
        case .doubleEnded:
            context.move(to: p(-18.5, 5.5))
            context.addCurve(to: p(18.5, 5.5), control1: p(-7.5, -8.25), control2: p(6.5, -8.25))
            for sign: CGFloat in [-1, 1] {
                context.addLines(between: [p(sign * 18.5, -2.5), p(sign * 18.5, 5.5), p(sign * 10.5, 5.5)])
            }
            context.strokePath()
        }
    }
}
