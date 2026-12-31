import AppKit

enum EditorActionGlyphs {
    static func draw(_ name: String, in bounds: NSRect, color: NSColor) -> Bool {
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: bounds.midX - 10, y: bounds.midY - 8)
        context.scaleBy(x: 0.5, y: 0.5)
        context.setShouldAntialias(true)
        context.setFillColor(color.cgColor)

        switch name {
        case "crop":
            crop(in: context)
        case "photo.badge.plus.fill":
            addImage(in: context)
        case "photo.artframe":
            background(in: context)
        case "pin.fill":
            pin(in: context)
        case "square.on.square.fill":
            copy(in: context)
        default:
            return false
        }
        return true
    }

    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x, y: y)
    }

    private static func rounded(_ rect: CGRect, radius r: CGFloat, inset c: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let left = rect.minX, top = rect.minY, right = rect.maxX, bottom = rect.maxY
        path.move(to: p(left + r, top))
        path.addLine(to: p(right - r, top))
        path.addCurve(to: p(right, top + r), control1: p(right - c, top), control2: p(right, top + c))
        path.addLine(to: p(right, bottom - r))
        path.addCurve(to: p(right - r, bottom), control1: p(right, bottom - c), control2: p(right - c, bottom))
        path.addLine(to: p(left + r, bottom))
        path.addCurve(to: p(left, bottom - r), control1: p(left + c, bottom), control2: p(left, bottom - c))
        path.addLine(to: p(left, top + r))
        path.addCurve(to: p(left + r, top), control1: p(left, top + c), control2: p(left + c, top))
        path.closeSubpath()
        return path
    }

    private static func crop(in context: CGContext) {
        let half = CGMutablePath()
        half.move(to: p(10, 2))
        half.addArc(tangent1End: p(10, 0), tangent2End: p(14, 0), radius: 2)
        half.addArc(tangent1End: p(14, 0), tangent2End: p(14, 22), radius: 2)
        half.addLine(to: p(14, 22))
        half.addLine(to: p(24, 22))
        half.addLine(to: p(24, 26))
        half.addArc(tangent1End: p(10, 26), tangent2End: p(10, 2), radius: 1.5)
        half.closeSubpath()
        half.move(to: p(8, 6))
        half.addArc(tangent1End: p(4, 6), tangent2End: p(4, 10), radius: 2)
        half.addArc(tangent1End: p(4, 10), tangent2End: p(8, 10), radius: 2)
        half.addLine(to: p(8, 10))
        half.closeSubpath()
        context.addPath(half)
        context.translateBy(x: 40, y: 32)
        context.scaleBy(x: -1, y: -1)
        context.addPath(half)
        context.fillPath()
    }

    private static func photo(in context: CGContext) {
        context.addPath(rounded(CGRect(x: 9, y: 7, width: 22, height: 18), radius: 3, inset: 1.26))
        context.addEllipse(in: CGRect(x: 14.4, y: 11.3, width: 4.6, height: 4.75))
        context.move(to: p(11.5, 20.65))
        context.addQuadCurve(to: p(11.96, 19.7), control: p(11.5, 20.02))
        context.addLine(to: p(13.95, 17.99))
        context.addQuadCurve(to: p(15.8, 17.99), control: p(14.88, 17.57))
        context.addLine(to: p(17.9, 19.79))
        context.addLine(to: p(22.16, 15.94))
        context.addQuadCurve(to: p(24.9, 15.9), control: p(23.46, 14.94))
        context.addLine(to: p(28.25, 19.12))
        context.addQuadCurve(to: p(28.5, 20.65), control: p(28.57, 19.64))
        context.addLine(to: p(28.5, 21.13))
        context.addQuadCurve(to: p(27.1, 22.5), control: p(28.5, 22.5))
        context.addLine(to: p(12.9, 22.5))
        context.addQuadCurve(to: p(11.5, 21.13), control: p(11.5, 22.5))
        context.closePath()
        context.fillPath(using: .evenOdd)
    }

    private static func addImage(in context: CGContext) {
        context.saveGState()
        context.addRect(CGRect(x: 0, y: 0, width: 40, height: 32))
        context.addEllipse(in: CGRect(x: 19, y: 13, width: 22, height: 22))
        context.clip(using: .evenOdd)
        context.translateBy(x: 17, y: 14.55)
        context.scaleBy(x: 28 / 22, y: 1.25)
        context.translateBy(x: -20, y: -16)
        photo(in: context)
        context.restoreGState()

        context.addEllipse(in: CGRect(x: 22, y: 16, width: 16, height: 16))
        context.addPath(rounded(CGRect(x: 29, y: 18, width: 2, height: 12), radius: 1, inset: 0.45))
        context.addPath(rounded(CGRect(x: 24, y: 23, width: 12, height: 2), radius: 1, inset: 0.45))
        context.addRect(CGRect(x: 29, y: 23, width: 2, height: 2))
        context.fillPath(using: .evenOdd)
    }

    private static func background(in context: CGContext) {
        let frame = CGRect(x: 3, y: 1, width: 34, height: 30)
        context.addPath(rounded(frame, radius: 8, inset: 3))
        context.addPath(rounded(frame.insetBy(dx: 2, dy: 2), radius: 5.5, inset: 2.06))
        context.fillPath(using: .evenOdd)
        context.setAlpha(0.3)
        context.addPath(rounded(frame.insetBy(dx: 1, dy: 1), radius: 7, inset: 2.5))
        context.addPath(rounded(CGRect(x: 9, y: 7, width: 22, height: 18), radius: 3, inset: 1.26))
        context.fillPath(using: .evenOdd)
        context.setAlpha(1)
        photo(in: context)
    }

    private static func pin(in context: CGContext) {
        context.move(to: p(7, 30))
        context.addLine(to: p(14.65, 18.47))
        context.addLine(to: p(10.37, 14.2))
        context.addQuadCurve(to: p(10.43, 11.98), control: p(9.32, 13.1))
        context.addCurve(to: p(18.92, 9.84), control1: p(12.34, 10.35), control2: p(15.82, 9.58))
        context.addLine(to: p(24.43, 3.21))
        context.addCurve(to: p(29.73, 3.07), control1: p(25.92, 1.58), control2: p(28.08, 1.68))
        context.addLine(to: p(33.93, 7.27))
        context.addCurve(to: p(33.79, 12.57), control1: p(35.32, 8.92), control2: p(35.42, 11.08))
        context.addLine(to: p(27.16, 18.08))
        context.addCurve(to: p(25.02, 26.57), control1: p(27.42, 21.18), control2: p(26.65, 24.66))
        context.addQuadCurve(to: p(22.8, 26.63), control: p(23.9, 27.68))
        context.addLine(to: p(18.53, 22.35))
        context.closePath()
        context.fillPath()
    }

    private static func copy(in context: CGContext) {
        let page = CGRect(x: 12, y: 2, width: 22, height: 22)
        context.saveGState()
        context.addRect(CGRect(x: 0, y: 0, width: 40, height: 32))
        context.addPath(rounded(page.insetBy(dx: -2, dy: -2), radius: 7, inset: 2.25))
        context.clip(using: .evenOdd)
        context.setAlpha(0.5)
        context.addPath(rounded(page.offsetBy(dx: -6, dy: 6), radius: 5, inset: 1.45))
        context.fillPath()
        context.restoreGState()

        context.addPath(rounded(page, radius: 5, inset: 1.45))
        context.clip()
        context.addRect(page)
        context.move(to: p(22, 2))
        context.addLine(to: p(34, 2))
        context.addLine(to: p(34, 14))
        context.addLine(to: p(26, 14))
        context.addCurve(to: p(22, 10), control1: p(23.73, 14), control2: p(22, 12.27))
        context.closePath()
        context.move(to: p(24, 2))
        context.addLine(to: p(34, 12))
        context.addArc(tangent1End: p(24, 12), tangent2End: p(24, 2), radius: 2)
        context.closePath()
        context.fillPath(using: .evenOdd)
    }
}
