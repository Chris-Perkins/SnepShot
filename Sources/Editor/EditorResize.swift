import AppKit

final class EditorResize: NSObject, NSTextFieldDelegate {
    private let popover = NSPopover()
    private let width = NSTextField()
    private let height = NSTextField()
    private let lock = NSButton(frame: CGRect(x: 189, y: 120, width: 18, height: 24))
    private let units = NSPopUpButton(frame: .zero, pullsDown: false)
    private let flatten = NSButton(checkboxWithTitle: "Flatten Annotations", target: nil, action: nil)
    private let resize = NSButton(title: "Resize", target: nil, action: nil)
    private weak var canvas: EditorCanvas?
    private var original = CGSize.zero
    private var proposed = CGSize.zero
    private var aspect: CGFloat = 1
    private var locked = true
    private var percent: Bool { units.indexOfSelectedItem == 1 }

    override init() {
        super.init()
        let controller = NSViewController()
        let view = ResizeContent(frame: CGRect(x: 0, y: 0, width: 350, height: 185))
        controller.view = view
        popover.contentViewController = controller
        popover.behavior = .transient
        for (field, name, y) in [(width, "Width", 138), (height, "Height", 105)] {
            let label = NSTextField(labelWithString: name + ":")
            label.alignment = .right
            label.frame = CGRect(x: 12, y: y + 2, width: 59, height: 17)
            view.addSubview(label)
            field.frame = CGRect(x: 77, y: y, width: 100, height: 21)
            field.alignment = .center
            field.focusRingType = .none
            field.isBezeled = false
            field.isBordered = false
            field.drawsBackground = true
            field.backgroundColor = .quaternaryLabelColor
            field.wantsLayer = true
            field.layer?.cornerRadius = 5
            field.layer?.masksToBounds = true
            field.delegate = self
            field.target = self
            field.action = #selector(apply)
            field.setAccessibilityLabel(name)
            view.addSubview(field)
        }
        width.nextKeyView = height
        lock.isBordered = false
        lock.imagePosition = .imageOnly
        lock.target = self
        lock.action = #selector(toggleLock)
        view.addSubview(lock)
        units.addItems(withTitles: ["pixels", "percent"])
        units.frame = units.frame(forAlignmentRect: CGRect(x: 222, y: 119.5, width: 116, height: 24))
        units.target = self
        units.action = #selector(changeUnits)
        units.setAccessibilityLabel("Units")
        view.addSubview(units)
        flatten.sizeToFit()
        flatten.setFrameOrigin(CGPoint(x: 75 - flatten.alignmentRectInsets.left, y: 81 - flatten.frame.height / 2))
        view.addSubview(flatten)
        let warning = NSTextField(labelWithString: "(Can't be undone)")
        warning.textColor = NSColor.labelColor.withAlphaComponent(0.48)
        warning.frame = CGRect(x: 222, y: 72, width: 120, height: 17)
        view.addSubview(warning)
        let cancel = NSButton(title: "Cancel", target: popover, action: #selector(NSPopover.performClose(_:)))
        cancel.keyEquivalent = "\u{1b}"
        cancel.frame = cancel.frame(forAlignmentRect: CGRect(x: 194, y: 14, width: 66, height: 24))
        view.addSubview(cancel)
        resize.target = self
        resize.action = #selector(apply)
        resize.keyEquivalent = "\r"
        resize.frame = resize.frame(forAlignmentRect: CGRect(x: 272, y: 14, width: 64, height: 24))
        view.addSubview(resize)
    }

    func show(from button: EditorButton, canvas: EditorCanvas) {
        let frame = canvas.cropSelection ?? canvas.document.frame
        guard frame.width > 0, frame.height > 0 else { NSSound.beep(); return }
        self.canvas = canvas
        aspect = frame.width / frame.height
        let scale = canvas.source.scale
        let pixels = frame.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
        let w = canvas.document.outputWidth ?? pixels.width
        let h = canvas.document.outputHeight ?? pixels.height
        original = CGSize(width: max(1, w), height: max(1, h))
        proposed = original
        locked = true
        flatten.state = .off
        units.selectItem(at: 0)
        displayDimensions()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .maxY)
        width.selectText(nil)
    }

    @objc private func changeUnits() {
        displayDimensions()
        width.selectText(nil)
    }

    @objc private func toggleLock() {
        locked.toggle()
        if locked { proposed.height = max(1, (proposed.width / aspect).rounded()) }
        displayDimensions()
    }

    @objc private func displayDimensions() {
        lock.toolTip = locked ? "Unlock aspect ratio" : "Lock aspect ratio"
        lock.image = NSImage(systemSymbolName: locked ? "lock.fill" : "lock.open.fill", accessibilityDescription: lock.toolTip)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .regular))
        width.stringValue = display(proposed.width, relativeTo: original.width)
        height.stringValue = locked && percent ? width.stringValue : display(proposed.height, relativeTo: original.height)
        resize.isEnabled = true
    }

    private func display(_ value: CGFloat, relativeTo base: CGFloat) -> String {
        if !percent { return String(Int(value)) }
        return Double(100 * value / base).formatted(.number.grouping(.never).precision(.fractionLength(0...3)))
    }

    private func pixels(_ field: NSTextField, relativeTo base: CGFloat) -> CGFloat? {
        let text = field.stringValue.replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: ".")
        guard let value = Double(text), value > 0, percent || value == value.rounded() else { return nil }
        let result = percent ? (CGFloat(value) * base / 100).rounded() : CGFloat(value)
        return (1...65536).contains(result) ? result : nil
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        resize.isEnabled = false
        if locked {
            if field === width {
                guard let w = pixels(width, relativeTo: original.width) else { return }
                height.stringValue = percent ? width.stringValue : display(max(1, (w / aspect).rounded()), relativeTo: original.height)
            } else {
                guard let h = pixels(height, relativeTo: original.height) else { return }
                width.stringValue = percent ? height.stringValue : display(max(1, (h * aspect).rounded()), relativeTo: original.width)
            }
        }
        guard let w = pixels(width, relativeTo: original.width), let h = pixels(height, relativeTo: original.height) else { return }
        proposed = CGSize(width: w, height: h)
        resize.isEnabled = true
    }

    @objc private func apply() {
        guard resize.isEnabled, let canvas,
              canvas.resizeImage(width: proposed.width, height: proposed.height, flatten: flatten.state == .on) else {
            NSSound.beep()
            return
        }
        popover.close()
    }
}

private final class ResizeContent: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.set()
        CGRect(x: 0, y: 49.5, width: bounds.width, height: 1).fill()
        let bracket = NSBezierPath()
        bracket.move(to: CGPoint(x: 184, y: 116.5))
        bracket.curve(to: CGPoint(x: 189, y: 120.5), controlPoint1: CGPoint(x: 187, y: 116.5), controlPoint2: CGPoint(x: 189, y: 117.5))
        bracket.line(to: CGPoint(x: 189, y: 143.5))
        bracket.curve(to: CGPoint(x: 184, y: 147.5), controlPoint1: CGPoint(x: 189, y: 146.5), controlPoint2: CGPoint(x: 187, y: 147.5))
        bracket.lineCapStyle = .round
        bracket.stroke()
    }
}
