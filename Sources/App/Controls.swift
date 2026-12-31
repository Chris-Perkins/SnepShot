import AppKit

func symbol(_ name: String, _ size: CGFloat = 14, weight: NSFont.Weight = .medium) -> NSImage {
    let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage(systemSymbolName: "circle", accessibilityDescription: nil)!
    return icon.withSymbolConfiguration(.init(pointSize: size, weight: weight)) ?? icon
}

extension NSMenuItem {
    func showMenuImage() {
        #if canImport(AppKit, _version: 2700)
        if #available(macOS 27, *), image != nil { preferredImageVisibility = .visible }
        #endif
    }
}

final class CommandItem: NSMenuItem {
    private var perform: () -> Void
    init(_ label: String, _ icon: String? = nil, key: String = "", flags: NSEvent.ModifierFlags = .command, checked: Bool = false, run: @escaping () -> Void) {
        perform = run
        super.init(title: label, action: #selector(invoke), keyEquivalent: key)
        target = self
        if let icon {
            image = symbol(icon, 14, weight: .regular)
            showMenuImage()
        }
        keyEquivalentModifierMask = flags
        state = checked ? .on : .off
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func invoke() { perform() }
}

final class ActionButton: NSButton {
    private var handler: (ActionButton) -> Void
    init(_ icon: String, _ label: String, size: CGFloat = 14, run: @escaping (ActionButton) -> Void) {
        handler = run
        super.init(frame: .zero)
        title = ""
        toolTip = label
        setAccessibilityLabel(label)
        image = symbol(icon, size, weight: .semibold)
        imagePosition = .imageOnly
        isBordered = false
        target = self
        action = #selector(invoke)
        focusRingType = .none
        wantsLayer = true
    }
    @objc private func invoke() { handler(self) }
    required init?(coder: NSCoder) { fatalError() }
}

class HoverPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    init(_ rect: NSRect) {
        super.init(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        animationBehavior = .utilityWindow
        isFloatingPanel = true
        acceptsMouseMovedEvents = true
    }
}

extension NSScreen {
    static var pointer: NSScreen? { screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? main }
}

enum Toast {
    private static var panel: HoverPanel?
    static func show(_ text: String, symbol icon: String) {
        guard let screen = NSScreen.pointer else { return }
        panel?.orderOut(nil)
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.sizeToFit()
        let width = label.frame.width + 66
        let window = HoverPanel(NSRect(x: screen.visibleFrame.midX - width / 2, y: screen.visibleFrame.minY + 68, width: width, height: 42))
        window.level = .statusBar
        window.ignoresMouseEvents = true
        let view = NSVisualEffectView(frame: NSRect(origin: .zero, size: window.frame.size))
        view.material = .hudWindow
        view.appearance = NSAppearance(named: .vibrantDark)
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 21
        view.layer?.masksToBounds = true
        let glyph = NSImageView(image: symbol(icon, 16))
        glyph.frame = NSRect(x: 15, y: 10, width: 22, height: 22)
        glyph.contentTintColor = .white
        view.addSubview(glyph)
        label.textColor = .white
        label.setFrameOrigin(NSPoint(x: 44, y: floor((42-label.frame.height)/2)))
        view.addSubview(label)
        window.contentView = view
        panel = window
        window.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.15) {
            guard window === panel else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                window.animator().alphaValue = 0
            } completionHandler: {
                window.orderOut(nil)
                if panel === window { panel = nil }
            }
        }
    }
}

class FileHandleView: NSView, NSDraggingSource {
    var item: (() -> URL?)?
    var clicked: (() -> Void)?
    var dropped: (() -> Void)?
    private var origin: NSEvent?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { origin = event }
    override func mouseUp(with event: NSEvent) {
        if origin != nil { clicked?() }
        origin = nil
    }
    override func mouseDragged(with event: NSEvent) {
        guard let down = origin, hypot(down.locationInWindow.x-event.locationInWindow.x, down.locationInWindow.y-event.locationInWindow.y) > 3,
              let url = item?() else { return }
        origin = nil
        let drag = NSDraggingItem(pasteboardWriter: url as NSURL)
        let image = NSImage(contentsOf: url) ?? NSWorkspace.shared.icon(forFile: url.path)
        let size = NSSize(width: 136, height: max(24, min(140, 136*image.size.height/max(1,image.size.width))))
        let p = convert(event.locationInWindow, from: nil)
        drag.setDraggingFrame(NSRect(x: p.x-size.width/2, y: p.y-size.height/2, width: size.width, height: size.height), contents: image)
        beginDraggingSession(with: [drag], event: event, source: self)
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        if !operation.isEmpty { dropped?() }
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
}
