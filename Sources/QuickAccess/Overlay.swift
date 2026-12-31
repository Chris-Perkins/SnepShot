import AppKit
import AVFoundation

enum Overlay {
    static var panels: [PreviewCard] = []
    static var hidden = false
    static var last: Media?
    private static var followScreen: Timer?
    static let widths = [150, 180, 210, 240, 270]
    static var sizeIndex: Int {
        let width = prefs.integer(forKey: "popupWidth")
        return widths.indices.min { abs(widths[$0] - width) < abs(widths[$1] - width) } ?? 2
    }
    static var size: NSSize {
        let index = sizeIndex
        return NSSize(width: widths[index], height: 110 + index * 20)
    }

    static func show(_ media: Media, screen: NSScreen? = nil) {
        guard let display = screen ?? NSScreen.pointer else { return }
        last = media
        hidden = false
        panels.first { $0.media.url == media.url }?.remove()
        let card = PreviewCard(media, screen: display)
        panels.insert(card, at: 0)
        layout()
    }

    static func layout() {
        let corner = prefs.string(forKey: "corner") ?? "bottomLeft"
        let top = corner.hasPrefix("top")
        let size = size
        let step = size.height + 10
        let screens = NSScreen.screens
        let active = prefs.bool(forKey: "moveOverlay") ? NSScreen.pointer : nil
        if active != nil, screens.count > 1, !panels.isEmpty, !hidden {
            if followScreen == nil {
                followScreen = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
                    if panels.first?.display != NSScreen.pointer { layout() }
                }
            }
        } else {
            followScreen?.invalidate()
            followScreen = nil
        }
        for card in panels {
            if let active { card.display = active }
            else if !screens.contains(card.display), let replacement = screens.first { card.display = replacement }
        }
        for screen in screens {
            let area = screen.visibleFrame
            let bottom = max(screen.frame.minY + 100, area.minY - 1)
            let left = max(screen.frame.minX + 40, area.minX + 10)
            let right = min(screen.frame.maxX - 40, area.maxX - 10)
            let ceiling = area.maxY - 16
            let capacity = max(1, Int((ceiling - bottom + 10) / step))
            let stack = panels.filter { $0.display == screen }
            for (index, card) in stack.enumerated() {
                guard index < capacity, !hidden else { card.conceal(); continue }
                let offset = CGFloat(min(stack.count, capacity) - index - 1) * step
                let origin = NSPoint(x: corner.hasSuffix("Left") ? left : right - size.width,
                                     y: top ? ceiling - offset - size.height : bottom + offset)
                card.present(in: NSRect(origin: origin, size: size))
            }
        }
    }
    static func toggle() {
        hidden.toggle()
        layout()
    }
    static func closeAll() {
        for card in panels { card.remove() }
        hidden = false
        layout()
    }
    static func restore() {
        if let item = last ?? Media.recent().first, FileManager.default.fileExists(atPath: item.url.path) { show(item) }
        else { Toast.show("No Recent Captures", symbol: "clock") }
    }
}

final class PreviewCard: FileHandleView {
    private(set) var media: Media
    var display: NSScreen
    let panel: HoverPanel
    private let preview = TrayPreview(frame: .zero)
    private let buttons = NSView()
    private let strip: RecordingStrip
    private var thumbnail: Task<Void, Never>?
    private var timeout: Timer?
    private var inside = false
    private var paused = false
    private var delta: CGFloat = 0
    private var draggingWithShift = false
    var recording: Bool { media.video || media.animated }

