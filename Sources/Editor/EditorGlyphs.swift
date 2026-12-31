import AppKit

enum EditorGlyphs {
    static func draw(_ index: Int, in bounds: NSRect, color: NSColor) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: bounds.midX - 6, y: bounds.midY - 6)
        context.scaleBy(x: 0.5, y: 0.5)
        context.setShouldAntialias(true)
        context.setFillColor(color.cgColor)
        context.setStrokeColor(color.cgColor)
        context.setLineCap(.round)
        context.setLineWidth(4)

        let square = CGRect(x: 1, y: 0, width: 22, height: 22)
        switch index {
        case 0:
            context.addPath(pointer())
            context.fillPath()
        case 1:
            context.addPath(rounded(square, 2))
            context.addRect(square.insetBy(dx: 4, dy: 4))
            context.fillPath(using: .evenOdd)
        case 2:
            context.addPath(rounded(square, 4.75))
            context.fillPath()
            context.addPath(rounded(square, 4))
            context.fillPath()
        case 3:
            context.addEllipse(in: square)
            context.addEllipse(in: square.insetBy(dx: 4, dy: 4))
            context.fillPath(using: .evenOdd)
        case 4, 5:
            context.strokeLineSegments(between: [p(3, 20), p(21, 2)])
            if index == 5 {
                context.strokeLineSegments(between: [p(3, 10), p(3, 20)])
                context.strokeLineSegments(between: [p(3, 20), p(13, 20)])
            }
        case 6:
            context.addPath(letter())
            context.fillPath(using: .evenOdd)
        case 7:
            mosaic(in: context)
        case 8:
            spotlight(in: context)
        case 9:
            context.addEllipse(in: CGRect(x: 0, y: 0, width: 24, height: 24))
            context.addPath(numeral())
            context.fillPath(using: .evenOdd)
        case 10:
            context.setLineWidth(3)
            let outline = [p(2, 22), p(3, 15), p(15, 3), p(21, 9), p(9, 21), p(2, 22)]
            for (start, end) in zip(outline, outline.dropFirst()) {
                context.strokeLineSegments(between: [start, end])
            }
            context.strokeLineSegments(between: [p(12, 6), p(18, 12)])
        case 11:
            context.addPath(highlighter())
            context.fillPath(using: .evenOdd)
        default:
            break
        }
    }

    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x, y: y)
    }

    private static func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
        CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    private static func pointer() -> CGPath {
        let path = CGMutablePath()
        path.move(to: p(3, 1))
        path.addCurve(to: p(4.55, 0.12), control1: p(3, 0.28), control2: p(3.89, -0.26))
        path.addLine(to: p(19.72, 8.92))
        path.addCurve(to: p(19.49, 10.91), control1: p(20.54, 9.4), control2: p(20.4, 10.67))
        path.addLine(to: p(14.36, 12.28))
        path.addLine(to: p(18.86, 20.08))
        path.addCurve(to: p(18.43, 21.7), control1: p(19.19, 20.61), control2: p(18.97, 21.39))
        path.addLine(to: p(14.61, 23.88))
        path.addCurve(to: p(13.23, 23.5), control1: p(14.13, 24.18), control2: p(13.51, 23.97))
        path.addLine(to: p(8.63, 15.57))
        path.addLine(to: p(4.76, 19.45))
        path.addCurve(to: p(3.05, 18.6), control1: p(4.04, 19.97), control2: p(3.05, 19.38))
        path.closeSubpath()
        return path
    }

    private static func letter() -> CGPath {
        let path = CGMutablePath()
        path.move(to: p(12, 0))
        path.addCurve(to: p(15.56, 2.5), control1: p(13.9, 0), control2: p(14.9, 0.96))
        path.addLine(to: p(22.73, 19.1))
        path.addCurve(to: p(20.84, 22), control1: p(23.51, 20.65), control2: p(22.3, 22))
        path.addCurve(to: p(18.69, 20.6), control1: p(19.69, 22), control2: p(19.1, 21.59))
        path.addLine(to: p(17.18, 16.92))
        path.addLine(to: p(6.82, 16.92))
        path.addLine(to: p(5.31, 20.6))
        path.addCurve(to: p(3.16, 22), control1: p(4.9, 21.59), control2: p(4.31, 22))
        path.addCurve(to: p(1.27, 19.1), control1: p(1.7, 22), control2: p(0.49, 20.65))
        path.addLine(to: p(8.44, 2.5))
        path.addCurve(to: p(12, 0), control1: p(9.1, 0.96), control2: p(10.1, 0))
        path.closeSubpath()
        path.move(to: p(12, 4.1))
        path.addLine(to: p(8.29, 12.76))
        path.addLine(to: p(15.71, 12.76))
        path.closeSubpath()
        return path
    }

    private static func mosaic(in context: CGContext) {
        context.addPath(rounded(CGRect(x: 0, y: 0, width: 24, height: 24), 4))
        context.clip()
        let opacity: [CGFloat] = [1, 0.2, 0.6, 0.2, 1, 0.4, 2 / 3, 0.4, 0.9]
        for (index, alpha) in opacity.enumerated() {
            context.setAlpha(alpha)
            context.fill(CGRect(x: index % 3 * 8, y: index / 3 * 8, width: 8, height: 8))
        }
    }

    private static func spotlight(in context: CGContext) {
        let frame = CGRect(x: -5, y: -2, width: 34, height: 26)
        let opening = CGRect(x: 1, y: 4, width: 18, height: 12)
        context.setAlpha(0.5)
        context.addPath(rounded(frame, 4.75))
        context.addRect(opening)
        context.fillPath(using: .evenOdd)
        context.setAlpha(1)
        context.addPath(rounded(frame, 4))
        context.addPath(rounded(frame.insetBy(dx: 2, dy: 2), 2))
        context.addRect(opening)
        context.addRect(opening.insetBy(dx: 2, dy: 2))
        context.fillPath(using: .evenOdd)
    }

    private static func numeral() -> CGPath {
        let path = CGMutablePath()
        path.move(to: p(10.83, 7.95))
        path.addLine(to: p(8.9, 9.28))
        path.addCurve(to: p(6.55, 8.24), control1: p(7.78, 10.06), control2: p(6.55, 9.57))
        path.addCurve(to: p(7.38, 6.86), control1: p(6.55, 7.65), control2: p(6.79, 7.26))
        path.addLine(to: p(10.18, 4.95))
        path.addCurve(to: p(12.45, 4.25), control1: p(11.04, 4.36), control2: p(11.59, 4.25))
        path.addCurve(to: p(14.76, 6.58), control1: p(14, 4.26), control2: p(14.76, 5.03))
        path.addLine(to: p(14.76, 18.12))
        path.addCurve(to: p(12.8, 20.23), control1: p(14.76, 19.53), control2: p(14.1, 20.23))
        path.addCurve(to: p(10.83, 18.12), control1: p(11.5, 20.23), control2: p(10.83, 19.53))
        path.closeSubpath()
        return path
    }

    private static func highlighter() -> CGPath {
        let path = CGMutablePath()
        path.move(to: p(2.24, 2.49))
        path.addCurve(to: p(5.34, -1.3), control1: p(2.13, 0.34), control2: p(3.17, -1.15))
        path.addCurve(to: p(20.92, -0.61), control1: p(12.53, -1.67), control2: p(18.17, -2.1))
        path.addCurve(to: p(18.78, 7.25), control1: p(24.26, 1.26), control2: p(23.37, 5.37))
        path.addCurve(to: p(28.08, 11.84), control1: p(24.53, 6.99), control2: p(28.26, 8.08))
        path.addCurve(to: p(25.0, 16.26), control1: p(27.82, 13.57), control2: p(27.16, 14.86))
        path.addCurve(to: p(23.09, 22.01), control1: p(27.31, 17.59), control2: p(26.91, 21.91))
        path.addCurve(to: p(10.29, 23.41), control1: p(17.86, 22.01), control2: p(14.59, 22.67))
        path.addCurve(to: p(7.05, 21.02), control1: p(8.91, 23.57), control2: p(7.32, 22.65))
        path.addCurve(to: p(1.93, 13.21), control1: p(-0.38, 21.1), control2: p(-1.48, 15.49))
        path.addCurve(to: p(-3.17, 8.32), control1: p(-1.46, 12.75), control2: p(-3.11, 11.03))
        path.addCurve(to: p(2.24, 2.49), control1: p(-3.13, 5.14), control2: p(-1.28, 3.0))
        path.closeSubpath()
        let scale: CGFloat = 14 / 22
        let transform = CGAffineTransform(translationX: 13 - 12 * scale, y: 4).scaledBy(x: scale, y: scale)
        path.addPath(letter(), transform: transform)
        return path
    }
}
