import AppKit

final class OneToolbar: NSVisualEffectView, NSTextFieldDelegate {
    private weak var panel: OnePanel?
    private var buttons: [Command: ActionButton] = [:]
    private let width = NSTextField()
    private let height = NSTextField()
    private let hint = NSTextField(labelWithString: "")
    private let title = NSTextField(labelWithString: "")
    private var lock: ActionButton!
    private var submit: ActionButton!
    private var origin = CGPoint.zero

    func configure(_ panel: OnePanel) {
        self.panel = panel
        frame.size = CGSize(width: 568, height: 90)
        material = .hudWindow
        state = .active
        appearance = NSAppearance(named: .vibrantDark)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = 19
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor

        func button(_ name: String, _ tip: String, _ frame: CGRect, _ action: @escaping (ActionButton) -> Void) -> ActionButton {
            let view = ActionButton(name, tip, size: 15, run: action)
            view.frame = frame
            view.contentTintColor = .white
            view.layer?.cornerRadius = 9
            view.layer?.cornerCurve = .continuous
            addSubview(view)
            return view
        }

        _ = button("xmark.circle.fill", "Cancel (Esc)", CGRect(x: 9, y: 46, width: 29, height: 32)) { _ in OnePanel.cancel() }
        for (index, mode) in panel.modes.enumerated() {
            let rect = CGRect(x: 44 + index * 37, y: 46, width: 34, height: 32)
            let item = button(mode.icon, "\(mode.name) (\(index + 1))", rect) { [weak panel] _ in panel?.choose(mode) }
            if mode == .gif {
                item.imagePosition = .noImage
                item.title = "GIF"
                item.font = .systemFont(ofSize: 12, weight: .bold)
            }
            buttons[mode] = item
        }
        _ = button("slider.horizontal.3", "Options", CGRect(x: 386, y: 46, width: 34, height: 32)) { [weak self] sender in
            self?.options(sender)
        }
        submit = button("return", "Capture (Return)", CGRect(x: 431, y: 45, width: 125, height: 34)) { [weak panel] _ in panel?.capture() }
        submit.imagePosition = .imageTrailing
        submit.imageHugsTitle = true
        submit.font = .systemFont(ofSize: 13, weight: .semibold)
        title.frame = CGRect(x: 16, y: 14, width: 155, height: 17)
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        title.textColor = .white
        addSubview(title)
        hint.frame = CGRect(x: 166, y: 14, width: 385, height: 17)
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .white.withAlphaComponent(0.72)
        hint.alignment = .right
        addSubview(hint)
        for field in [width, height] {
            let isWidth = field === width
            field.frame = CGRect(x: isWidth ? 177 : 269, y: 11, width: 60, height: 23)
            field.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            field.alignment = .center
            field.bezelStyle = .roundedBezel
            field.delegate = self
            field.focusRingType = .none
            field.toolTip = isWidth ? "Width in points" : "Height in points"
            field.setAccessibilityLabel(field.toolTip)
            addSubview(field)
        }
        width.nextKeyView = height
        height.nextKeyView = width
        lock = button("lock.open", "Lock aspect ratio", CGRect(x: 238, y: 10, width: 30, height: 25)) { [weak self, weak panel] _ in
            guard let panel else { return }
            panel.makeFirstResponder(panel.canvas)
            let canvas = panel.canvas
            canvas.ratio = canvas.ratio == nil ? canvas.area.width / canvas.area.height : nil
            self?.refresh()
        }
    }

    func refresh() {
        guard let panel else { return }
        let accent: NSColor = panel.recording ? .systemRed : .systemBlue
        for (mode, item) in buttons {
            item.layer?.backgroundColor = mode == panel.mode ? accent.cgColor : nil
            item.setAccessibilitySelected(mode == panel.mode)
        }
        let action: String
        switch panel.mode {
        case .window: action = "Select"
        case .timer: action = "Start \(prefs.integer(forKey: "delay"))s"
        case .record, .gif: action = "Record"
        case .scrolling: action = "Start"
        case .ocr: action = "Copy Text"
        case .capturePin: action = "Pin"
        default: action = "Capture"
        }
        submit.title = action + "  "
        submit.setAccessibilityLabel(action)
        submit.toolTip = action + " (Return)"
        submit.layer?.backgroundColor = accent.cgColor
        title.stringValue = panel.mode.name
        for view in [width, height, lock!] as [NSView] { view.isHidden = !panel.selectsArea }
        let locked = panel.canvas.ratio != nil
        lock.image = symbol(locked ? "lock.fill" : "lock.open", 12)
        lock.contentTintColor = locked ? .systemBlue : .white
        lock.toolTip = locked ? "Unlock aspect ratio" : "Lock aspect ratio"
        lock.setAccessibilityLabel(lock.toolTip)
        hint.stringValue = panel.selectsArea ? "↑↓←→ Move   ⌘ + arrows Resize" :
            (panel.mode == .window ? "Press Return to choose a window" : "Press Return to capture this display")
    }

    func updateSize() {
        guard let area = panel?.canvas.area else { return }
        width.integerValue = Int(area.width)
        height.integerValue = Int(area.height)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let canvas = panel?.canvas, let field = obj.object as? NSTextField else { return }
        guard let value = Int(field.stringValue), value > 0 else { return updateSize() }
        let rect = canvas.area
        canvas.resize(rect, field === width ? CGFloat(value) : rect.width, field === height ? CGFloat(value) : rect.height, field === width, canvas.ratio)
    }

    private func options(_ sender: NSButton) {
        guard let panel else { return }
        panel.makeFirstResponder(panel.canvas)
        let menu = NSMenu()
        let entries = panel.recording ?
            [("Show Mouse Cursor", "showCursorOnRecordings"), ("Highlight Clicks", "highlightClicks"), ("Show Keystrokes", "showKeystrokes")] :
            [("Hide Desktop Icons", "hideIcons"), ("Include Mouse Cursor", "includeCursor"), ("Include Window Shadow", "shadow")]
        for (name, key) in entries {
            menu.addItem(CommandItem(name, checked: prefs.bool(forKey: key)) { prefs.set(!prefs.bool(forKey: key), forKey: key) })
        }
        menu.addItem(.separator())
        if panel.selectsArea {
            menu.addItem(CommandItem("Fit Display", "arrow.up.left.and.arrow.down.right") { [weak panel] in
                guard let panel else { return }
                panel.canvas.ratio = nil
                panel.canvas.area = panel.canvas.bounds
                panel.captureBar.refresh()
            })
        }
        let timer = NSMenu()
        for seconds in [3, 5, 10, 30] {
            timer.addItem(CommandItem("\(seconds) seconds", checked: prefs.integer(forKey: "delay") == seconds) { [weak panel] in
                prefs.set(seconds, forKey: "delay")
                panel?.choose(.timer)
            })
        }
        menu.addItem(withTitle: "Self-Timer", action: nil, keyEquivalent: "").submenu = timer
        menu.popUp(positioning: nil, at: CGPoint(x: 0, y: sender.bounds.maxY + 6), in: sender)
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func mouseDown(with event: NSEvent) {
        origin = CGPoint(x: event.locationInWindow.x - frame.minX, y: event.locationInWindow.y - frame.minY)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let bounds = superview?.bounds else { return }
        setFrameOrigin(CGPoint(x: min(bounds.width - frame.width, max(0, event.locationInWindow.x - origin.x)),
                               y: min(bounds.height - frame.height, max(0, event.locationInWindow.y - origin.y))))
    }
}
