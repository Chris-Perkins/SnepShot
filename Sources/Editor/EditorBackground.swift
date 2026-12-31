import AppKit

final class EditorBackground: NSView {
    let canvas: EditorCanvas
    var hide: (() -> Void)?
    var heightChanged: (() -> Void)?
    override var isFlipped: Bool { true }

    private let color = NSColorWell()
    private let paths: [WritableKeyPath<EditorBackdrop, CGFloat>] = [\.padding, \.inset, \.shadow, \.corners]
    private let ratios: [(String, CGFloat?)] = [("Auto", nil), ("1 : 1", 1), ("5 : 4", 5.0/4), ("4 : 3", 4.0/3), ("3 : 2", 3.0/2), ("16 : 9", 16.0/9), ("4 : 5", 4.0/5), ("3 : 4", 3.0/4), ("9 : 16", 9.0/16)]
    private let colors: [(String, NSColor)] = [
        ("Black", NSColor(sidebarRGB: 0x121212)), ("White", .white), ("Red", NSColor(sidebarRGB: 0xe33345)),
        ("Orange", NSColor(sidebarRGB: 0xf78521)), ("Gold", NSColor(sidebarRGB: 0xf2a81a)), ("Green", NSColor(sidebarRGB: 0x178f51)),
        ("Blue", NSColor(sidebarRGB: 0x0c8ce8)), ("Purple", NSColor(sidebarRGB: 0x8a38f5)), ("Transparent", .clear),
        ("Charcoal", NSColor(sidebarRGB: 0x383838)), ("Gray", NSColor(sidebarRGB: 0xebebeb)), ("Pink", NSColor(sidebarRGB: 0xfabdb5)),
        ("Peach", NSColor(sidebarRGB: 0xffc570)), ("Yellow", NSColor(sidebarRGB: 0xfade8f)), ("Mint", NSColor(sidebarRGB: 0xa0e8bb)),
        ("Sky", NSColor(sidebarRGB: 0xa9d6f9)), ("Lavender", NSColor(sidebarRGB: 0xd6b5fa))
    ]
    private var expanded = true
    private var wallpapers = BackgroundPicture.wallpapers()
    private var previews: [BackgroundPicture] = []
    private let previewKeys = NSMapTable<NSImage, NSString>(keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory, capacity: 0)
    private var source: EditorSource?
    private var crop: CGRect = .zero
    private var controls: [NSSlider] = []
    private var ratioButton: BackgroundButton?
    private var gradientOffset: CGFloat { expanded ? 0 : -92 }
    private var blurOffset: CGFloat { gradientOffset + 46 * CGFloat(wallpapers.count / 5) }
    private var settingsOffset: CGFloat { blurOffset + 46 * CGFloat(max(0, previews.count - 1) / 5) }
    var contentHeight: CGFloat { 800 + settingsOffset }

    init(_ canvas: EditorCanvas) {
        self.canvas = canvas
        super.init(frame: CGRect(x: 0, y: 0, width: 250, height: 800))
        color.target = self
        color.action = #selector(solid)
        refresh()
    }

    required init?(coder: NSCoder) { nil }

