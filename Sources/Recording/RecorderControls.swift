import AppKit
import AVFoundation

private final class RecordingPanel: NSPanel {
    var setup = false
    override var canBecomeKey: Bool { setup }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: Recorder.shared.cancel()
        case 36, 76: Recorder.shared.start()
        default: super.keyDown(with: event)
        }
    }
}

private final class RecordingButton: NSButton {
    private let background: NSColor
    private let actionBlock: (NSButton) -> Void
    private var tracking: NSTrackingArea?

    init(_ title: String, symbol: String?, tip: String, width: CGFloat, tint: NSColor, background: NSColor,
         action: @escaping (NSButton) -> Void) {
        self.background = background
        actionBlock = action
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 32))
        setButtonType(.momentaryChange)
        isBordered = false
        focusRingType = .none
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = background.cgColor
        toolTip = tip
        setAccessibilityLabel(tip)
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: tint
        ])
        if let symbol {
            let config = NSImage.SymbolConfiguration(pointSize: title.isEmpty ? 15 : 12, weight: .semibold)
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config)
            imagePosition = title.isEmpty ? .imageOnly : .imageLeading
            imageHugsTitle = true
            contentTintColor = tint
        }
        self.target = self
        self.action = #selector(clicked)
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = background.blended(withFraction: 0.14, of: .white)?.cgColor
    }
    override func mouseExited(with event: NSEvent) { layer?.backgroundColor = background.cgColor }
    @objc private func clicked() { actionBlock(self) }
}

private final class RecordingHandle: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.withAlphaComponent(0.45).setFill()
        for x in [2, 7] {
            for y in [2, 7, 12] { NSBezierPath(ovalIn: NSRect(x: x, y: y, width: 2, height: 2)).fill() }
        }
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}

private final class RecordingBorder: NSView {
    var selection = CGRect.zero
    var count = 0 { didSet { needsDisplay = true } }
    var phase = Recorder.Phase.setup { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.clear(dirtyRect)
        let setup = phase == .setup || phase == .authorizing || phase == .countdown
        if setup {
            let mask = NSBezierPath(rect: bounds)
            mask.appendRect(selection)
            mask.windingRule = .evenOdd
            NSColor.black.withAlphaComponent(0.35).setFill()
            mask.fill()
        }
        let outline = NSBezierPath(rect: selection.insetBy(dx: -1, dy: -1))
        outline.lineWidth = 2
        let color: NSColor = setup ? .white : (phase == .paused ? .systemYellow : .systemRed)
        color.withAlphaComponent(0.94).setStroke()
        outline.stroke()
        if phase == .countdown && count > 0 {
            let center = CGPoint(x: min(max(54, selection.midX), bounds.width - 54),
                                 y: min(max(54, selection.midY), bounds.height - 54))
            let circle = CGRect(x: center.x - 54, y: center.y - 54, width: 108, height: 108)
            NSColor.black.withAlphaComponent(0.82).setFill()
            NSBezierPath(ovalIn: circle).fill()
            let title = String(count) as NSString
            let style: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 58, weight: .semibold), .foregroundColor: NSColor.white
            ]
            let size = title.size(withAttributes: style)
            title.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), withAttributes: style)
        } else if setup {
            let label = "\(Int(selection.width)) × \(Int(selection.height))" as NSString
            let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
            let size = label.size(withAttributes: style)
            let box = NSRect(x: min(max(8, selection.midX - (size.width + 16) / 2), bounds.width - size.width - 24),
                             y: min(bounds.height - 36, selection.maxY + 9), width: size.width + 16, height: 25)
            NSColor.black.withAlphaComponent(0.74).setFill()
            NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
            label.draw(at: NSPoint(x: box.minX + 8, y: box.midY - size.height / 2), withAttributes: style)
        }
    }
}

final class RecorderControls {
    let rect: CGRect
    let screen: NSScreen
    private(set) var options: RecorderOptions
    let bar: NSPanel
    private let border = RecordingBorder()
    private let region: NSPanel
    private let hud = NSVisualEffectView()
    private let timerLabel = NSTextField(labelWithString: "")
    private let progressLabel = NSTextField(labelWithString: "")
    private var shortcutPanel: NSPanel?
    private var shortcutMonitor: Any?
    private var shortcutHide: Timer?
    private var x: CGFloat = 0
    private let red = NSColor(srgbRed: 0.92, green: 0.19, blue: 0.25, alpha: 1)
    private let selected = NSColor(white: 1, alpha: 0.18)
    private var confirming = false
    private var current = Recorder.Phase.setup
    private var seconds: TimeInterval = 0
    private var cameraPanel: NSPanel?
    private var camera: RecorderCamera? { cameraPanel?.contentView as? RecorderCamera }
    var includedWindowIDs: [Int] {
        [options.shortcuts ? shortcutPanel?.windowNumber : nil, cameraPanel?.windowNumber].compactMap { $0 }
    }