    init(_ media: Media, screen: NSScreen) {
        self.media = media
        display = screen
        let rect = NSRect(origin: .zero, size: Overlay.size)
        panel = HoverPanel(rect)
        strip = RecordingStrip(frame: NSRect(x: 0, y: 0, width: rect.width, height: 25))
        super.init(frame: rect)
        panel.level = .statusBar
        panel.title = "Quick Access Overlay"
        panel.contentView = self
        wantsLayer = true
        layer?.cornerRadius = 16.5
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor(white: 0.5, alpha: 0.4).cgColor
        preview.frame = bounds
        preview.autoresizingMask = [.width, .height]
        addSubview(preview)
        strip.autoresizingMask = [.width]
        addSubview(strip)
        buttons.frame = bounds
        buttons.autoresizingMask = [.width, .height]
        buttons.alphaValue = 0
        addSubview(buttons)
        installControls()
        item = { [weak self] in self?.media.url }
        clicked = { [weak self] in self?.edit() }
        dropped = { [weak self] in
            guard let self, !self.draggingWithShift, prefs.bool(forKey: "dismissAfterDragging") else { return }
            self.dismiss()
        }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    private func installControls() {
        func corner(_ button: TrayButton, right: Bool = false, top: Bool = false) {
            button.setFrameOrigin(NSPoint(x: right ? bounds.width - 28 : 6, y: top ? bounds.height - 28 : 6))
            button.autoresizingMask = [right ? .minXMargin : .maxXMargin, top ? .minYMargin : .maxYMargin]
            buttons.addSubview(button)
        }
        func center(_ button: TrayButton, y: CGFloat) {
            button.setFrameOrigin(NSPoint(x: bounds.midX - button.frame.width / 2, y: y))
            button.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
            buttons.addSubview(button)
        }
        corner(TrayButton("Close", icon: "xmark", size: 8.5) { [weak self] _ in self?.dismiss() }, top: true)
        corner(TrayButton(recording ? "Quick Look" : "Pin to the Screen", icon: recording ? "eye" : "pin.fill", size: recording ? 14 : 12) { [weak self] _ in
            guard let self else { return }
            if self.recording { self.quickLook() } else { self.pin() }
        }, right: true, top: true)
        corner(TrayButton(recording ? "Open Video Editor…" : "Open Annotation Tool…", icon: recording ? "scissors" : "pencil", size: 11) { [weak self] _ in self?.edit() })
        corner(TrayButton("More Actions", icon: "ellipsis", size: 12) { [weak self] sender in
            self?.showMenu(from: sender)
        }, right: true)
        center(TrayButton("Copy") { [weak self] button in self?.copyMedia(button) }, y: bounds.midY + 5)
        center(TrayButton("Save") { [weak self] _ in self?.save(ask: NSEvent.modifierFlags.contains(.shift)) }, y: bounds.midY - 32)
    }

    func replace(with item: Media) {
        if Overlay.last?.url == media.url { Overlay.last = item }
        media = item
        loadThumbnail()
    }

    private func loadThumbnail() {
        thumbnail?.cancel()
        let item = media
        strip.update(item)
        thumbnail = Task { @MainActor [weak self] in
            guard !Task.isCancelled else { return }
            let image = await item.preview(maxPixel: 1200) ?? NSWorkspace.shared.icon(forFile: item.url.path)
            guard !Task.isCancelled, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            self?.preview.display(cg)
            self?.panel.invalidateShadow()
            guard item.video else { return }
            let duration = try? await AVURLAsset(offline: item.url).load(.duration)
            if !Task.isCancelled { self?.strip.update(item, seconds: duration?.seconds) }
        }
    }

    func present(in frame: NSRect) {
        guard !panel.ignoresMouseEvents else { return }
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        guard !panel.isVisible else { return }
        loadThumbnail()
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            panel.animator().alphaValue = 1
        }
        schedule()
    }
    func conceal() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        hover(false)
        timeout?.invalidate()
        thumbnail?.cancel()
        thumbnail = nil
        preview.clear()
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let target = super.hitTest(point)
        if inside, target is TrayButton { return target }
        return target == nil ? nil : self
    }
    override func mouseEntered(with event: NSEvent) { hover(true) }
    override func mouseExited(with event: NSEvent) { hover(false) }
    func hover(_ over: Bool) {
        guard !panel.ignoresMouseEvents, over != inside else { return }
        inside = over
        preview.hover(over)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            buttons.animator().alphaValue = over ? 1 : 0
            strip.animator().alphaValue = over ? 0 : 1
        }
        schedule()
    }
    func schedule() {
        timeout?.invalidate()
        let seconds = prefs.double(forKey: "popupSeconds")
        guard seconds > 0, !inside, !paused, panel.isVisible, panel.contentView === self else { return }
        timeout = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            guard let self else { return }
            if prefs.bool(forKey: "saveOnTimeout") { self.save(ask: false, automatic: true) }
            else { self.dismiss() }
        }
    }
    @objc func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
        draggingWithShift = NSEvent.modifierFlags.contains(.shift)
        paused = true
        timeout?.invalidate()
    }
    override func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        draggingWithShift = draggingWithShift || NSEvent.modifierFlags.contains(.shift)
        super.draggingSession(session, endedAt: screenPoint, operation: operation)
        paused = false
        schedule()
    }
    func remove() {
        timeout?.invalidate()
        thumbnail?.cancel()
        preview.clear()
        panel.orderOut(nil)
        panel.contentView = nil
        Overlay.panels.removeAll { $0 === self }
    }
    func dismiss() { remove(); Overlay.layout() }

    func copyMedia(_ button: TrayButton, to board: NSPasteboard = .general) {
        guard !panel.ignoresMouseEvents else { return }
        guard media.copy(to: board) else {
            Toast.show("Couldn’t Copy", symbol: "exclamationmark.triangle")
            return
        }
        timeout?.invalidate()
        panel.ignoresMouseEvents = true
        button.title = "Copied"
        button.needsDisplay = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.36
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.55, 0, 0.85, 0.35)
            panel.animator().alphaValue = 0
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                panel.animator().setFrame(panel.frame.offsetBy(dx: 0, dy: -12), display: true)
            }
        } completionHandler: { [weak self] in
            self?.dismiss()
        }
    }

    func save(ask: Bool = false, automatic: Bool = false) {
        paused = true
        timeout?.invalidate()
        let saved = media.save(ask: ask, useDefault: !automatic)
        paused = false
        if saved { dismiss() } else if !automatic { schedule() }
    }
    func edit() { dismiss(); media.edit() }
    func pin() { if let image = media.image { dismiss(); Actions.pin(image) } }

    private func showMenu(from sender: NSView, event: NSEvent? = nil) {
        paused = true
        timeout?.invalidate()
        if let event { NSMenu.popUpContextMenu(context(), with: event, for: self) }
        else { context().popUp(positioning: nil, at: .init(x: 0, y: -3), in: sender) }
        paused = false
        if panel.isVisible { hover(panel.frame.contains(NSEvent.mouseLocation)); schedule() }
    }
    override func rightMouseDown(with event: NSEvent) { showMenu(from: self, event: event) }
    override func swipe(with event: NSEvent) { if event.deltaX != 0 { dismiss() } }
    override func scrollWheel(with event: NSEvent) {
        if event.phase == .began { delta = 0 }
        delta += event.scrollingDeltaX
        if abs(delta) > 65 { dismiss() }
    }
}