    private func rebuild() {
        let image = canvas.source.image
        crop = canvas.document.canvasBounds
        source = canvas.source
        let screenshot = BackgroundPicture("Screenshot", key: "capture") { image }
        for preview in previews {
            if let image = preview.loaded { previewKeys.setObject(preview.key as NSString, forKey: image) }
        }
        previews = wallpapers.map { $0.blurred() } + [screenshot.blurred(crop: crop), screenshot.blurred(crop: crop, dark: true)]
        subviews.forEach { $0.removeFromSuperview() }
        controls.removeAll()
        let presets = button(.menu, "Presets…", CGRect(x: 15, y: 12, width: 202, height: 24))
        presets.secondary = { [weak self] sender in self?.showPresetDeletion(sender) }
        button(.save, "Add New Preset…", CGRect(x: 221, y: 15, width: 18, height: 18))
        button(.none, "None", CGRect(x: 15, y: 46, width: 220, height: 30))
        button(.disclosure(expanded), expanded ? "Show less" : "Show more", CGRect(x: expanded ? 172 : 167, y: 90, width: expanded ? 63 : 68, height: 18))
        for (index, item) in EditorBackdrop.presets.prefix(expanded ? 20 : 10).enumerated() {
            button(.gradient(index), item.name, tile(index, y: 114))
        }
        for (index, picture) in wallpapers.enumerated() {
            let view = button(.picture(picture), picture.name, tile(index, y: 325 + gradientOffset))
            if let url = picture.file {
                view.secondary = { [weak self] sender in
                    let menu = NSMenu()
                    menu.addItem(EditorItem("Remove Wallpaper") { [weak self] in self?.removeWallpaper(url) })
                    sender.popUp(menu)
                }
            }
        }
        button(.add, "Add Wallpaper…", tile(wallpapers.count, y: 325 + gradientOffset))
        for (index, picture) in previews.enumerated() {
            button(.picture(picture), picture.name, tile(index, y: 398 + blurOffset))
        }
        let offset = settingsOffset
        for (index, item) in colors.enumerated() {
            let x = 15.5 + (CGFloat(index % 9) * 25.375 * 2).rounded() / 2
            button(.color(item.1), item.0, CGRect(x: x, y: 471 + 24 * CGFloat(index / 9) + offset, width: 16, height: 16))
        }
        button(.picker, "Custom Color…", CGRect(x: 218.5, y: 495 + offset, width: 16, height: 16))
        for (index, name) in ["Padding", "Inset", "Shadow", "Corners"].enumerated() {
            let slider = NSSlider(value: 0, minValue: 0, maxValue: index == 0 ? 200 : 80, target: self, action: #selector(adjust(_:)))
            slider.controlSize = .small
            slider.tag = index
            slider.frame = CGRect(x: index == 3 ? 136 : 16, y: 559 + 47 * CGFloat(min(index, 2)) + offset, width: index == 0 ? 218 : 98, height: 22)
            slider.setAccessibilityLabel(name)
            slider.isContinuous = true
            addSubview(slider)
            controls.append(slider)
        }
        button(.balance, "Auto-balance", CGRect(x: 135, y: 607 + offset, width: 100, height: 20))
        ratioButton = button(.menu, "Aspect Ratio", CGRect(x: 135, y: 701 + offset, width: 100, height: 24))
        let positions = ["Top Left", "Top Center", "Top Right", "Center Left", "Center", "Center Right", "Bottom Left", "Bottom Center", "Bottom Right"]
        for (index, name) in positions.enumerated() {
            button(.position(index), name, CGRect(x: 16 + CGFloat(index % 3) * 27, y: 703 + CGFloat(index / 3) * 23 + offset, width: 18, height: 14))
        }
        needsDisplay = true
        heightChanged?()
    }

    private func tile(_ index: Int, y: CGFloat) -> CGRect {
        CGRect(x: 15.5 + 46 * CGFloat(index % 5), y: y + 46 * CGFloat(index / 5), width: 35, height: 35)
    }

    @discardableResult private func button(_ kind: BackgroundButton.Kind, _ name: String, _ frame: CGRect) -> BackgroundButton {
        let view = BackgroundButton(kind, name, frame)
        view.invoke = { [weak self, weak view] _ in
            if let view { self?.choose(view) }
        }
        addSubview(view)
        return view
    }

    private func choose(_ button: BackgroundButton) {
        switch button.kind {
        case .menu where button === ratioButton:
            let menu = NSMenu()
            menu.font = NSFont.menuFont(ofSize: 11)
            menu.minimumWidth = 85
            for (name, ratio) in ratios {
                menu.addItem(EditorItem(name, checked: ratio == canvas.document.backdrop.ratio) { [weak self] in
                    self?.modify { $0.ratio = ratio }
                })
            }
            menu.popUp(positioning: menu.items.first { $0.state == .on }, at: CGPoint(x: -12, y: 4), in: button)
        case .menu: showPresets(button)
        case .save: savePreset()
        case .none:
            if canvas.document.backdrop.enabled { canvas.setBackdrop { $0 = EditorBackdrop() } }
        case .disclosure:
            expanded.toggle()
            rebuild()
            refresh()
        case .gradient(let index): apply(preset: index)
        case .picture(let picture):
            guard let image = picture.image else { Actions.error("Couldn’t load this background."); return }
            apply(photo: image)
        case .add: choosePhoto()
        case .color(let fill): apply(fill: fill)
        case .picker:
            color.color = canvas.document.backdrop.fill ?? .white
            color.activate(true)
            NSColorPanel.shared.orderFront(nil)
        case .balance: modify { $0.autoBalance.toggle() }
        case .position(let index): modify { $0.alignment = index }
        }
    }

    private func apply(preset: Int? = nil, fill: NSColor? = nil, photo: NSImage? = nil) {
        color.deactivate()
        canvas.setBackdrop { style in
            style.preset = preset
            style.fill = fill
            style.photo = photo
        }
    }

    private func modify(continuing: Bool = false, _ change: (inout EditorBackdrop) -> Void) {
        canvas.setBackdrop(continuing: continuing) { style in
            if !style.enabled { style.fill = .clear }
            change(&style)
        }
    }

    private func choosePhoto() {
        guard let window else { return }
        let open = NSOpenPanel()
        open.allowedContentTypes = [.image]
        open.prompt = "Add Wallpaper"
        open.message = "SnepShot keeps a copy in its local wallpaper library."
        open.beginSheetModal(for: window) { [weak self] result in
            guard let self, result == .OK, let url = open.url, LocalFiles.accept(url) else { return }
            guard let image = NSImage(contentsOf: url), image.isValid else { Actions.error("Couldn’t open this image."); return }
            do {
                let picture = try BackgroundPicture.add(image)
                wallpapers.append(picture)
                rebuild()
                apply(photo: image)
            } catch { Actions.error(error.localizedDescription) }
        }
    }

    private func removeWallpaper(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
            wallpapers.removeAll { $0.file == url }
            rebuild()
            refresh()
        } catch { Actions.error(error.localizedDescription) }
    }