    private static func panel(_ frame: CGRect, interactive: Bool) -> NSPanel {
        let panel = RecordingPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = !interactive
        panel.isMovableByWindowBackground = interactive
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = interactive
        panel.appearance = NSAppearance(named: .darkAqua)
        return panel
    }

    init(rect: CGRect, screen: NSScreen, gif: Bool) {
        self.rect = rect
        self.screen = screen
        options = RecorderOptions(gif: gif, rect: rect, backingScale: screen.backingScaleFactor)
        bar = Self.panel(.zero, interactive: true)
        region = Self.panel(screen.frame, interactive: false)
        border.frame = CGRect(origin: .zero, size: screen.frame.size)
        border.selection = rect.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        region.contentView = border
        region.orderFrontRegardless()
        hud.material = .hudWindow
        hud.state = .active
        hud.blendingMode = .behindWindow
        hud.wantsLayer = true
        hud.layer?.cornerRadius = 14
        hud.layer?.cornerCurve = .continuous
        hud.layer?.borderWidth = 1
        hud.layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
        hud.layer?.masksToBounds = true
        bar.contentView = hud
        timerLabel.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        timerLabel.alignment = .center
        progressLabel.font = .systemFont(ofSize: 13, weight: .medium)
        progressLabel.alignment = .center
    }

    func refreshOptions(gif: Bool? = nil) {
        options = RecorderOptions(gif: gif ?? options.gif, rect: rect, backingScale: screen.backingScaleFactor)
    }

    func render(_ phase: Recorder.Phase, elapsed: TimeInterval) {
        if phase == .setup { refreshOptions() }
        if current != phase { confirming = false }
        current = phase
        seconds = elapsed
        border.phase = phase
        if phase == .exporting { region.orderOut(nil) }
        if phase != .recording { stopShortcuts() }
        if [.setup, .paused, .exporting].contains(phase) { camera?.stop() }
        if phase == .exporting { cameraPanel?.orderOut(nil) }
        (bar as? RecordingPanel)?.setup = phase == .setup || phase == .countdown
        if phase == .starting { bar.resignKey() }
        hud.subviews.forEach { $0.removeFromSuperview() }
        x = 10
        let drag = RecordingHandle()
        drag.toolTip = "Drag to move"
        drag.frame = NSRect(x: x, y: 16, width: 12, height: 16)
        hud.addSubview(drag)
        x += 19
        switch phase {
        case .setup:
            setup()
        case .paused, .recording:
            if confirming {
                discardPrompt()
            } else {
                let paused = phase == .paused
                updateTime(seconds)
                timerLabel.textColor = paused ? .systemYellow : .white
                place(timerLabel, width: 78)
                separator()
                button(symbol: paused ? "play.fill" : "pause.fill", tip: paused ? "Resume" : "Pause") { _ in Recorder.shared.togglePause() }
                button("Stop", symbol: "stop.fill", tip: "Stop and save", width: 74, fill: red) { _ in Recorder.shared.stop() }
                separator()
                button(symbol: "trash", tip: "Discard recording") { [weak self] _ in self?.confirm(true) }
            }
            if phase == .recording { startShortcuts() }
        case .idle: return
        case .exporting where confirming:
            discardPrompt()
        default:
            let message: String
            switch phase {
            case .authorizing: message = "Preparing…"
            case .countdown: message = "Starting soon…"
            case .starting: message = "Starting…"
            case .pausing: message = "Pausing…"
            case .exporting: message = options.gif ? "Creating GIF…" : "Saving video…"
            default: message = "Finishing…"
            }
            report(message, width: 145)
            if [.authorizing, .countdown].contains(phase) {
                button(symbol: "xmark", tip: "Cancel") { _ in Recorder.shared.stop() }
            } else if phase == .exporting && options.gif {
                button(symbol: "xmark", tip: "Cancel export") { [weak self] _ in self?.confirm(true) }
            }
        }
        let visible = screen.visibleFrame.insetBy(dx: 10, dy: 10)
        let width = x + 7
        let previous = bar.frame
        let centered = bar.isVisible ? previous.midX : rect.midX
        var bottom = bar.isVisible ? previous.minY : rect.minY - 60
        if bottom < visible.minY { bottom = rect.maxY + 12 }
        if bottom > visible.maxY - 48 { bottom = rect.minY + 16 }
        let frame = NSRect(x: min(max(visible.minX, centered - width / 2), visible.maxX - width).rounded(),
                           y: min(max(visible.minY, bottom), visible.maxY - 48).rounded(), width: width, height: 48)
        bar.setFrame(frame, display: true)
        if phase == .setup || phase == .countdown { bar.makeKeyAndOrderFront(nil) }
        else { bar.orderFrontRegardless() }
    }

