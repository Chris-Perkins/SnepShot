import AppKit

extension EditorMark {
    func drawSelection(zoom: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let unit = 1 / zoom
        let color = NSColor(srgbRed: 0.27, green: 0.70, blue: 1, alpha: 0.56)
        let ring = NSBezierPath()
        ring.windingRule = .evenOdd
        func band(_ path: NSBezierPath, _ width: CGFloat) {
            let outer = path.cgPath.copy(strokingWithWidth: width + 7 * unit, lineCap: .round, lineJoin: .round, miterLimit: 1)
            ring.append(NSBezierPath(cgPath: outer))
            if width > 0 {
                let inner = path.cgPath.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
                ring.append(NSBezierPath(cgPath: inner))
            }
        }
        switch tool {
        case .arrow:
            let arrow = arrowPath
            NSGraphicsContext.saveGraphicsState()
            let outside = NSBezierPath(rect: arrow.bounds.insetBy(dx: -6 * unit, dy: -6 * unit))
            outside.append(arrow)
            outside.windingRule = .evenOdd
            outside.addClip()
            arrow.lineWidth = 7 * unit
            arrow.lineCapStyle = .round
            arrow.lineJoinStyle = .round
            color.setStroke()
            arrow.stroke()
            NSGraphicsContext.restoreGraphicsState()
        case .line, .pen: band(path, style.width)
        case .highlighter where !style.filled: band(path, style.width)
        case .number:
            ring.appendOval(in: bounds.insetBy(dx: -3.5 * unit, dy: -3.5 * unit))
            ring.appendOval(in: bounds)
        case .rectangle, .ellipse:
            let shape = tool == .ellipse ? NSBezierPath(ovalIn: bounds) : NSBezierPath(rect: bounds)
            band(shape, style.filled ? 0 : style.width)
        case .image:
            let outline = NSBezierPath(rect: bounds)
            outline.lineWidth = 4 * unit
            outline.lineJoinStyle = .miter
            color.setStroke()
            outline.stroke()
        case .text, .highlighter:
            let radius = tool == .highlighter ? min(bounds.width / 2, bounds.height / 4) : style.textCornerRadius(for: bounds)
            let outline = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
            outline.lineWidth = 2.5 * unit
            NSColor.controlAccentColor.setStroke()
            outline.stroke()
        case .spotlight: band(NSBezierPath(cgPath: style.spotlight.path(in: bounds)), 0)
        default: band(NSBezierPath(rect: bounds), 0)
        }
        color.setFill()
        ring.fill()
        if tool == .pen || tool == .highlighter { return }
        for (index, point) in handles.enumerated() {
            let bend = index == 2 && bendable
            let radius = (bend ? 7 : 8) * unit
            let rect = CGRect(origin: point, size: .zero).insetBy(dx: -radius, dy: -radius)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowBlurRadius = 6
            shadow.shadowOffset = CGSize(width: 0, height: -1)
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.23)
            shadow.set()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: rect).fill()
            NSGraphicsContext.restoreGraphicsState()
            (bend ? NSColor.systemPink : NSColor.systemBlue).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 2 * unit, dy: 2 * unit)).fill()
        }
    }
}
