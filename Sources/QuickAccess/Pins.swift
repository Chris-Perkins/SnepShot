import AppKit

private final class PinPanel: HoverPanel {
    override var canBecomeKey: Bool { !ignoresMouseEvents }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if !ignoresMouseEvents, let pin = contentView as? PinView,
           event.modifierFlags.intersection([.command, .shift, .control, .option]) == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "w": pin.dismiss(); return true
            case "l": pin.lock(); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

enum Pins {
    static var active: [PinView] = []
    static var hidden = false
    static func show(_ image: NSImage, at origin: CGPoint? = nil) {
        guard image.size.width > 0, image.size.height > 0, let screen = NSScreen.pointer else { return }
        let visible = screen.visibleFrame.insetBy(dx: 16, dy: 16)
        let scale = min(1, visible.width/image.size.width, visible.height/image.size.height)
        let width = image.size.width*scale, height = image.size.height*scale
        let offset = CGFloat(active.count % 6) * 18
        let point = origin ?? CGPoint(x: visible.midX-width/2+offset, y: visible.midY-height/2-offset)
        let rect = NSRect(x: max(visible.minX, min(point.x, visible.maxX-width)), y: max(visible.minY, min(point.y, visible.maxY-height)), width: width, height: height).integral
        let view = PinView(image, size: rect.size)
        let panel = PinPanel(rect)
        panel.contentView = view
        panel.level = .statusBar
        panel.title = "Pinned Screenshot"
        view.panel = panel
        active.append(view)
        if hidden { toggleVisibility() }
        view.decorate()
        panel.orderFrontRegardless()
        view.hover(true)
    }
    static func toggleVisibility() {
        hidden.toggle()
        for pin in active {
            if hidden { pin.panel.orderOut(nil) }
            else { pin.panel.orderFrontRegardless() }
        }
    }
    static func closeAll() { for pin in active { pin.dismiss() } }
    static func unlock() { for pin in active where pin.panel.ignoresMouseEvents { pin.lock() } }
}

final class PinView: NSView {
    var panel: HoverPanel!
    let image: NSImage
    private var rounded = true
    private var hasDropShadow = true
    private var border = false
    private var handle = FileHandleView()
    private var zoomLabel = NSTextField(labelWithString: "")
    private var start = NSPoint.zero
    private var initial = NSRect.zero
    private var edge: (Bool, Bool)?
    private var hideTimer: Timer?
    private var closeButton: ActionButton!
    private var lockButton: ActionButton!
    private lazy var controls: [NSView] = [handle, zoomLabel, closeButton, lockButton]
    private var scale: CGFloat { bounds.width/image.size.width }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    init(_ image: NSImage, size: NSSize) {
        self.image = image
        super.init(frame: NSRect(origin: .zero, size: size))
        wantsLayer = true
        layer?.masksToBounds = true
        closeButton = ActionButton("xmark", "Close", size: 11) { [weak self] _ in self?.dismiss() }
        lockButton = ActionButton("lock.open.fill", "Lock and click through", size: 11) { [weak self] _ in self?.lock() }
        for button in [closeButton!, lockButton!] {
            button.contentTintColor = .black.withAlphaComponent(0.48)
            button.layer?.cornerRadius = 11
            button.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.75).cgColor
        }
        zoomLabel.wantsLayer = true
        zoomLabel.alignment = .center
        zoomLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        zoomLabel.textColor = .white
        zoomLabel.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.32).cgColor
        zoomLabel.layer?.cornerRadius = 9
        handle.wantsLayer = true
        handle.layer?.cornerRadius = 5
        handle.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.78).cgColor
        handle.toolTip = "Drag to another app"
        let icon = NSImageView(image: symbol("doc.fill", 11))
        icon.contentTintColor = .darkGray
        icon.frame = NSRect(x: 17, y: 4, width: 18, height: 15)
        handle.addSubview(icon)
        for x in [6,39] {
            for y in [7,11,15] {
                let line = CALayer()
                line.frame = CGRect(x: x, y: y, width: 7, height: 1)
                line.backgroundColor = NSColor.gray.withAlphaComponent(0.6).cgColor
                handle.layer?.addSublayer(line)
            }
        }
        handle.item = { [weak self] in
            guard let self else { return nil }
            return try? Media.store(self.image).url
        }
        for view in controls { addSubview(view) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect, .mouseMoved], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        if hit.isDescendant(of: handle) { return handle }
        if hit === zoomLabel { return self }
        return hit
    }
    override func draw(_ dirtyRect: NSRect) {
        image.draw(in: bounds, from: .zero, operation: .copy, fraction: 1)
    }
    override func layout() {
        super.layout()
        closeButton.frame = NSRect(x: 10, y: bounds.height-32, width: 22, height: 22)
        lockButton.frame = NSRect(x: bounds.width-32, y: bounds.height-32, width: 22, height: 22)
        handle.frame = NSRect(x: bounds.midX-26, y: 10, width: 52, height: 23)
        zoomLabel.frame = NSRect(x: bounds.midX-26, y: bounds.height-31, width: 52, height: 19)
        zoomLabel.stringValue = "\(Int(round(scale*100)))%"
        zoomLabel.isHidden = bounds.width < 135
        handle.isHidden = bounds.height < 74
    }
    func decorate() {
        layer?.cornerRadius = rounded ? min(17, min(bounds.width,bounds.height)/4) : 0
        layer?.borderWidth = border ? 0.5 : 0
        layer?.borderColor = NSColor.gray.withAlphaComponent(0.4).cgColor
        panel.hasShadow = hasDropShadow
        panel.invalidateShadow()
    }
    func hover(_ visible: Bool) {
        hideTimer?.invalidate()
        let show = visible && !panel.ignoresMouseEvents
        for view in controls { view.animator().alphaValue = show ? 1 : 0 }
        if show {
            hideTimer = Timer.scheduledTimer(withTimeInterval: 1.8, repeats: false) { [weak self] _ in self?.hover(false) }
        }
    }
    func dismiss() {
        hideTimer?.invalidate()
        panel.orderOut(nil)
        panel.contentView = nil
        Pins.active.removeAll { $0 === self }
    }
    func lock() {
        panel.ignoresMouseEvents.toggle()
        let locked = panel.ignoresMouseEvents
        if locked && panel.isKeyWindow { panel.resignKey() }
        hover(!locked)
        if locked { Toast.show("Unlock from the SnepShot menu", symbol: "lock.fill") }
    }
    override func mouseEntered(with event: NSEvent) { hover(true) }
    override func mouseMoved(with event: NSEvent) { hover(true) }
    override func mouseExited(with event: NSEvent) { hover(false) }
    override func mouseDown(with event: NSEvent) {
        panel.makeKey()
        panel.makeFirstResponder(self)
        if event.clickCount == 2 { annotate(); return }
        start = panel.convertPoint(toScreen: event.locationInWindow)
        initial = panel.frame
        let p = convert(event.locationInWindow, from: nil)
        edge = (min(p.x, bounds.width-p.x) < 18 && min(p.y, bounds.height-p.y) < 18) ? (p.x < bounds.midX, p.y < bounds.midY) : nil
    }
    override func mouseDragged(with event: NSEvent) {
        let p = panel.convertPoint(toScreen: event.locationInWindow)
        let dx = p.x-start.x, dy = p.y-start.y
        if let (left, bottom) = edge {
            let width = initial.width + (left ? -dx : dx)
            let height = initial.height + (bottom ? -dy : dy)
            let size = image.size
            let projected = (width*size.width + height*size.height) / (size.width*size.width + size.height*size.height)
            let k = min(6, max(48/size.width, projected))
            let w = image.size.width*k, h = image.size.height*k
            panel.setFrame(NSRect(x: left ? initial.maxX-w : initial.minX, y: bottom ? initial.maxY-h : initial.minY, width: w, height: h).integral, display: true)
        } else {
            panel.setFrameOrigin(NSPoint(x: initial.minX+dx, y: initial.minY+dy))
        }
        hover(true)
    }
    private func zoom(_ new: CGFloat) {
        let k = min(6, max(48/image.size.width, new))
        let w = k*image.size.width, h = k*image.size.height
        panel.setFrame(NSRect(x: panel.frame.midX-w/2, y: panel.frame.midY-h/2, width: w, height: h).integral, display: true)
        hover(true)
    }
    override func magnify(with event: NSEvent) { zoom(scale*(1+event.magnification)) }
    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.shift) { panel.alphaValue = max(0.1,min(1,panel.alphaValue+event.scrollingDeltaY*0.01)) }
        else { zoom(scale*exp(event.scrollingDeltaY*0.008)) }
    }
    private func annotate() { ImageEditor.open(image); dismiss() }
    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.intersection([.option, .control]).isEmpty else { return super.keyDown(with: event) }
        let delta: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        var p = panel.frame.origin
        switch event.keyCode {
        case 53, 51: dismiss(); return
        case 123: p.x -= delta
        case 124: p.x += delta
        case 125: p.y -= delta
        case 126: p.y += delta
        case 24: zoom(scale*1.1); return
        case 27: zoom(scale/1.1); return
        case 29: zoom(1); return
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "l": lock()
            case "a", "e": annotate()
            case "c": Actions.copy(image)
            case "s": Actions.saveAs(image)
            case "w": dismiss()
            default: super.keyDown(with: event)
            }
            return
        }
        panel.setFrameOrigin(p)
    }
    @objc func copy(_ sender: Any?) { Actions.copy(image) }
    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        menu.addItem(CommandItem("Close", key: "w") { self.dismiss() })
        menu.addItem(CommandItem("Open Annotation Tool…", key: "e") { self.annotate() })
        menu.addItem(CommandItem("Copy to Clipboard", key: "c") { Actions.copy(self.image) })
        menu.addItem(CommandItem("Extract Text") { Actions.recognize(self.image) })
        menu.addItem(CommandItem("Save As…", key: "s") { Actions.saveAs(self.image) })
        menu.addItem(.separator())
        menu.addItem(CommandItem("Lock", key: "l") { self.lock() })
        menu.addItem(.sectionHeader(title: "Zoom"))
        for i in [50,100,200] {
            menu.addItem(CommandItem("\(i)%", checked: Int(round(scale*100)) == i) { self.zoom(CGFloat(i)/100) })
        }
        menu.addItem(.sectionHeader(title: "Opacity"))
        for i in [20,50,100] {
            menu.addItem(CommandItem("\(i)%", checked: Int(round(panel.alphaValue*100)) == i) { self.panel.alphaValue = CGFloat(i)/100 })
        }
        menu.addItem(.separator())
        menu.addItem(CommandItem("Shadow", checked: hasDropShadow) { self.hasDropShadow.toggle(); self.decorate() })
        menu.addItem(CommandItem("Rounded Corners", checked: rounded) { self.rounded.toggle(); self.decorate() })
        menu.addItem(CommandItem("Border", checked: border) { self.border.toggle(); self.decorate() })
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}