    private func setup() {
        button("Video", width: 56, fill: options.gif ? .clear : selected) { [weak self] _ in
            self?.refreshOptions(gif: false)
            self?.refresh()
        }
        button("GIF", width: 44, fill: options.gif ? selected : .clear) { [weak self] _ in
            self?.refreshOptions(gif: true)
            self?.refresh()
        }
        separator()
        if !options.gif {
            toggle("recorder.microphone", options.microphone, "mic.fill", "mic.slash", "Microphone")
            toggle("recorder.systemAudio", options.audio, "speaker.wave.2.fill", "speaker.slash", "System audio")
        }
        let cameraEnabled = cameraPanel != nil
        button(symbol: cameraEnabled ? "video.fill" : "video.slash", tip: cameraEnabled ? "Camera on" : "Camera off",
               tint: cameraEnabled ? .white : NSColor(white: 0.68, alpha: 1), fill: cameraEnabled ? selected : .clear) { [weak self] _ in
            self?.toggleCamera()
        }
        toggle("showCursorOnRecordings", options.cursor, "cursorarrow", "cursorarrow", "Mouse pointer")
        button(symbol: "slider.horizontal.3", tip: "Recording options") { [weak self] button in self?.menu(button) }
        separator()
        let size = options.size
        let tip = "Start recording at \(Int(size.width)) × \(Int(size.height)), \(options.fps) fps (Return)"
        button("Record", symbol: "circle.fill", tip: tip, width: 90, fill: red) { _ in Recorder.shared.start() }
        button(symbol: "xmark", tip: "Cancel (Escape)") { _ in Recorder.shared.cancel() }
    }

    private func toggle(_ key: String, _ on: Bool, _ active: String, _ inactive: String, _ label: String) {
        button(symbol: on ? active : inactive, tip: "\(label) \(on ? "on" : "off")",
               tint: on ? .white : NSColor(white: 0.68, alpha: 1), fill: on ? selected : .clear) { [weak self] _ in
            UserDefaults.standard.set(!on, forKey: key)
            self?.refresh()
        }
    }

    private func menu(_ sender: NSButton) {
        let menu = NSMenu()
        let defaults = UserDefaults.standard
        func submenu(_ name: String) -> NSMenu {
            let item = menu.addItem(withTitle: name, action: nil, keyEquivalent: "")
            let child = NSMenu()
            item.submenu = child
            return child
        }
        func add(_ menu: NSMenu, _ title: String, _ checked: Bool, _ key: String, _ value: Any?) {
            menu.addItem(CommandItem(title, checked: checked) {
                defaults.set(value, forKey: key)
            })
        }
        let rates = submenu("Frame Rate")
        for fps in options.gif ? [5, 10, 12, 15, 20, 24, 30] : [15, 24, 25, 30, 60] {
            add(rates, "\(fps) fps", options.fps == fps, options.fpsKey, fps)
        }
        let delay = submenu("Countdown")
        for n in [0, 3, 5, 10] {
            add(delay, n == 0 ? "Off" : "\(n) seconds", options.countdown == n, "recorder.countdown", n)
        }
        if !options.gif {
            let inputs = submenu("Microphone")
            add(inputs, "System Default", options.microphoneID == nil, "recorder.microphoneID", nil)
            let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified)
            for device in discovery.devices {
                add(inputs, device.localizedName, options.microphoneID == device.uniqueID, "recorder.microphoneID", device.uniqueID)
            }
        }
        menu.addItem(.separator())
        let standard = defaults.bool(forKey: "recorder.standardResolution")
        add(menu, "Record at 1×", standard, "recorder.standardResolution", !standard)
        add(menu, "Highlight Mouse Clicks", options.clicks, "highlightClicks", !options.clicks)
        add(menu, "Show Keyboard Shortcuts", options.shortcuts, "showKeystrokes", !options.shortcuts)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -8), in: sender)
        refresh()
    }

    private func button(_ title: String = "", symbol: String? = nil, tip: String? = nil, width: CGFloat = 34,
                        tint: NSColor = .white, fill: NSColor = .clear, action: @escaping (NSButton) -> Void) {
        let button = RecordingButton(title, symbol: symbol, tip: tip ?? title, width: width, tint: tint, background: fill, action: action)
        button.setFrameOrigin(NSPoint(x: x, y: 8))
        hud.addSubview(button)
        x += width + 3
    }

    private func separator() {
        let line = NSBox(frame: NSRect(x: x + 4, y: 13, width: 1, height: 22))
        line.boxType = .separator
        hud.addSubview(line)
        x += 12
    }

    private func place(_ label: NSTextField, width: CGFloat) {
        label.frame = NSRect(x: x, y: 14, width: width, height: 19)
        hud.addSubview(label)
        x += width + 3
    }

    private func report(_ text: String, width: CGFloat) {
        progressLabel.stringValue = text
        place(progressLabel, width: width)
    }

    private func discardPrompt() {
        report("Discard recording?", width: 142)
        button("Keep", width: 54, fill: selected) { [weak self] _ in self?.confirm(false) }
        button("Discard", width: 72, fill: red) { _ in Recorder.shared.cancel() }
    }

    private func confirm(_ show: Bool) {
        confirming = show
        refresh()
    }

    private func refresh() { render(current, elapsed: seconds) }

    func updateTime(_ elapsed: TimeInterval) {
        seconds = elapsed
        let n = Int(elapsed)
        timerLabel.stringValue = String(format: "%02d:%02d:%02d", n / 3600, n / 60 % 60, n % 60)
    }

    func progress(_ percent: Double) {
        guard !confirming else { return }
        progressLabel.stringValue = "Creating GIF… \(Int(percent * 100))%"
    }

    func countdown(_ value: Int) { border.count = value }

    private func toggleCamera() {
        if cameraPanel == nil {
            let shortest = min(rect.width, rect.height)
            let width = min(200, max(60, shortest * 0.24), shortest * 0.6).rounded()
            let inset = min(24, shortest * 0.06)
            let frame = CGRect(x: rect.maxX - width - inset, y: rect.minY + inset, width: width, height: width)
            let panel = Self.panel(frame, interactive: true)
            panel.isMovableByWindowBackground = false
            panel.hasShadow = false
            panel.contentView = RecorderCamera(frame: CGRect(origin: .zero, size: frame.size), region: rect)
            panel.orderFrontRegardless()
            cameraPanel = panel
        } else {
            camera?.stop()
            cameraPanel?.orderOut(nil)
            cameraPanel = nil
        }
        refresh()
    }

    func dismiss() {
        camera?.stop()
        cameraPanel?.orderOut(nil)
        stopShortcuts()
        shortcutPanel?.orderOut(nil)
        bar.orderOut(nil)
        region.orderOut(nil)
    }
}