    @objc private func solid() {
        canvas.setBackdrop { style in
            style.fill = color.color
            style.preset = nil
            style.photo = nil
        }
    }

    @objc private func adjust(_ sender: NSSlider) {
        let dragging = NSApp.currentEvent?.type == .leftMouseDragged || NSApp.currentEvent?.type == .leftMouseDown
        modify(continuing: dragging) { $0[keyPath: paths[sender.tag]] = CGFloat(sender.doubleValue.rounded()) }
    }

    func refresh() {
        if source !== canvas.source || crop != canvas.document.canvasBounds { rebuild() }
        if isHiddenOrHasHiddenAncestor { color.deactivate() }
        let style = canvas.document.backdrop
        let fill = style.fill?.usingColorSpace(.sRGB)
        for case let button as BackgroundButton in subviews {
            let chosen: Bool
            switch button.kind {
            case .none: chosen = !style.enabled
            case .gradient(let index): chosen = !style.legacyGradient && style.preset == index
            case .color(let choice): chosen = fill == choice.usingColorSpace(.sRGB)
            case .picker: chosen = fill != nil && !colors.contains { $0.1.usingColorSpace(.sRGB) == fill }
            case .picture(let picture): chosen = style.photo != nil && picture.loaded === style.photo
            case .balance: chosen = style.autoBalance
            case .position(let index): chosen = style.alignment == index
            default: continue
            }
            if button.active != chosen {
                button.active = chosen
                button.setAccessibilityValue(chosen)
            }
        }
        let ratio = ratios.first { $0.1 == style.ratio }?.0 ?? "Custom"
        if ratioButton?.caption != ratio {
            ratioButton?.caption = ratio
            ratioButton?.setAccessibilityValue(ratio)
        }
        for slider in controls {
            let value = style.enabled ? style[keyPath: paths[slider.tag]] : 0
            if slider.doubleValue != value { slider.doubleValue = value }
            slider.toolTip = "\(Int(value)) pt"
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: editorDark ? 0.176 : 0.949, alpha: 1).setFill()
        bounds.fill()
        NSColor(white: editorDark ? 0.11 : 0.85, alpha: 1).setFill()
        CGRect(x: bounds.width - 0.5, y: 0, width: 0.5, height: bounds.height).fill()
        CGRect(x: 15, y: 526 + settingsOffset, width: 220, height: 1).fill()
        let ink = NSColor(white: editorDark ? 0.72 : 0.45, alpha: 1)
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: ink]
        func heading(_ name: String, _ y: CGFloat, x: CGFloat = 15.5) {
            let text = name as NSString
            text.draw(at: CGPoint(x: x, y: y - text.size(withAttributes: attrs).height / 2), withAttributes: attrs)
        }
        heading("Gradients", 99)
        heading("Wallpapers", 310 + gradientOffset)
        heading("Blurred", 383 + blurOffset)
        heading("Plain color", 456 + settingsOffset)
        heading("Padding", 549 + settingsOffset)
        heading("Inset", 596 + settingsOffset)
        heading("Shadow", 643 + settingsOffset)
        heading("Corners", 643 + settingsOffset, x: 135.5)
        heading("Alignment", 689 + settingsOffset)
        heading("Ratio", 689 + settingsOffset, x: 135.5)
    }
}

