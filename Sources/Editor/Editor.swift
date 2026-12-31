import AppKit
import UniformTypeIdentifiers

private final class EditorHost: NSWindow {
    var shortcut: ((NSEvent) -> Bool)?
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command), shortcut?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

final class ImageEditor: NSObject, NSWindowDelegate {
    private static var active: [ImageEditor] = []
    private static var cascade = CGPoint.zero

    static func open(_ image: NSImage, imported: Bool = false, project: EditorDocument? = nil) {
        guard image.size.width > 0 && image.size.height > 0 else { NSSound.beep(); return }
        let editor = ImageEditor(image, imported: imported)
        if let project {
            editor.canvas.restore(project)
        } else if !imported {
            editor.sidebar.applyDefaultPreset()
        }
        editor.savedDocument = editor.canvas.document
        active.append(editor)
        editor.show()
    }

    private let imported: Bool
    private let window: EditorHost
    private let canvas: EditorCanvas
    private let viewport = NSScrollView()
    private let sidebar: EditorBackground
    private let sidebarScroll = NSScrollView()
    private let header = EditorBar()
    private let footer = EditorBar()
    private let strip = EditorToolStrip()
    private let crop = EditorButton("crop", "Crop & Resize (K)")
    private let addImage = EditorButton("photo.badge.plus.fill", "Add Screenshot (I)")
    private let background = EditorButton("photo.artframe", "Background (B)")
    private let color = EditorButton(nil, "Color", width: 40, disclosure: true)
    private let style = EditorButton(nil, "Thickness", width: 40, disclosure: true)
    private let options = EditorButton(nil, "Style", width: 40, disclosure: true)
    private let strength = EditorStrength(frame: CGRect(x: 718, y: 13, width: 100, height: 26))
    private let lock = EditorButton("lock.fill", "Lock canvas")
    private lazy var cropBar = EditorCropBar(header: header, footer: footer, canvas: canvas)
    private let finish: EditorButton
    private let zoom = EditorButton(nil, "Zoom", width: 70, caption: "100%", disclosure: true)
    private let project = EditorButton("doc.badge.plus", "Save Editable Project (⌘J)")
    private let pin = EditorButton("pin.fill", "Pin to Screen (⌘P)")
    private let copy = EditorButton("square.on.square.fill", "Copy and Close (⌘C) • Copy (⇧⌘C)")
    private let done = EditorButton("checkmark", "Done • Return to Quick Access (⌘Return)")
    private let dragControl = EditorDrag(frame: CGRect(x: 0, y: 9.5, width: 116, height: 32))
    private let resizePopover = EditorResize()
    private let swatches = EditorPalette()
    private var savedDocument: EditorDocument?
    private var priorFrame: CGRect?
    private let customColor = NSColorWell()
    private var buttons: [(EditorButton, EditorTool, Bool)] = []

    private init(_ image: NSImage, imported: Bool) {
        self.imported = imported
        self.canvas = EditorCanvas(image)
        self.sidebar = EditorBackground(canvas)
        self.finish = EditorButton(nil, imported ? "Save As (⌘S)" : "Done (⌘Return)", width: imported ? 77 : 60, caption: imported ? "Save as…" : "Done")
        let available = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1200, height: 800)
        let width = min(max(990, image.size.width + 150), max(990, available.width - 36))
        let height = min(max(500, image.size.height + 203), max(500, available.height - 36))
        let frame = CGRect(x: 0, y: 0, width: width, height: height)
        self.window = EditorHost(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.title = "SnepShot"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = .textBackgroundColor
        window.minSize = CGSize(width: 990, height: 500)
        window.isMovableByWindowBackground = false
        window.acceptsMouseMovedEvents = true
        window.delegate = self
        window.shortcut = { [weak self] event in self?.shortcut(event) ?? false }
        canvas.onShortcut = window.shortcut
        canvas.onChange = { [weak self] in self?.refresh() }
        canvas.onChooseImage = { [weak self] in self?.showAddMenu() }
        sidebar.heightChanged = { [weak self] in self?.layout() }
        sidebar.hide = { [weak self] in self?.toggleBackground() }
        viewport.hasVerticalScroller = true
        viewport.hasHorizontalScroller = true
        viewport.scrollerStyle = .overlay
        viewport.autohidesScrollers = true
        viewport.borderType = .noBorder
        viewport.backgroundColor = .textBackgroundColor
        viewport.documentView = canvas
        sidebarScroll.documentView = sidebar
        sidebarScroll.hasVerticalScroller = true
        sidebarScroll.scrollerStyle = .overlay
        sidebarScroll.autohidesScrollers = true
        sidebarScroll.isHidden = true
        header.isHeader = true
        guard let root = window.contentView else { return }
        for view in [viewport, sidebarScroll, header, footer] as [NSView] { root.addSubview(view) }
        configureHeader()
        configureFooter()
        layout()
        refresh()
    }

