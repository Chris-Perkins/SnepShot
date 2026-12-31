import AppKit

final class EditorPalette: NSView {
    private static let presets: [(String, Int)] = [
        ("Black", 0x000000), ("Red", 0xf63642), ("Orange", 0xff8d00),
        ("Yellow", 0xffe100), ("Green", 0x41d756), ("Teal", 0x2bcec2),
        ("Blue", 0x007aff), ("Purple", 0x8e52ff), ("Pink", 0xff2d66), ("White", 0xffffff)
    ]

    private var monitor: Any?
    private var tracking: NSTrackingArea?
    private var selected: Int?
    private var hovered: Int? { didSet { needsDisplay = true } }
    private var choose: ((NSColor?) -> Void)?
    override var isFlipped: Bool { true }

    private static func color(_ index: Int) -> NSColor? {
        guard presets.indices.contains(index) else { return nil }
        if index == 1 { return EditorStyle(.rectangle).color }
        let rgb = presets[index].1
        return NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    private func row(_ i: Int) -> CGRect {
        CGRect(x: 9, y: i == 10 ? 357 : 9 + 34 * i, width: 34, height: 34)
    }

    func show(from sender: EditorButton, color: NSColor, action: @escaping (NSColor?) -> Void) {
        guard let parent = sender.window?.contentView else { return }
        if superview != nil { dismiss(); return }
        let anchor = sender.convert(sender.bounds, to: parent)
        frame = CGRect(x: anchor.midX - 26, y: parent.bounds.height - 451, width: 52, height: 400)
        selected = Self.presets.indices.first { Self.color($0) == color } ?? 10
        hovered = nil
        choose = action
        setAccessibilityRole(.group)
        setAccessibilityLabel("Color")
        for i in 0...10 {
            let button = NSButton(frame: row(i))
            button.tag = i
            button.title = ""
            button.isBordered = false
            button.isTransparent = true
            button.target = self
            button.action = #selector(clicked(_:))
            button.setAccessibilityLabel(i == 10 ? "Custom Color…" : Self.presets[i].0)
            button.setAccessibilityValue(selected == i)
            addSubview(button)
        }
        parent.addSubview(self)
        needsDisplay = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]) { [weak self, weak sender] event in
            guard let self else { return event }
            if event.window != self.window { self.dismiss(); return event }
            if event.type == .keyDown {
                if event.modifierFlags.contains(.command) { self.dismiss(); return event }
                switch event.keyCode {
                case 53: self.dismiss()
                case 125, 126:
                    self.hovered = ((self.hovered ?? self.selected ?? 0) + (event.keyCode == 125 ? 1 : 10)) % 11
                case 36, 49, 76: self.accept(self.hovered ?? self.selected ?? 0)
                default: self.dismiss(); return event
                }
                return nil
            }
            if !self.bounds.contains(self.convert(event.locationInWindow, from: nil)) {
                self.dismiss()
                if let sender, sender.bounds.contains(sender.convert(event.locationInWindow, from: nil)) { return nil }
            }
            return event
        }
    }

    func dismiss() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        choose = nil
        subviews.forEach { $0.removeFromSuperview() }
        removeFromSuperview()
    }

    @objc private func clicked(_ sender: NSButton) {
        accept(sender.tag)
    }

    private func accept(_ i: Int) {
        let action = choose
        dismiss()
        action?(Self.color(i))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let next = NSTrackingArea(rect: bounds, options: [.activeInKeyWindow, .mouseEnteredAndExited, .mouseMoved, .inVisibleRect], owner: self)
        addTrackingArea(next)
        tracking = next
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        hovered = (0...10).first { row($0).contains(point) }
    }

    override func mouseExited(with event: NSEvent) { hovered = nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: editorDark ? 0.21 : 0.96, alpha: 1).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 15, yRadius: 15).fill()
        NSColor.separatorColor.setFill()
        CGRect(x: 22, y: 352.5, width: 8, height: 1).fill()
        for index in 0...10 {
            let area = row(index)
            let color = Self.color(index)
            if index == selected || index == hovered {
                let ring = NSBezierPath(ovalIn: area.insetBy(dx: 1.5, dy: 1.5))
                (color ?? NSColor.controlAccentColor).blended(withFraction: 0.22, of: .black)?.withAlphaComponent(index == selected ? 0.30 : 0.14).setStroke()
                ring.lineWidth = 3
                ring.stroke()
            }
            let swatch = NSBezierPath(ovalIn: area.insetBy(dx: 5, dy: 5))
            if let color {
                color.setFill()
                swatch.fill()
            } else if let cg = NSGraphicsContext.current?.cgContext {
                cg.saveGState()
                swatch.addClip()
                for n in 0..<180 {
                    let angle = CGFloat(n) / 180 * 2 * .pi
                    cg.setStrokeColor(NSColor(calibratedHue: CGFloat(n) / 180, saturation: 1, brightness: 1, alpha: 1).cgColor)
                    cg.setLineWidth(1)
                    cg.move(to: CGPoint(x: area.midX, y: area.midY))
                    cg.addLine(to: CGPoint(x: area.midX + cos(angle) * 13, y: area.midY - sin(angle) * 13))
                    cg.strokePath()
                }
                NSGradient(starting: .white, ending: NSColor.white.withAlphaComponent(0))?.draw(in: swatch, relativeCenterPosition: .zero)
                cg.restoreGState()
            }
            let edge = NSBezierPath(ovalIn: area.insetBy(dx: 5.5, dy: 5.5))
            NSColor.black.withAlphaComponent(0.18).setStroke()
            edge.lineWidth = 1
            edge.stroke()
        }
    }
}