private extension EditorBackground {
    struct Preset: Codable {
        let gradient: Int?
        let legacy: Bool
        let color: Data?
        let picture: String?
        let padding: CGFloat
        let inset: CGFloat
        let shadow: CGFloat
        let corners: CGFloat
        let autoBalance: Bool
        let ratio: CGFloat?
        let alignment: Int
    }

    var presets: [String: Data] {
        get { prefs.dictionary(forKey: "backgroundPresets") as? [String: Data] ?? [:] }
        set { prefs.set(newValue, forKey: "backgroundPresets") }
    }

    var defaultPreset: String? {
        get { prefs.string(forKey: "defaultBackgroundPreset") }
        set { prefs.set(newValue, forKey: "defaultBackgroundPreset") }
    }

    func preset(named name: String, in saved: [String: Data]) -> EditorBackdrop? {
        if name.isEmpty { return EditorBackdrop(preset: 0) }
        return saved[name].flatMap(decodePreset)
    }

    func showPresets(_ sender: EditorButton) {
        let menu = NSMenu()
        menu.minimumWidth = 212
        menu.showsStateColumn = false
        menu.autoenablesItems = false
        let automatic = NSMenu()
        automatic.autoenablesItems = false
        automatic.addItem(.sectionHeader(title: "Automatically apply preset to all screenshots:"))
        let selected = defaultPreset
        let saved = presets
        for name in [""] + saved.keys.sorted() {
            let title = name.isEmpty ? "Default" : name
            let style = preset(named: name, in: saved)
            let item = EditorItem(title) { [weak self] in
                if let style { self?.applyPreset(style) }
            }
            item.image = style?.presetThumbnail
            item.showMenuImage()
            item.isEnabled = style != nil
            menu.addItem(item)
            let choice = EditorItem(title, checked: selected == name) { [weak self] in self?.defaultPreset = name }
            choice.isEnabled = style != nil
            automatic.addItem(choice)
        }
        automatic.addItem(EditorItem("None", checked: selected == nil) { [weak self] in self?.defaultPreset = nil })
        menu.addItem(.separator())
        let previous = prefs.data(forKey: "previousBackground").flatMap(decodePreset)
        let restore = EditorItem("Apply Previous Settings") { [weak self] in
            if let previous { self?.applyPreset(previous) }
        }
        restore.isEnabled = previous != nil
        menu.addItem(restore)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Default Preset", action: nil, keyEquivalent: "").submenu = automatic
        menu.addItem(.separator())
        menu.addItem(EditorItem("Add New Preset…") { [weak self] in self?.savePreset() })
        menu.popUp(positioning: nil, at: CGPoint(x: -2, y: sender.bounds.maxY - 1), in: sender)
    }

    func showPresetDeletion(_ sender: EditorButton) {
        let names = presets.keys.sorted()
        guard !names.isEmpty else { return }
        let menu = NSMenu()
        menu.addItem(.sectionHeader(title: "Delete Preset"))
        for name in names {
            menu.addItem(EditorItem(name) { [weak self] in
                guard let self else { return }
                presets[name] = nil
                if defaultPreset == name { defaultPreset = nil }
            })
        }
        sender.popUp(menu)
    }

