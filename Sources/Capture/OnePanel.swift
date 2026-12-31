import AppKit

final class OnePanel: HoverPanel {
    typealias Callback = (Command, CGRect?, NSScreen?) -> Void
    private static var current: OnePanel?
    private let callback: Callback
    private let display: NSScreen
    let canvas = OneSelection()
    let captureBar = OneToolbar()
    let modes: [Command] = [.area, .window, .full, .timer, .scrolling, .ocr, .capturePin, .record, .gif]
    var mode = Command.area
    var selectsArea: Bool { mode != .window && mode != .full }
    var recording: Bool { mode == .record || mode == .gif }

    static func show(_ callback: @escaping Callback) {
        cancel()
        guard let screen = NSScreen.pointer else { return }
        let panel = OnePanel(screen, callback)
        current = panel
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(panel.canvas)
    }

    static func cancel() {
        guard let panel = current else { return }
        NotificationCenter.default.removeObserver(panel)
        panel.orderOut(nil)
        current = nil
        NSCursor.arrow.set()
    }

    private init(_ display: NSScreen, _ callback: @escaping Callback) {
        self.callback = callback
        self.display = display
        super.init(display.frame)
        level = .init(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        hasShadow = false
        animationBehavior = .none
        collectionBehavior.insert(.stationary)
        setFrame(display.frame, display: false)
        canvas.frame = CGRect(origin: .zero, size: display.frame.size)
        contentView = canvas
        canvas.addSubview(captureBar)
        captureBar.configure(self)
        let visible = convertFromScreen(display.visibleFrame)
        captureBar.setFrameOrigin(CGPoint(x: floor(visible.midX - captureBar.frame.width / 2), y: visible.minY + 24))
        if let last = prefs.string(forKey: "lastRect").map(NSRectFromString), !last.isEmpty, display.frame.contains(last) {
            canvas.area = convertFromScreen(last)
        } else {
            let width = floor(visible.width * 0.60)
            let height = floor(visible.height * 0.55)
            canvas.area = CGRect(x: floor(visible.midX - width / 2), y: floor(visible.midY - height / 2) + 30, width: width, height: height)
        }
        choose(.area)
        NotificationCenter.default.addObserver(self, selector: #selector(cancelOperation(_:)), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func cancelOperation(_ sender: Any?) { Self.cancel() }

    func choose(_ command: Command) {
        makeFirstResponder(canvas)
        mode = command
        captureBar.refresh()
        canvas.refresh()
    }

    func capture() {
        guard Self.current === self else { return }
        makeFirstResponder(canvas)
        let rect = selectsArea ? convertToScreen(canvas.area) : nil
        Self.cancel()
        if mode == .full { callback(mode, display.frame, display) }
        else { callback(mode, rect, selectsArea ? display : nil) }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            if event.keyCode == 53 { return Self.cancel() }
            if !(firstResponder is NSTextView), event.modifierFlags.intersection([.control, .option]).isEmpty {
                if event.modifierFlags.contains(.command) && !(123...126).contains(event.keyCode) { return super.sendEvent(event) }
                switch event.keyCode {
                case 36, 76: return capture()
                case 49: return choose(mode == .window ? .area : .window)
                case 123...126 where selectsArea: return canvas.nudge(event)
                default:
                    if let n = Int(event.charactersIgnoringModifiers ?? ""), (1...modes.count).contains(n) {
                        return choose(modes[n - 1])
                    }
                }
            }
        }
        super.sendEvent(event)
    }
}

final class OneSelection: NSView {
    private var panel: OnePanel? { window as? OnePanel }
    private var start = CGPoint.zero
    private var original = CGRect.zero
    private var handle: CaptureHandle?
    private var moving = false
    var ratio: CGFloat?
    var area = CGRect.zero { didSet { refresh() } }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func refresh() {
        needsDisplay = true
        panel?.captureBar.updateSize()
        window?.invalidateCursorRects(for: self)
    }

    private func hitBox(_ handle: CaptureHandle) -> CGRect {
        let p = handle.point(in: area)
        return CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)
    }

    override func resetCursorRects() {
        guard let panel, panel.selectsArea else { return }
        addCursorRect(bounds, cursor: .crosshair)
        addCursorRect(area, cursor: .openHand)
        for handle in CaptureHandle.all {
            addCursorRect(hitBox(handle), cursor: .frameResize(position: handle.position, directions: .all))
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let panel, let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(dirtyRect)
        NSColor.black.withAlphaComponent(0.01).setFill()
        bounds.fill()
        guard panel.selectsArea else { return }
        let mask = NSBezierPath(rect: bounds)
        mask.appendRect(area)
        mask.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.40).setFill()
        mask.fill()
        let edge = NSBezierPath(rect: area.insetBy(dx: -0.5, dy: -0.5))
        edge.lineWidth = 2
        NSColor.black.withAlphaComponent(0.6).setStroke()
        edge.stroke()
        edge.lineWidth = 1
        NSColor.white.setStroke()
        edge.stroke()
        for handle in CaptureHandle.all {
            let dot = NSBezierPath(ovalIn: hitBox(handle).insetBy(dx: 3, dy: 3))
            NSColor.white.setFill()
            dot.fill()
            (panel.recording ? NSColor.systemRed : NSColor.systemBlue).setStroke()
            dot.lineWidth = 1.5
            dot.stroke()
        }
    }

    override func rightMouseDown(with event: NSEvent) { OnePanel.cancel() }
    override func mouseDown(with event: NSEvent) {
        guard let panel else { return }
        guard panel.selectsArea else { return panel.capture() }
        panel.makeFirstResponder(self)
        start = event.locationInWindow
        original = area
        handle = CaptureHandle.all.first { hitBox($0).contains(start) }
        moving = handle == nil && area.contains(start)
        if moving && event.clickCount > 1 { return panel.capture() }
        if moving { NSCursor.closedHand.set() }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = event.locationInWindow
        let dx = (point.x - start.x).rounded()
        let dy = (point.y - start.y).rounded()
        if moving {
            move(original, dx, dy)
            return
        }
        let lock = ratio ?? (event.modifierFlags.contains(.shift) ? (handle == nil ? 1 : original.width / original.height) : nil)
        if let handle {
            let w = max(1, original.width + dx * CGFloat(handle.x))
            let h = max(1, original.height + dy * CGFloat(handle.y))
            let byWidth = handle.y == 0 || (handle.x != 0 && abs(dx) >= abs(dy) * (lock ?? 1))
            resize(original, w, h, byWidth, lock, handle.x, handle.y)
        } else {
            let anchor = CGRect(origin: CGPoint(x: start.x.rounded(), y: start.y.rounded()), size: .zero)
            resize(anchor, abs(dx), abs(dy), abs(dx) >= abs(dy) * (lock ?? 1), lock, dx < 0 ? -1 : 1, dy < 0 ? -1 : 1)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if moving { NSCursor.openHand.set() }
        moving = false
    }

    func nudge(_ event: NSEvent) {
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        let dx: CGFloat = event.keyCode == 123 ? -step : event.keyCode == 124 ? step : 0
        let dy: CGFloat = event.keyCode == 125 ? -step : event.keyCode == 126 ? step : 0
        if event.modifierFlags.contains(.command) {
            resize(area, area.width + dx, area.height + dy, dx != 0, ratio)
        } else {
            move(area, dx, dy)
        }
    }

    private func move(_ rect: CGRect, _ dx: CGFloat, _ dy: CGFloat) {
        area = rect.offsetBy(dx: min(bounds.maxX - rect.maxX, max(-rect.minX, dx)),
                             dy: min(bounds.maxY - rect.maxY, max(-rect.minY, dy)))
    }

    func resize(_ rect: CGRect, _ width: CGFloat, _ height: CGFloat, _ byWidth: Bool, _ lock: CGFloat?, _ x: Int = 1, _ y: Int = -1) {
        var w = min(bounds.width, max(1, width))
        var h = min(bounds.height, max(1, height))
        if let lock {
            w = min(bounds.width, bounds.height * lock, byWidth ? w : h * lock)
            h = max(1, (w / lock).rounded())
            w = max(1, w.rounded())
        }
        let left = x < 0 ? rect.maxX - w : x > 0 ? rect.minX : round(rect.midX - w / 2)
        let bottom = y < 0 ? rect.maxY - h : y > 0 ? rect.minY : round(rect.midY - h / 2)
        area = CGRect(x: max(0, min(bounds.width - w, left)), y: max(0, min(bounds.height - h, bottom)), width: w, height: h)
    }
}
