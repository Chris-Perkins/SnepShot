import AppKit

final class BackgroundButton: EditorButton {
    enum Kind {
        case menu, save, none, disclosure(Bool), add, balance
        case gradient(Int), picture(BackgroundPicture), color(NSColor), picker, position(Int)
    }

    let kind: Kind

    init(_ kind: Kind, _ title: String, _ rect: CGRect) {
        self.kind = kind
        super.init(nil, title, caption: title)
        frame = rect.insetBy(dx: -4, dy: -4)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 4, dy: 4)
        let ink = NSColor(white: editorDark ? 0.94 : 0.26, alpha: 1)
        let secondary = NSColor(white: editorDark ? 0.72 : 0.45, alpha: 1)
        let accent = NSColor(sidebarRGB: 0x0070f5)
        let background = NSColor(white: editorDark ? 0.275 : 0.855, alpha: 1)
        let radius: CGFloat = rect.height == 35 ? 9 : 8
        let shape = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        func text(_ title: String, at x: CGFloat? = nil, size: CGFloat = 11, weight: NSFont.Weight = .semibold, color: NSColor) {
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color]
            let measure = (title as NSString).size(withAttributes: attrs)
            (title as NSString).draw(at: CGPoint(x: x ?? rect.midX - measure.width / 2, y: rect.midY - measure.height / 2), withAttributes: attrs)
        }
        func arrow(_ x: CGFloat, _ direction: CGFloat) {
            let path = NSBezierPath()
            path.move(to: CGPoint(x: x - 3, y: rect.midY - 1.5 * direction))
            path.line(to: CGPoint(x: x, y: rect.midY + 1.5 * direction))
            path.line(to: CGPoint(x: x + 3, y: rect.midY - 1.5 * direction))
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.lineWidth = 1.3
            secondary.setStroke()
            path.stroke()
        }
        var outlined = false
        var ring = active
        switch kind {
        case .menu:
            background.setFill()
            shape.fill()
            text(caption ?? "", at: rect.minX + 8, color: ink)
            arrow(rect.maxX - 11.5, 1)
        case .none:
            background.setFill()
            shape.fill()
            text("None", size: 12, color: ink)
        case .disclosure(let expanded):
            text(expanded ? "Show less" : "Show more", at: rect.minX, weight: .medium, color: secondary)
            arrow(rect.maxX - 4, expanded ? -1 : 1)
        case .balance:
            ring = false
            let box = CGRect(x: rect.minX, y: rect.midY - 8, width: 16, height: 16)
            (active ? accent : background).setFill()
            NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5).fill()
            if active { text("✓", at: rect.minX + 3, size: 12, weight: .bold, color: .white) }
            text("Auto-balance", at: rect.minX + 22, size: 12, weight: .regular, color: ink)
        case .add, .save:
            let add = rect.height == 35
            if add {
                let border = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
                border.setLineDash([2, 5], count: 2, phase: 0)
                border.lineCapStyle = .round
                border.lineWidth = 1.5
                secondary.withAlphaComponent(0.48).setStroke()
                border.stroke()
            }
            let plus = NSBezierPath()
            let r: CGFloat = add ? 4 : 5
            plus.move(to: CGPoint(x: rect.midX - r, y: rect.midY))
            plus.line(to: CGPoint(x: rect.midX + r, y: rect.midY))
            plus.move(to: CGPoint(x: rect.midX, y: rect.midY - r))
            plus.line(to: CGPoint(x: rect.midX, y: rect.midY + r))
            plus.lineWidth = add ? 1.6 : 1
            plus.lineCapStyle = .round
            (add ? NSColor.labelColor : secondary).setStroke()
            plus.stroke()
        case .position(let index):
            ring = false
            let outline = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 2.5, yRadius: 2.5)
            (active ? NSColor.labelColor : NSColor.tertiaryLabelColor).set()
            outline.lineWidth = 1
            outline.stroke()
            let dot = CGRect(x: rect.minX + CGFloat(index % 3) * 4 + 1, y: rect.minY + CGFloat(index / 3) * 3 + 1, width: 8, height: 6)
            NSBezierPath(roundedRect: dot, xRadius: 1, yRadius: 1).fill()
        case .gradient(let index):
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            EditorBackdrop.drawGradient(index, in: rect)
            NSGraphicsContext.restoreGraphicsState()
            outlined = true
        case .picture(let picture):
            guard let image = picture.image else { return }
            let size = min(image.size.width, image.size.height)
            let crop = CGRect(x: (image.size.width - size) / 2, y: (image.size.height - size) / 2, width: size, height: size)
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            image.draw(in: rect, from: crop, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
            NSGraphicsContext.restoreGraphicsState()
            outlined = true
        case .color(let color):
            if color.alphaComponent == 0 {
                NSGraphicsContext.saveGraphicsState()
                shape.addClip()
                NSColor.white.setFill()
                rect.fill()
                NSColor(white: 0.75, alpha: 1).setFill()
                CGRect(x: rect.minX, y: rect.minY, width: 8, height: 8).fill()
                CGRect(x: rect.midX, y: rect.midY, width: 8, height: 8).fill()
                NSGraphicsContext.restoreGraphicsState()
            } else {
                color.setFill()
                shape.fill()
            }
            outlined = true
        case .picker:
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            for i in 0..<72 {
                let path = NSBezierPath()
                path.move(to: CGPoint(x: rect.midX, y: rect.midY))
                path.appendArc(withCenter: CGPoint(x: rect.midX, y: rect.midY), radius: 10, startAngle: CGFloat(i * 5), endAngle: CGFloat(i * 5 + 7))
                NSColor(calibratedHue: 1 - CGFloat(i) / 72, saturation: 0.63, brightness: 1, alpha: 1).setFill()
                path.fill()
            }
            NSGradient(starting: .white.withAlphaComponent(0.55), ending: .clear)?.draw(in: shape, relativeCenterPosition: .zero)
            NSGraphicsContext.restoreGraphicsState()
        }
        if outlined {
            NSColor.black.withAlphaComponent(0.10).setStroke()
            NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5).stroke()
        }
        if ring {
            let outset: CGFloat = rect.height == 16 ? 2 : 2.25
            let edge = NSBezierPath(roundedRect: rect.insetBy(dx: -outset, dy: -outset), xRadius: radius + outset, yRadius: radius + outset)
            accent.setStroke()
            edge.lineWidth = rect.height == 16 ? 2 : 3
            edge.stroke()
        }
        if isHighlighted {
            NSColor.black.withAlphaComponent(0.13).setFill()
            shape.fill()
        }
    }
}