    func savePreset() {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "Add New Preset"
        let field = NSTextField(string: "Preset \(presets.count + 1)")
        field.frame.size = CGSize(width: 245, height: 24)
        field.setAccessibilityLabel("Preset name")
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name != "Default", name != "None", presets[name] == nil else { Actions.error("Choose a unique preset name."); return }
            do { presets[name] = try encodePreset(importPhoto: true) }
            catch { Actions.error(error.localizedDescription) }
        }
    }

    func encodePreset(importPhoto: Bool) throws -> Data {
        let style = canvas.document.backdrop
        var key: String?
        if let photo = style.photo {
            if let picture = (wallpapers + previews).first(where: { $0.loaded === photo }) {
                key = picture.key
            } else if let prior = previewKeys.object(forKey: photo), previews.contains(where: { $0.key == prior as String }) {
                key = prior as String
            } else {
                guard importPhoto else { throw CocoaError(.fileNoSuchFile) }
                let picture = try BackgroundPicture.add(photo)
                wallpapers.append(picture)
                key = picture.key
                rebuild()
                refresh()
            }
        }
        let rgb = try style.fill.map { try NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) }
        let preset = Preset(gradient: style.preset, legacy: style.legacyGradient, color: rgb, picture: key,
                            padding: style.padding, inset: style.inset, shadow: style.shadow, corners: style.corners,
                            autoBalance: style.autoBalance, ratio: style.ratio, alignment: style.alignment)
        return try PropertyListEncoder().encode(preset)
    }

    func decodePreset(_ data: Data) -> EditorBackdrop? {
        guard let preset = try? PropertyListDecoder().decode(Preset.self, from: data),
              EditorBackdrop.presets.indices.contains(preset.gradient ?? 0), (0...200).contains(preset.padding),
              [preset.inset, preset.shadow, preset.corners].allSatisfy({ (0...80).contains($0) }),
              (0...8).contains(preset.alignment), (0.1...10).contains(preset.ratio ?? 1) else { return nil }
        let fill = try? preset.color.flatMap { try NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: $0) }
        let photo = (wallpapers + previews).first { $0.key == preset.picture }?.image
        guard preset.picture == nil || photo != nil, preset.color == nil || fill != nil else { return nil }
        return EditorBackdrop(preset: preset.gradient, padding: preset.padding, corners: preset.corners,
                              shadow: preset.shadow, fill: fill, photo: photo, ratio: preset.ratio,
                              inset: preset.inset, autoBalance: preset.autoBalance, alignment: preset.alignment, legacyGradient: preset.legacy)
    }

    func applyPreset(_ style: EditorBackdrop) {
        color.deactivate()
        canvas.setBackdrop { $0 = style }
    }
}

extension EditorBackground {
    func applyDefaultPreset() {
        guard let name = defaultPreset, let style = preset(named: name, in: presets) else { return }
        applyPreset(style)
    }

    func rememberBackground() {
        guard canvas.document.backdrop.enabled, let data = try? encodePreset(importPhoto: false) else { return }
        prefs.set(data, forKey: "previousBackground")
    }
}

private extension EditorBackdrop {
    var presetThumbnail: NSImage {
        NSImage(size: CGSize(width: 25, height: 25), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7).addClip()
            if let photo {
                let side = min(photo.size.width, photo.size.height)
                let area = CGRect(x: (photo.size.width - side) / 2, y: (photo.size.height - side) / 2, width: side, height: side)
                photo.draw(in: rect, from: area, operation: .sourceOver, fraction: 1)
            } else if let preset {
                if legacyGradient { Self.gradient(preset)?.draw(in: rect, angle: -45) }
                else { Self.drawGradient(preset, in: rect) }
            } else {
                NSColor.white.setFill()
                rect.fill()
                NSColor(white: 0.75, alpha: 1).setFill()
                CGRect(x: 0, y: 0, width: rect.midX, height: rect.midY).fill()
                CGRect(x: rect.midX, y: rect.midY, width: rect.midX, height: rect.midY).fill()
                (fill ?? .clear).setFill()
                rect.fill(using: .sourceOver)
            }
            return true
        }
    }
}