    private func show() {
        window.center()
        if Self.active.count > 1 {
            Self.cascade = window.cascadeTopLeft(from: Self.cascade)
        } else {
            Self.cascade = CGPoint(x: window.frame.minX + 22, y: window.frame.maxY - 22)
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
        layout()
    }

    private var hasPendingChanges: Bool {
        canvas.document != savedDocument || (canvas.cropSelection.map { $0 != canvas.document.canvasBounds } ?? false)
    }

    private func savePrompt() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Do you want to save the changes you made to the screenshot?"
        alert.informativeText = "Your changes will be lost if you don’t save it."
        alert.addButton(withTitle: "Save")
        let discard = alert.addButton(withTitle: "Don’t Save")
        discard.keyEquivalent = "d"
        discard.keyEquivalentModifierMask = .command
        let cancel = alert.addButton(withTitle: "Cancel")
        cancel.keyEquivalent = "\u{1b}"
        return alert
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard window.attachedSheet == nil else { return false }
        canvas.finishText(true)
        guard hasPendingChanges else { return true }
        savePrompt().beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            switch response {
            case .alertFirstButtonReturn: self.saveAs()
            case .alertSecondButtonReturn: self.window.close()
            default: self.window.makeFirstResponder(self.canvas)
            }
        }
        return false
    }

    static func confirmTermination() -> Bool {
        for editor in active {
            guard editor.window.attachedSheet == nil else { return false }
            editor.canvas.finishText(true)
            guard editor.hasPendingChanges else { continue }
            editor.window.makeKeyAndOrderFront(nil)
            switch editor.savePrompt().runModal() {
            case .alertFirstButtonReturn:
                guard let image = editor.render(), Actions.saveAs(image) else { return false }
                editor.savedDocument = editor.canvas.document
            case .alertSecondButtonReturn: continue
            default: return false
            }
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        swatches.dismiss()
        cropBar.dismiss()
        customColor.deactivate()
        sidebar.rememberBackground()
        Self.active.removeAll { $0 === self }
    }

    func windowDidResize(_ notification: Notification) { swatches.dismiss(); cropBar.dismiss(); layout() }

    func windowDidResignKey(_ notification: Notification) { swatches.dismiss(); cropBar.dismiss() }

    private func configureHeader() {
        for (n, type) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
            window.standardWindowButton(type)?.isHidden = true
            guard let button = NSWindow.standardWindowButton(type, for: window.styleMask) else { continue }
            button.setFrameOrigin(CGPoint(x: CGFloat(19 + n * 23), y: (52 - button.frame.height) / 2))
            button.target = window
            button.action = [#selector(NSWindow.performClose(_:)), #selector(NSWindow.performMiniaturize(_:)), #selector(NSWindow.performZoom(_:))][n]
            header.addSubview(button)
        }
        crop.position(in: header, x: 92)
        crop.pointSize = 14
        crop.toolTip = "Crop & Resize (K) • Right-click to rotate or flip"
        crop.secondary = { [weak self] sender in
            let menu = NSMenu()
            for transform in EditorTransform.allCases {
                menu.addItem(EditorItem(transform.rawValue) { [weak self] in self?.canvas.transformImage(transform) })
            }
            sender.popUp(menu)
        }
        crop.invoke = { [weak self] _ in self?.select(.crop) }
        addImage.position(in: header, x: 134)
        addImage.pointSize = 13
        addImage.invoke = { [weak self] _ in self?.showAddMenu() }
        background.position(in: header, x: 176)
        background.pointSize = 14
        background.invoke = { [weak self] _ in self?.toggleBackground() }
        strip.frame = CGRect(x: 224, y: 14, width: 431, height: 24)
        header.addSubview(strip)
        let tools: [EditorTool] = [.select, .rectangle, .rectangle, .ellipse, .line, .arrow, .text, .pixelate, .spotlight, .number, .pen, .highlighter]
        for (index, tool) in tools.enumerated() {
            let info = tool.descriptor
            let filled = index == 2
            let tip = filled ? "Filled Rectangle (F)" : "\(info.0) (\(info.2.uppercased()))"
            let button = EditorButton(filled ? "square.fill" : info.1, tip)
            button.frame.size = CGSize(width: 35, height: 24)
            button.glyph = index
            if [.arrow, .line, .text, .pen].contains(tool) { button.pointSize = 13.5 }
            button.isTool = true
            button.invoke = { [weak self] _ in
                guard let self else { return }
                self.select(tool == .pixelate ? self.canvas.preferredRedaction : tool, filled: filled)
            }
            if tool == .arrow || tool == .text || tool == .spotlight || tool == .number {
                button.toolTip = tip + " • Right-click for Style"
                button.secondary = { [weak self] sender in
                    guard let self else { return }
                    if self.canvas.contextTool != tool { self.select(tool) }
                    sender.showOptions(EditorOptions.styles(self.canvas))
                }
            }
            if tool == .pixelate {
                button.toolTip = "Pixelate (M) • Right-click for Blur (U)"
                button.secondary = { [weak self] sender in
                    guard let self else { return }
                    if !self.canvas.contextTool.isFilter { self.select(self.canvas.preferredRedaction) }
                    sender.showOptions(EditorOptions.styles(self.canvas))
                }
            }
            button.position(in: strip, x: CGFloat(36 * index), y: 0)
            buttons.append((button, tool, filled))
        }
        color.position(in: header, x: 667)
        color.invoke = { [weak self] sender in self?.palette(sender) }
        customColor.target = self
        customColor.action = #selector(choseColor)
        style.position(in: header, x: 713)
        style.invoke = { [weak self] sender in
            guard let self else { return }
            sender.showOptions(EditorOptions.sizes(self.canvas), inset: self.canvas.contextTool == .text ? 54 : 10)
        }
        options.position(in: header, x: 759)
        options.invoke = { [weak self] sender in
            guard let self else { return }
            sender.showOptions(EditorOptions.styles(self.canvas))
        }
        for control in [style, color] {
            control.secondary = { [weak self] sender in self?.extraOptions(sender) }
        }
        header.addSubview(strength)
        strength.target = self
        strength.action = #selector(strengthChanged)
        lock.position(in: header, x: 759)
        lock.pointSize = 12
        lock.invoke = { [weak self] _ in
            guard let self else { return }
            self.canvas.drawingLocked.toggle()
            self.refresh()
        }
        cropBar.resize = { [weak self] in self?.resizeImage() }
        finish.position(in: header, x: 800)
        finish.active = true
        finish.pointSize = 13
        style.pointSize = 13
        finish.invoke = { [weak self] _ in
            guard let self else { return }
            self.imported ? self.saveAs() : self.returnToOverlay()
        }
        finish.secondary = { [weak self] sender in self?.actionMenu(sender) }
    }

    private func configureFooter() {
        zoom.position(in: footer, x: 13)
        zoom.pointSize = 13
        zoom.invoke = { [weak self] sender in self?.zoomMenu(sender) }
        footer.addSubview(dragControl)
        dragControl.toolTip = "Drag the edited PNG to another app or folder"
        dragControl.render = { [weak self] in self?.render() }
        for button in [project, pin, copy, done] {
            button.pointSize = 13
            button.position(in: footer, x: 0)
        }
        project.invoke = { [weak self] _ in self?.saveProject() }
        pin.invoke = { [weak self] _ in self?.pinImage() }
        copy.invoke = { [weak self] _ in self?.copyImage(close: true) }
        copy.secondary = { [weak self] sender in self?.actionMenu(sender) }
        done.invoke = { [weak self] _ in self?.returnToOverlay() }
        done.secondary = { [weak self] sender in self?.actionMenu(sender) }
    }

    private func layout() {
        guard let size = window.contentView?.bounds.size else { return }
        header.needsDisplay = true
        footer.needsDisplay = true
        let side: CGFloat = sidebarScroll.isHidden ? 0 : 250
        header.frame = CGRect(x: 0, y: size.height - 52, width: size.width, height: 52)
        footer.frame = CGRect(x: 0, y: 0, width: size.width, height: 52)
        viewport.frame = CGRect(x: side, y: 51.5, width: size.width - side, height: size.height - 103)
        sidebarScroll.frame = CGRect(x: 0, y: 51.5, width: 250, height: size.height - 103)
        sidebar.frame.size.height = max(sidebar.contentHeight, sidebarScroll.frame.height)
        finish.frame.origin.x = size.width - finish.frame.width - 9
        dragControl.frame.origin.x = floor((size.width - dragControl.frame.width) / 2)
        for (index, button) in [done, copy, pin, project].enumerated() {
            button.frame.origin = CGPoint(x: size.width - 49 - 42 * CGFloat(index), y: 12.5)
        }
        zoom.frame.origin.y = 12.5
        canvas.layoutImage()
        refresh()
    }

    private func refresh() {
        let tool = canvas.contextTool
        let current = canvas.style
        copy.describe(tool == .image ? "Copy to clipboard (⇧⌘C)" : "Copy and Close (⌘C) • Copy (⇧⌘C)")
        crop.active = canvas.tool == .crop
        background.active = !sidebarScroll.isHidden
        for (button, kind, filled) in buttons {
            let blur = kind == .pixelate && canvas.tool == .blur
            let isCurrent = kind == canvas.tool || blur
            button.active = isCurrent && (kind != .rectangle || filled == current.filled)
            if kind == .pixelate { button.symbol = blur ? EditorTool.blur.descriptor.1 : EditorTool.pixelate.descriptor.1 }
        }
        if customColor.isActive {
            if !tool.hasColor { customColor.deactivate() }
            else if customColor.color != current.color { customColor.color = current.color }
        }
        color.markColor = current.color
        color.isHidden = !tool.hasColor
        let slider = tool.isFilter || tool == .spotlight
        let text = tool == .text
        style.isHidden = !tool.hasColor || (tool.canFill && current.filled)
        style.frame.size.width = text ? (current.width >= 100 ? 64 : 56) : 40
        style.caption = text ? "\(Int(current.width)) pt" : nil
        style.describe(text ? "Font size" : "Thickness", value: "\(Int(current.width)) pt")
        style.sample = nil
        if !text && !style.isHidden {
            let thickness = CGFloat(EditorOptions.level(current.width, for: tool) + 1)
            style.sample = { rect, ink in EditorOptions.line(thickness, in: rect, color: ink, half: 4.5) }
        }
        options.isHidden = !slider && ![.arrow, .text, .number].contains(tool)
        options.frame.origin.x = slider ? 667 : style.frame.maxX + 6
        options.sample = nil
        options.caption = nil
        options.symbol = nil
        switch tool {
        case .arrow:
            options.describe("Arrow style", value: current.arrow.label)
            options.sample = { rect, ink in EditorGlyphs.draw(5, in: rect, color: ink) }
        case .text:
            options.describe("Text style", value: current.textBackground.label)
            options.sample = EditorOptions.letter
        case .number:
            options.describe("Counter settings")
            let caption = canvas.counter.sequence.caption
            options.sample = { rect, ink in EditorCounterGlyph.draw(caption, in: rect, color: ink) }
        case .blur, .pixelate:
            options.describe("Redaction style", value: current.redaction.label)
            options.sample = { rect, ink in EditorOptions.redaction(current.redaction, in: rect, color: ink) }
        case .spotlight:
            options.describe("Spotlight shape", value: current.spotlight.label)
            options.sample = { rect, ink in EditorOptions.spotlight(current.spotlight, in: rect, color: ink) }
        default: break
        }
        strength.isHidden = !slider || (tool.isFilter && current.redaction == .blackOut)
        if slider { strength.configure(tool: tool, value: current.width) }
        lock.isHidden = tool != .highlighter && tool != .pen
        lock.symbol = canvas.drawingLocked ? "lock.fill" : "lock.open.fill"
        lock.describe(canvas.drawingLocked ? "Unlock canvas" : "Lock canvas")
        header.needsDisplay = true
        let cropping = canvas.tool == .crop
        for control in [strip, addImage, background, finish, dragControl, project, pin, copy, done] as [NSView] {
            control.isHidden = cropping
        }
        cropBar.refresh()
        footer.needsDisplay = true
        zoom.caption = "\(Int((canvas.zoom * 100).rounded()))%"
        sidebar.refresh()
    }

    private func select(_ tool: EditorTool, filled: Bool = false) {
        if tool == .crop, canvas.tool == .crop {
            if canvas.cropSelection != nil { canvas.applyCrop() } else { canvas.choose(.select) }
            return
        }
        if tool == .crop && !sidebarScroll.isHidden { toggleBackground() }
        canvas.choose(tool)
        if tool == .rectangle { canvas.setStyle { $0.filled = filled } }
    }

    private func toggleBackground() {
        canvas.finishText(true)
        sidebarScroll.isHidden.toggle()
        if !sidebarScroll.isHidden {
            if let available = window.screen?.visibleFrame, window.frame.height < 770 {
                var next = window.frame
                priorFrame = next
                next.size.height = min(770, available.height)
                next.origin.y = max(available.minY, window.frame.maxY - next.height)
                window.setFrame(next, display: true, animate: false)
            }
        } else if let priorFrame {
            window.setFrame(priorFrame, display: true, animate: false)
            self.priorFrame = nil
        }
        window.makeFirstResponder(canvas)
        layout()
    }

    private func palette(_ sender: EditorButton) {
        swatches.show(from: sender, color: canvas.style.color) { [weak self] color in
            guard let self else { return }
            if let color {
                self.canvas.setStyle { $0.color = color }
            } else {
                self.customColor.color = self.canvas.style.color
                self.customColor.activate(true)
                NSColorPanel.shared.orderFront(nil)
            }
        }
    }

    @objc private func choseColor() {
        canvas.setStyle { $0.color = customColor.color }
    }

    @objc private func strengthChanged(_ sender: NSSlider) {
        let amount = CGFloat(sender.doubleValue.rounded())
        canvas.setStrength(amount)
    }

    private func extraOptions(_ sender: EditorButton) {
        let tool = canvas.contextTool, menu = NSMenu()
        if tool.canFill {
            menu.addItem(EditorItem("Fill", checked: canvas.style.filled) { [weak self] in self?.canvas.setStyle { $0.filled.toggle() } })
        }
        if tool.hasColor && tool != .highlighter {
            menu.addItem(EditorItem("Shadow", checked: canvas.style.shadow) { [weak self] in self?.canvas.setStyle { $0.shadow.toggle() } })
        }
        if !menu.items.isEmpty { sender.popUp(menu) }
    }

    private func zoomMenu(_ sender: EditorButton) {
        let menu = NSMenu()
        func add(_ title: String, key: String = "", _ change: @escaping (EditorCanvas) -> Void) {
            let item = EditorItem(title) { [weak canvas] in
                if let canvas { change(canvas) }
            }
            item.keyEquivalent = key
            menu.addItem(item)
        }
        add("Zoom In", key: "+") { $0.changeZoom($0.zoom * 1.25) }
        add("Zoom Out", key: "-") { $0.changeZoom($0.zoom / 1.25) }
        menu.addItem(.separator())
        add("Fit Canvas", key: "1") { $0.changeZoom() }
        menu.addItem(.separator())
        for percent in [50, 100, 200, 400] {
            add("\(percent)%", key: percent == 100 ? "0" : "") { $0.changeZoom(CGFloat(percent) / 100) }
        }
        menu.popUp(positioning: nil, at: CGPoint(x: -5, y: -menu.size.height + 35), in: sender)
    }

    private func actionMenu(_ sender: EditorButton) {
        let menu = NSMenu()
        func add(_ label: String, _ key: String, shift: Bool = false, action: @escaping () -> Void) {
            let item = EditorItem(label, command: action)
            item.keyEquivalent = key
            item.keyEquivalentModifierMask = shift ? [.command, .shift] : .command
            menu.addItem(item)
        }
        add("Copy", "c", shift: true) { [weak self] in self?.copyImage(close: false) }
        if canvas.contextTool == .image {
            add("Copy Image", "c") { [weak self] in self?.canvas.copy(nil) }
            add("Cut Image", "x") { [weak self] in self?.canvas.cut(nil) }
            menu.addItem(EditorItem("Copy and Close") { [weak self] in self?.copyImage(close: true) })
        } else {
            add("Copy and Close", "c") { [weak self] in self?.copyImage(close: true) }
        }
        add("Save As…", "s", shift: true) { [weak self] in self?.saveAs() }
        add("Save Editable Project…", "j") { [weak self] in self?.saveProject() }
        add("Quick Save", "e", shift: true) { [weak self] in self?.saveImage(close: false) }
        add("Pin to Screen", "p") { [weak self] in self?.pinImage() }
        menu.addItem(.separator())
        add("Done", "\r") { [weak self] in self?.returnToOverlay() }
        sender.popUp(menu)
    }

    private func showAddMenu() {
        let menu = EditorAddMenu.make(
            capture: { [weak self] in self?.captureImage() },
            paste: { [weak self] in self?.canvas.paste(nil) },
            choose: { [weak self] in self?.chooseImage() }
        )
        menu.popUp(positioning: nil, at: CGPoint(x: -1, y: 36), in: addImage)
    }

    private func captureImage() {
        guard SnepApp.requestAccess() else { return }
        canvas.finishText(true)
        window.orderOut(nil)
        let restore: () -> Void = { [weak self] in
            guard let self else { return }
            NSApp.activate(ignoringOtherApps: true)
            self.window.makeKeyAndOrderFront(nil)
            self.window.makeFirstResponder(self.canvas)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard self != nil else { return }
            Capture.shared.area(onCancel: restore) { [weak self] image, _, _ in
                restore()
                if let self, !self.canvas.insertImages([image]) {
                    Actions.error("This screenshot would make the canvas too large. Try a smaller area.")
                }
            }
        }
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf]
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self else { return }
            var images: [NSImage] = []
            for url in panel.urls {
                guard LocalFiles.accept(url) else { return }
                guard let image = NSImage(contentsOf: url), image.isValid else {
                    Actions.error("The image couldn’t be opened.")
                    return
                }
                images.append(image)
            }
            if !self.canvas.insertImages(images) {
                Actions.error("These images would make the canvas too large. Try fewer or smaller images.")
            }
        }
    }

    private func resizeImage() {
        if canvas.tool != .crop { select(.crop) }
        resizePopover.show(from: cropBar.size, canvas: canvas)
    }

    private func render() -> NSImage? {
        guard let image = canvas.export() else {
            let alert = NSAlert()
            alert.messageText = "The image couldn’t be rendered."
            alert.informativeText = "Try reducing the image dimensions with Crop & Resize."
            alert.beginSheetModal(for: window)
            return nil
        }
        return image
    }

    private func copyImage(close: Bool) {
        guard let image = render() else { return }
        guard Actions.copy(image) else { return }
        if close { window.close() }
    }

    private func saveImage(close: Bool) {
        guard let image = render() else { return }
        if Actions.save(image) {
            savedDocument = canvas.document
            if close { window.close() }
        }
    }

    private func saveProject() {
        canvas.finishText(true)
        if canvas.cropSession != nil {
            canvas.applyCrop()
            guard canvas.cropSession == nil else { return }
        }
        let document = canvas.document
        Project.save(canvas.source, document, in: window) { [weak self] in self?.savedDocument = document }
    }

    private func saveAs() {
        guard let image = render() else { return }
        if Actions.saveAs(image) { window.close() }
    }

    private func pinImage() {
        guard let image = render() else { return }
        Actions.pin(image)
    }

    private func returnToOverlay() {
        guard let image = render() else { return }
        window.close()
        Actions.done(image)
    }

    private func shortcut(_ event: NSEvent) -> Bool {
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let flags = event.modifierFlags
        guard flags.intersection([.option, .control]).isEmpty else { return false }
        let shift = flags.contains(.shift)
        if flags.contains(.command) {
            if window.attachedSheet != nil { return false }
            if key == "v", canvas.typing, NSPasteboard.general.availableType(from: [.string]) == nil,
               NSPasteboard.general.availableType(from: LocalFiles.imagePasteboardTypes) != nil {
                canvas.paste(nil)
                return true
            }
            if (canvas.typing || (window.firstResponder as? NSTextView)?.isFieldEditor == true) && ["a", "c", "d", "v", "x", "z"].contains(key) { return false }
            switch key {
            case "w": window.performClose(nil)
            case "c" where !shift && canvas.contextTool == .image: canvas.copy(nil)
            case "x" where !shift && canvas.contextTool == .image: canvas.cut(nil)
            case "c": copyImage(close: !shift)
            case "j": saveProject()
            case "e" where shift: saveImage(close: false)
            case "s":
                if imported || shift { saveAs() }
                else { saveImage(close: true) }
            case "p": pinImage()
            case "v": canvas.paste(nil)
            case "d": canvas.duplicateSelected()
            case "z": canvas.undoChange(shift)
            case "y": canvas.undoChange(true)
            case "+", "=": canvas.changeZoom(canvas.zoom * 1.25)
            case "-": canvas.changeZoom(canvas.zoom / 1.25)
            case "1": canvas.changeZoom()
            case "0": canvas.changeZoom(1)
            case "i":
                if shift { captureImage() } else { chooseImage() }
            case "k": resizeImage()
            case "r" where !shift: canvas.transformImage(.right)
            case "l" where shift: canvas.transformImage(.left)
            default:
                if [36, 76].contains(event.keyCode) { returnToOverlay() } else { return false }
            }
            return true
        }
        guard !canvas.typing && (window.firstResponder as? NSTextView)?.isFieldEditor != true else { return false }
        let distance: CGFloat = shift ? 10 : 1
        switch event.keyCode {
        case 53:
            if canvas.tool == .crop || canvas.isManipulating { canvas.cancel() }
            else { window.performClose(nil) }
        case 51, 117: canvas.deleteSelected()
        case 36, 76:
            if canvas.cropSelection != nil { canvas.applyCrop() }
            else if canvas.tool != .crop { returnToOverlay() }
        case 123: canvas.nudge(-distance, 0)
        case 124: canvas.nudge(distance, 0)
        case 125: canvas.nudge(0, -distance)
        case 126: canvas.nudge(0, distance)
        default:
            if key == "b" { toggleBackground() }
            else if key == "u" {
                select(.blur)
                if canvas.style.redaction == .blackOut { canvas.changeRedaction(.smoothBlur) }
            }
            else if key == "f" { select(.rectangle, filled: true) }
            else if let tool = EditorTool.allCases.first(where: { $0.descriptor.2 == key }) { select(tool) }
            else { return false }
        }
        return true
    }
}
