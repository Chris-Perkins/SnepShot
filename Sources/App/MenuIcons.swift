import AppKit

enum MenuArtwork {
    static let size = NSSize(width: 23, height: 24)

    static func icon(_ draw: @escaping () -> Void) -> NSImage {
        let image = NSImage(size: size, flipped: true) { _ in
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.translateBy(x: 3, y: 4)
            NSColor.black.set()
            draw()
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        image.isTemplate = true
        return image
    }

    static func symbolImage(_ name: String) -> NSImage {
        let glyph = symbol(name, 14, weight: .medium)
        return icon {
            let scale = 17 / max(glyph.size.width, glyph.size.height)
            let width = glyph.size.width * scale
            let height = glyph.size.height * scale
            glyph.draw(in: NSRect(x: 8 - width / 2, y: 8 - height / 2, width: width, height: height),
                       from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }
}

extension Command {
    var menuImage: NSImage? {
        switch self {
        case .area, .previous, .full, .window, .scrolling, .record, .gif, .history:
            return MenuArtwork.icon { self.drawMenuIcon() }
        case .preferences: return nil
        default: return MenuArtwork.symbolImage(icon)
        }
    }

    private func drawMenuIcon() {
        func stroke(_ path: NSBezierPath, _ width: CGFloat = 1.5) {
            path.lineWidth = width
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }
        func line(_ points: NSPoint...) {
            let path = NSBezierPath()
            path.move(to: points[0])
            for point in points.dropFirst() { path.line(to: point) }
            stroke(path)
        }
        func dot(_ x: CGFloat, _ y: CGFloat) {
            NSBezierPath(ovalIn: NSRect(x: x - 0.7, y: y - 0.7, width: 1.4, height: 1.4)).fill()
        }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) {
            stroke(NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r))
        }
        switch self {
        case .area:
            for index in 0..<4 {
                let path = NSBezierPath()
                path.move(to: NSPoint(x: 5, y: 0.85))
                path.line(to: NSPoint(x: 3.7, y: 0.85))
                path.curve(to: NSPoint(x: 0.85, y: 3.7), controlPoint1: NSPoint(x: 2, y: 0.85), controlPoint2: NSPoint(x: 0.85, y: 2))
                path.line(to: NSPoint(x: 0.85, y: 5))
                var rotation = AffineTransform(translationByX: 8, byY: 8)
                rotation.rotate(byDegrees: CGFloat(90 * index))
                rotation.translate(x: -8, y: -8)
                path.transform(using: rotation)
                path.lineWidth = 1.7
                path.lineCapStyle = .butt
                path.stroke()
            }
        case .previous:
            let path = NSBezierPath()
            path.appendArc(withCenter: NSPoint(x: 8, y: 8.5), radius: 6.6, startAngle: 90, endAngle: 287)
            stroke(path)
            line(.init(x: 8.7, y: 0.6), .init(x: 10.5, y: 2.5), .init(x: 9, y: 4.7))
            for angle in stride(from: -30.0, through: 70, by: 25) {
                dot(8 + 6.6 * cos(angle * .pi / 180), 8.5 + 6.6 * sin(angle * .pi / 180))
            }
        case .full:
            box(0.75, 1.75, 14.5, 10, 0.9)
            NSRect(x: 0.75, y: 10, width: 14.5, height: 2).fill()
            NSRect(x: 5.5, y: 12, width: 5, height: 2.5).fill()
            NSBezierPath(roundedRect: NSRect(x: 5, y: 14, width: 6, height: 1), xRadius: 0.5, yRadius: 0.5).fill()
        case .window:
            box(0.75, 1.75, 14.5, 11.5, 2.2)
            for x: CGFloat in [3.25, 5.25, 7.25] { dot(x, 4.1) }
        case .scrolling:
            NSColor.black.withAlphaComponent(0.4).setFill()
            NSBezierPath(roundedRect: NSRect(x: 7.65, y: 0.6, width: 1.7, height: 3), xRadius: 0.85, yRadius: 0.85).fill()
            line(.init(x: 8.5, y: 5.4), .init(x: 8.5, y: 14.5))
            line(.init(x: 4.9, y: 10.9), .init(x: 8.5, y: 14.5), .init(x: 12.1, y: 10.9))
        case .record:
            box(0.75, 3.75, 10, 8.5, 1)
            line(.init(x: 10.75, y: 7), .init(x: 14.6, y: 4.9), .init(x: 15.25, y: 5.3),
                 .init(x: 15.25, y: 10.7), .init(x: 14.6, y: 11.1), .init(x: 10.75, y: 9))
            NSColor.black.withAlphaComponent(0.38).setStroke()
            line(.init(x: 3.5, y: 10), .init(x: 7.8, y: 10))
        case .gif:
            box(1, 2.5, 14, 11, 1.7)
            for x: CGFloat in [3.4, 12.6] {
                for y: CGFloat in [5, 8, 11] { dot(x, y) }
            }
            let play = NSBezierPath()
            play.move(to: NSPoint(x: 6.5, y: 5.3))
            play.line(to: NSPoint(x: 10.4, y: 8))
            play.line(to: NSPoint(x: 6.5, y: 10.7))
            play.fill()
        case .history:
            let path = NSBezierPath()
            path.appendArc(withCenter: NSPoint(x: 8, y: 8), radius: 7.05, startAngle: 187, endAngle: 494)
            stroke(path)
            let arrow = NSBezierPath()
            arrow.move(to: NSPoint(x: -1.25, y: 6.8))
            arrow.line(to: NSPoint(x: 3.8, y: 6.8))
            arrow.line(to: NSPoint(x: 1.2, y: 10.3))
            arrow.fill()
            line(.init(x: 8, y: 4), .init(x: 8, y: 8), .init(x: 10.3, y: 10.3))
        default: break
        }
    }
}
