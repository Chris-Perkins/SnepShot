import AppKit
import UniformTypeIdentifiers

extension NSView {
    var editorDark: Bool { effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}

final class EditorBar: NSView {
    var isHeader = false

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: editorDark ? 0.176 : 0.946, alpha: 1).setFill()
        bounds.fill()
        for case let button as EditorButton in subviews where !button.isHidden {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowBlurRadius = 23
            shadow.shadowOffset = CGSize(width: 0, height: -2)
            let ink: NSColor = button.active ? .systemBlue : .black
            shadow.shadowColor = ink.withAlphaComponent(button.active ? 0.24 : 0.11)
            shadow.set()
            NSColor(white: editorDark ? 0.27 : 1, alpha: 1).setFill()
            NSBezierPath(roundedRect: button.frame, xRadius: 13, yRadius: 13).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        NSColor(white: editorDark ? 0.105 : 0.86, alpha: 1).setFill()
        CGRect(x: 0, y: isHeader ? 0.5 : bounds.height - 1.5, width: bounds.width, height: 1).fill()
        (editorDark ? NSColor.textBackgroundColor : NSColor.white).setFill()
        CGRect(x: 0, y: isHeader ? 0 : bounds.height - 0.5, width: bounds.width, height: 0.5).fill()
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 && isHeader {
            window?.performZoom(self)
        } else {
            window?.performDrag(with: event)
        }
    }
}

final class EditorItem: NSMenuItem {
    let invoke: () -> Void

    init(_ title: String, checked: Bool = false, command: @escaping () -> Void) {
        invoke = command
        super.init(title: title, action: #selector(choose), keyEquivalent: "")
        target = self
        state = checked ? .on : .off
    }

    required init(coder: NSCoder) { fatalError() }
    @objc private func choose() { invoke() }
}

final class EditorToolStrip: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: editorDark ? 0.245 : 0.89, alpha: 1).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        NSColor(white: editorDark ? 0.32 : 0.8, alpha: 1).setFill()
        let current = subviews.compactMap { $0 as? EditorButton }.first(where: { $0.active })?.glyph
        for i in 1..<12 where current != i && current != i - 1 {
            CGRect(x: 36 * i - 1, y: 5, width: 1, height: 14).fill()
        }
    }
}