private extension RecorderControls {
    func preparePanel() -> NSPanel {
        let width = min(202, rect.width)
        let frame = CGRect(x: rect.midX - width / 2, y: rect.minY + max(0, min(26, rect.height - 56)), width: width, height: 56)
        let panel = Self.panel(frame, interactive: false)
        let label = NSTextField(labelWithString: "")
        label.frame = NSRect(x: 0, y: 7, width: width, height: 42)
        label.alignment = .center
        label.font = .systemFont(ofSize: 25, weight: .medium)
        label.textColor = .white
        label.wantsLayer = true
        label.layer?.cornerRadius = 10
        label.layer?.masksToBounds = true
        label.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.78).cgColor
        label.isHidden = true
        panel.contentView?.addSubview(label)
        panel.orderFrontRegardless()
        return panel
    }

    func startShortcuts() {
        guard options.shortcuts, let panel = shortcutPanel, shortcutMonitor == nil,
              let label = panel.contentView?.subviews.first as? NSTextField else { return }
        shortcutMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, !event.isARepeat else { return }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard flags.contains(.command), flags.intersection([.option, .control]).isEmpty else { return }
            let names: [UInt16: String] = [36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋",
                                          123: "←", 124: "→", 125: "↓", 126: "↑"]
            guard let key = names[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased(), !key.isEmpty else { return }
            var text = ""
            if flags.contains(.shift) { text += "⇧" }
            if flags.contains(.command) { text += "⌘" }
            label.stringValue = text + key
            label.isHidden = false
            self.shortcutHide?.invalidate()
            self.shortcutHide = Timer.scheduledTimer(withTimeInterval: 1.1, repeats: false) { _ in label.isHidden = true }
        }
    }

    func stopShortcuts() {
        if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor) }
        shortcutMonitor = nil
        shortcutHide?.invalidate()
        shortcutHide = nil
        shortcutPanel?.contentView?.subviews.first?.isHidden = true
    }
}

extension RecorderControls {
    @MainActor func prepareOverlays() async throws {
        try await camera?.start()
        try Task.checkCancellation()
        guard options.shortcuts else { return }
        guard CGPreflightListenEventAccess() || CGRequestListenEventAccess() else {
            throw RecorderError("Enable Input Monitoring for SnepShot in System Settings → Privacy & Security, or turn off Show Keyboard Shortcuts.")
        }
        if shortcutPanel == nil { shortcutPanel = preparePanel() }
    }
}
