import AppKit

final class CaptureCanvas: NSView {
    private weak var picker: CaptureSelection?
    private let display: NSScreen
    private let frozen: CGImage?
    private let blue = NSColor(srgbRed: 0.12, green: 0.53, blue: 1, alpha: 1)
    private let graphite = NSColor(white: 0.10, alpha: 0.93)

    static let camera: NSCursor = {
        let image = NSImage(size: CGSize(width: 30, height: 30), flipped: false) { _ in
            NSColor.white.setFill()
            NSBezierPath(roundedRect: CGRect(x: 1, y: 4, width: 28, height: 21), xRadius: 5, yRadius: 5).fill()
            NSColor.black.setFill()
            NSBezierPath(roundedRect: CGRect(x: 2.5, y: 5.5, width: 25, height: 18), xRadius: 4, yRadius: 4).fill()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: CGRect(x: 9, y: 8.5, width: 12, height: 12)).fill()
            NSColor.black.setFill()
            NSBezierPath(ovalIn: CGRect(x: 11, y: 10.5, width: 8, height: 8)).fill()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: CGRect(x: 5, y: 18, width: 3, height: 3)).fill()
            return true
        }
        return NSCursor(image: image, hotSpot: CGPoint(x: 15, y: 15))
    }()

    init(picker: CaptureSelection, display: NSScreen) {
        self.picker = picker
        self.display = display
        frozen = picker.frames[display.captureID]
        super.init(frame: CGRect(origin: .zero, size: display.frame.size))
    }

    required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let picker, let context = NSGraphicsContext.current?.cgContext else { return }
        let frame = display.frame
        context.translateBy(x: -frame.minX, y: -frame.minY)
        if let frozen {
            context.draw(frozen, in: frame)
        } else {
            context.clear(frame)
            context.setFillColor(NSColor.black.withAlphaComponent(0.01).cgColor)
            context.fill(frame)
        }
        let rect = picker.selection
        if !rect.isEmpty {
            context.setFillColor(NSColor.black.withAlphaComponent(picker.windowMode ? 0.24 : 0.40).cgColor)
            context.addRects([frame, rect])
            context.fillPath(using: .evenOdd)
            if picker.windowMode {
                blue.withAlphaComponent(0.22).setFill()
                NSBezierPath(rect: rect).fill()
            }
            let edge = NSBezierPath(rect: rect.insetBy(dx: -0.5, dy: -0.5))
            NSColor.black.withAlphaComponent(0.58).setStroke()
            edge.lineWidth = 2
            edge.stroke()
            (picker.windowMode ? blue : NSColor.white).setStroke()
            edge.lineWidth = picker.windowMode ? 2 : 1
            edge.stroke()
            if picker.editing {
                drawHandles(rect)
                if !picker.controls.isNull { drawControls(picker.controls) }
            }
        }

        guard picker.screen == display else { return }
        let p = picker.pointer
        let caption: String
        if rect.isEmpty {
            caption = "\(Int(p.x - frame.minX)), \(Int(frame.maxY - p.y))"
        } else {
            caption = "\(Int(rect.width)) × \(Int(rect.height))"
        }
        if picker.windowMode {
            let title = picker.target?.owningApplication?.applicationName ?? display.localizedName
            badge("\(title)   \(caption)", at: p, offset: 36)
            guide([("space", "Area"), ("S", picker.shadow ? "Remove shadow" : "Add shadow"), ("esc", "Cancel")], pointer: p)
        } else if picker.editing {
            badge(caption, at: CGPoint(x: rect.midX, y: rect.maxY), offset: 20, centered: true)
        } else {
            if rect.isEmpty {
                drawGuides(p)
                guide([("space", "Window"), ("A", picker.adjustAfterDrag ? "Capture on release" : "Adjust after drag"), ("C", picker.centered ? "From edge" : "From center"), ("esc", "Cancel")], pointer: p)
            }
            if picker.showLens, let image = picker.frames[display.captureID] {
                lens(image, at: p, caption: caption, context: context)
            } else {
                badge(caption, at: p, offset: 24)
            }
        }
    }

    private func drawGuides(_ point: CGPoint) {
        let lines = NSBezierPath()
        let frame = display.frame
        lines.move(to: CGPoint(x: point.x, y: frame.minY))
        lines.line(to: CGPoint(x: point.x, y: frame.maxY))
        lines.move(to: CGPoint(x: frame.minX, y: point.y))
        lines.line(to: CGPoint(x: frame.maxX, y: point.y))
        NSColor.black.withAlphaComponent(0.48).setStroke()
        lines.lineWidth = 1.5
        lines.stroke()
        NSColor.white.withAlphaComponent(0.92).setStroke()
        lines.lineWidth = 0.75
        lines.stroke()
    }

    private func drawHandles(_ rect: CGRect) {
        for handle in CaptureHandle.all {
            let p = handle.point(in: rect)
            let dot = NSBezierPath(ovalIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
            NSColor.white.setFill()
            dot.fill()
            blue.setStroke()
            dot.lineWidth = 1.5
            dot.stroke()
        }
    }

    private func drawControls(_ rect: CGRect) {
        panel(rect, radius: 13)
        let button = rect.insetBy(dx: 6, dy: 6).offsetBy(dx: 36, dy: 0)
        blue.setFill()
        NSBezierPath(roundedRect: CGRect(x: button.minX, y: button.minY, width: button.width - 36, height: button.height), xRadius: 8, yRadius: 8).fill()
        centeredText("✕", at: CGPoint(x: rect.minX + 21, y: rect.midY), size: 14)
        centeredText("Capture   ↩", at: CGPoint(x: rect.minX + 100, y: rect.midY), size: 13)
    }

    private func lens(_ image: CGImage, at p: CGPoint, caption: String, context: CGContext) {
        let frame = display.frame
        let offset: CGFloat = 86
        let center = CGPoint(x: p.x + (p.x + 152 < frame.maxX ? offset : -offset), y: p.y + (p.y - 185 > frame.minY ? -offset : offset))
        let box = CGRect(x: center.x - 60, y: center.y - 60, width: 120, height: 120)
        panel(box, radius: 60)
        context.saveGState()
        context.addEllipse(in: box)
        context.clip()
        let scale = display.backingScaleFactor
        let x = floor((p.x - frame.minX) * scale)
        let y = floor((frame.maxY - p.y) * scale)
        let sample = CGRect(x: x - 7, y: y - 7, width: 15, height: 15)
        let crop = sample.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        if let pixels = image.cropping(to: crop) {
            context.interpolationQuality = .none
            context.draw(pixels, in: CGRect(x: box.minX + (crop.minX - sample.minX) * 8,
                                            y: box.minY + (sample.maxY - crop.maxY) * 8,
                                            width: crop.width * 8, height: crop.height * 8))
        }
        context.setStrokeColor(NSColor.black.withAlphaComponent(0.18).cgColor)
        context.setLineWidth(0.5)
        for i in 1..<15 {
            let d = CGFloat(i) * 8
            context.move(to: CGPoint(x: box.minX + d, y: box.minY))
            context.addLine(to: CGPoint(x: box.minX + d, y: box.maxY))
            context.move(to: CGPoint(x: box.minX, y: box.minY + d))
            context.addLine(to: CGPoint(x: box.maxX, y: box.minY + d))
        }
        context.strokePath()
        context.setFillColor(blue.withAlphaComponent(0.22).cgColor)
        context.fill(CGRect(x: center.x - 4, y: box.minY, width: 8, height: 120))
        context.fill(CGRect(x: box.minX, y: center.y - 4, width: 120, height: 8))
        context.setStrokeColor(NSColor.white.cgColor)
        context.stroke(box.insetBy(dx: 56, dy: 56), width: 3)
        context.setStrokeColor(NSColor.black.cgColor)
        context.stroke(box.insetBy(dx: 56, dy: 56), width: 1)
        context.restoreGState()
        NSColor.white.setStroke()
        let rim = NSBezierPath(ovalIn: box)
        rim.lineWidth = 2.5
        rim.stroke()
        badge(caption, at: center, offset: -79, centered: true)
    }

    private func panel(_ rect: CGRect, radius: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -3)
        shadow.shadowBlurRadius = 12
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.42)
        shadow.set()
        let shape = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        graphite.setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.withAlphaComponent(0.22).setStroke()
        shape.lineWidth = 0.75
        shape.stroke()
    }

    private func badge(_ text: String, at point: CGPoint, offset: CGFloat, centered: Bool = false) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let size = (text as NSString).size(withAttributes: [.font: font])
        let width = ceil(size.width + 20)
        let frame = display.frame.insetBy(dx: 8, dy: 8)
        let x = min(frame.maxX - width, max(frame.minX, point.x + (centered ? 0 : offset + width / 2) - width / 2))
        let y = min(frame.maxY - 26, max(frame.minY, point.y + (centered ? offset : -offset) - 13))
        let rect = CGRect(x: x, y: y, width: width, height: 26).integral
        panel(rect, radius: 8)
        centeredText(text, at: CGPoint(x: rect.midX, y: rect.midY), size: 12, digits: true)
    }

    private func guide(_ entries: [(String, String)], pointer: CGPoint) {
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let measured = entries.map { key, description in
            (ceil((key as NSString).size(withAttributes: [.font: font]).width) + 12,
             ceil((description as NSString).size(withAttributes: [.font: font]).width))
        }
        let width = measured.reduce(CGFloat(8)) { $0 + $1.0 + $1.1 + 24 }
        let frame = display.frame
        let top = pointer.y < frame.minY + 210 && abs(pointer.x - frame.midX) < width / 2 + 180
        let rect = CGRect(x: frame.midX - width / 2, y: top ? frame.maxY - 95 : frame.minY + 44, width: width, height: 42).integral
        panel(rect, radius: 14)
        var x = rect.minX + 13
        for (entry, size) in zip(entries, measured) {
            let key = CGRect(x: x, y: rect.midY - 10, width: size.0, height: 20)
            NSColor.white.withAlphaComponent(0.17).setFill()
            NSBezierPath(roundedRect: key, xRadius: 5, yRadius: 5).fill()
            centeredText(entry.0, at: CGPoint(x: key.midX, y: key.midY), size: 12)
            centeredText(entry.1, at: CGPoint(x: key.maxX + 7 + size.1 / 2, y: rect.midY), size: 12)
            x += size.0 + size.1 + 24
        }
    }

    private func centeredText(_ text: String, at point: CGPoint, size: CGFloat, digits: Bool = false) {
        let font = digits ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium) : NSFont.systemFont(ofSize: size, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let string = text as NSString
        let measured = string.size(withAttributes: attributes)
        string.draw(at: CGPoint(x: round(point.x - measured.width / 2), y: round(point.y - measured.height / 2)), withAttributes: attributes)
    }
}