class EditorButton: NSButton {
    var symbol: String? { didSet { needsDisplay = true } }
    var caption: String? { didSet { needsDisplay = true } }
    var markColor: NSColor? { didSet { needsDisplay = true } }
    var pointSize: CGFloat = 12
    var isTool = false
    var glyph: Int?
    var sample: ((NSRect, NSColor) -> Void)? { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    func describe(_ name: String, value: String? = nil) {
        toolTip = name
        setAccessibilityLabel(name)
        setAccessibilityValue(value)
    }
    var active = false { didSet { needsDisplay = true; superview?.needsDisplay = true } }
    var disclosure = false
    var invoke: ((EditorButton) -> Void)?
    var secondary: ((EditorButton) -> Void)?
    var preset: Int?
    private var area: NSTrackingArea?
    private var hovered = false { didSet { needsDisplay = true } }

    init(_ icon: String? = nil, _ tip: String, width: CGFloat = 36, caption: String? = nil, disclosure: Bool = false) {
        self.symbol = icon
        self.caption = caption
        self.disclosure = disclosure
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: 26))
        title = ""
        toolTip = tip
        setAccessibilityLabel(tip)
        isBordered = false
        setButtonType(.momentaryChange)
        focusRingType = .none
        target = self
        action = #selector(pressed)
    }

    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { invoke?(self) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func position(in parent: NSView, x: CGFloat, y: CGFloat = 13) {
        setFrameOrigin(CGPoint(x: x, y: y))
        parent.addSubview(self)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let next = NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self)
        addTrackingArea(next)
        area = next
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func rightMouseDown(with event: NSEvent) {
        if let secondary { secondary(self) } else { super.rightMouseDown(with: event) }
    }

    func popUp(_ menu: NSMenu) {
        menu.popUp(positioning: nil, at: CGPoint(x: 0, y: bounds.maxY + 6), in: self)
    }

    func showOptions(_ menu: NSMenu, inset: CGFloat = 10) {
        menu.popUp(positioning: nil, at: CGPoint(x: -inset, y: 3), in: self)
    }

    override func draw(_ dirtyRect: NSRect) {
        let blue = NSColor(srgbRed: 0, green: 0.478, blue: 1, alpha: 1)
        let ink: NSColor = active ? .white : NSColor(white: editorDark ? 0.95 : isTool ? 0.102 : 0.145, alpha: 1)
        let area = bounds
        let r: CGFloat = preset == nil ? area.height / 2 : 7
        let pill = NSBezierPath(roundedRect: area, xRadius: r, yRadius: r)
        if let preset {
            EditorBackdrop.gradient(preset)?.draw(in: pill, angle: -45)
            let edge = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6)
            edge.lineWidth = active ? 2 : 1
            (active ? NSColor.white : NSColor.black.withAlphaComponent(0.09)).setStroke()
            edge.stroke()
        } else if active || hovered || !isTool {
            let idle = NSColor(white: editorDark ? (hovered ? 0.36 : 0.27) : (hovered ? 1 : 0.99), alpha: 1)
            (active ? blue : idle).setFill()
            pill.fill()
        }
        if isHighlighted {
            NSColor.black.withAlphaComponent(0.13).setFill()
            pill.fill()
        }
        let middle = CGPoint(x: area.midX - (disclosure ? (area.width == 70 ? 11 : 5) : 0), y: area.midY)
        if let glyph {
            EditorGlyphs.draw(glyph, in: bounds, color: ink)
        } else if let sample {
            sample(area.offsetBy(dx: middle.x - area.midX, dy: 0), ink)
        } else if let caption {
            let tone = area.width == 70 && !editorDark ? NSColor(white: 0.30, alpha: 1) : ink
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: pointSize, weight: active ? .medium : .regular), .foregroundColor: tone]
            let measure = (caption as NSString).size(withAttributes: attrs)
            (caption as NSString).draw(at: CGPoint(x: middle.x - measure.width / 2, y: middle.y - measure.height / 2), withAttributes: attrs)
        } else if let color = markColor {
            let circle = NSBezierPath(ovalIn: CGRect(x: middle.x - 7.5, y: middle.y - 7.5, width: 15, height: 15))
            color.setFill()
            circle.fill()
            let edge = NSBezierPath(ovalIn: circle.bounds.insetBy(dx: 0.5, dy: 0.5))
            NSColor.black.withAlphaComponent(0.18).setStroke()
            edge.lineWidth = 1
            edge.stroke()
        } else if let symbol, !EditorActionGlyphs.draw(symbol, in: area, color: ink) {
            drawSymbol(symbol, center: middle, size: pointSize, color: ink)
        }
        if disclosure {
            let arrow = NSBezierPath()
            let x = area.maxX - (area.width == 70 || area.width > 100 ? 12.5 : 8.5), y = area.midY
            arrow.move(to: CGPoint(x: x - 3, y: y - 1.5))
            arrow.line(to: CGPoint(x: x, y: y + 1.5))
            arrow.line(to: CGPoint(x: x + 3, y: y - 1.5))
            arrow.lineCapStyle = .round
            arrow.lineJoinStyle = .round
            arrow.lineWidth = 1.35
            NSColor(white: editorDark ? 0.65 : 0.74, alpha: 1).setStroke()
            arrow.stroke()
        }
    }

    private func drawSymbol(_ name: String, center: CGPoint, size: CGFloat, color: NSColor) {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .bold).applying(.init(paletteColors: [color]))
        guard let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
        let frame = CGRect(x: center.x - icon.size.width / 2, y: center.y - icon.size.height / 2, width: icon.size.width, height: icon.size.height)
        icon.draw(in: frame, from: .zero, operation: .sourceOver, fraction: isEnabled ? 1 : 0.45, respectFlipped: true, hints: nil)
    }
}

final class EditorDrag: NSView, NSDraggingSource {
    var render: (() -> NSImage?)?
    private var stagingDirectory: URL?

    override func draw(_ dirtyRect: NSRect) {
        let dark = editorDark
        let radius = bounds.height / 2
        NSColor(white: dark ? 0.13 : 0.863, alpha: 1).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        NSColor(white: dark ? 0.33 : 1, alpha: 1).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5).fill()
        NSColor(white: dark ? 0.27 : 0.992, alpha: 1).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: radius - 1.5, yRadius: radius - 1.5).fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor(white: dark ? 0.93 : 0.294, alpha: 1)]
        let text = "Drag Me" as NSString
        let size = text.size(withAttributes: attrs)
        text.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2 + 1), withAttributes: attrs)
        NSColor(white: dark ? 0.55 : 0.784, alpha: 1).setFill()
        for x in [bounds.minX + 14.5, bounds.maxX - 21.5] {
            for y in [bounds.midY - 4, bounds.midY, bounds.midY + 4] {
                CGRect(x: x, y: y - 0.5, width: 7, height: 1).fill()
            }
        }
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDown(with event: NSEvent) {
        guard let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), next.type == .leftMouseDragged else { return }
        mouseDragged(with: next)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let image = render?(), let rep = image.representations.first as? NSBitmapImageRep,
              let data = rep.representation(using: .png, properties: [:]) else { return }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SnepShot-\(UUID().uuidString)")
        let url = directory.appendingPathComponent("SnepShot.png")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url)
            stagingDirectory = directory
        } catch {
            try? FileManager.default.removeItem(at: directory)
            NSSound.beep()
            return
        }
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let point = convert(event.locationInWindow, from: nil)
        let scale = min(1, 180 / max(image.size.width, image.size.height))
        let width = image.size.width * scale, height = image.size.height * scale
        item.setDraggingFrame(CGRect(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height), contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        guard let directory = stagingDirectory else { return }
        stagingDirectory = nil
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + (operation.isEmpty ? 0 : 300)) {
            try? FileManager.default.removeItem(at: directory)
        }
    }
}
