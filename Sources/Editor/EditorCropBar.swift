import AppKit

final class EditorCropBar: NSObject, NSTextFieldDelegate {
    private let canvas: EditorCanvas
    private let ratio = EditorButton(nil, "Aspect Ratio", width: 115, disclosure: true)
    private let width = NSTextField()
    private let height = NSTextField()
    private let color = EditorButton(nil, "Background Color", width: 40, disclosure: true)
    let size = EditorButton(nil, "Resize Image (⌘K)", width: 105, disclosure: true)
    private let cancel = EditorButton(nil, "Cancel (Esc)", width: 61, caption: "Cancel")
    private let crop = EditorButton(nil, "Crop (Return)", width: 49, caption: "Crop")
    private let snap = NSButton(checkboxWithTitle: "Snap to edges", target: nil, action: nil)
    private let hint = NSTextField(labelWithString: "")
    private let palette = EditorPalette()
    private let customColor = NSColorWell()
    private var controls: [NSView] = []
    private var chosen = "Freeform" {
        didSet {
            ratio.setAccessibilityValue(chosen)
            ratio.needsDisplay = true
        }
    }
    private var components = (width: 0, height: 0)
    var resize: (() -> Void)?

    init(header: EditorBar, footer: EditorBar, canvas: EditorCanvas) {
        self.canvas = canvas
        super.init()
        ratio.sample = { [weak self] rect, ink in
            guard let title = self?.chosen else { return }
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .regular), .foregroundColor: ink]
            let height = (title as NSString).size(withAttributes: attributes).height
            (title as NSString).draw(at: CGPoint(x: 10, y: rect.midY - height / 2), withAttributes: attributes)
        }
        ratio.invoke = { [weak self] _ in self?.ratioMenu() }
        for (field, x, label) in [(width, 266, "Ratio width"), (height, 340, "Ratio height")] {
            field.frame = CGRect(x: x, y: 15, width: 44, height: 22)
            field.alignment = .center
            field.font = .systemFont(ofSize: 13, weight: .medium)
            field.focusRingType = .none
            field.wantsLayer = true
            field.layer?.cornerRadius = 5
            field.layer?.masksToBounds = true
            field.delegate = self
            field.setAccessibilityLabel(label)
            header.addSubview(field)
        }
        let swap = NSButton(frame: CGRect(x: 311, y: 15, width: 29, height: 22))
        swap.isBordered = false
        swap.imagePosition = .imageOnly
        swap.toolTip = "Swap width and height"
        swap.image = NSImage(systemSymbolName: "arrow.left.and.right", accessibilityDescription: "Swap width and height")?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .bold))
        swap.target = self
        swap.action = #selector(swapRatio)
        header.addSubview(swap)
        controls = [width, height, swap]
        for x in [462.0, 585.0] {
            let divider = NSBox(frame: CGRect(x: x, y: 17.5, width: 1, height: 17))
            divider.boxType = .separator
            header.addSubview(divider)
            controls.append(divider)
        }
        color.invoke = { [weak self] _ in self?.showPalette() }
        customColor.target = self
        customColor.action = #selector(pickedColor)
        let rotate = EditorButton("rotate.left.fill", "Rotate Left • Right-click to Rotate Right")
        rotate.invoke = { [weak canvas] _ in canvas?.transformImage(.left) }
        rotate.secondary = { [weak canvas] _ in canvas?.transformImage(.right) }
        let flip = EditorButton("arrow.left.and.right.righttriangle.left.righttriangle.right.fill", "Flip Horizontally • Right-click to Flip Vertically")
        flip.invoke = { [weak canvas] _ in canvas?.transformImage(.horizontal) }
        flip.secondary = { [weak canvas] _ in canvas?.transformImage(.vertical) }
        let label = NSTextField(labelWithString: "Image size:")
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .secondaryLabelColor
        label.frame = CGRect(x: 604, y: 17, width: 74, height: 17)
        header.addSubview(label)
        controls.append(label)
        size.invoke = { [weak self] _ in self?.resize?() }
        cancel.invoke = { [weak canvas] _ in canvas?.cancel() }
        crop.active = true
        crop.invoke = { [weak canvas] _ in canvas?.applyCrop() }
        for (button, x) in [(ratio, 138), (color, 402), (rotate, 483), (flip, 529), (size, 680), (cancel, 861), (crop, 932)] {
            button.pointSize = 13
            button.position(in: header, x: CGFloat(x))
            controls.append(button)
        }
        snap.font = .systemFont(ofSize: 13, weight: .medium)
        snap.target = self
        snap.action = #selector(toggleSnap)
        snap.sizeToFit()
        snap.setFrameOrigin(CGPoint(x: 103 - snap.alignmentRectInsets.left, y: 25.5 - snap.frame.height / 2))
        hint.frame = CGRect(x: 218, y: 18, width: 240, height: 15)
        hint.font = .systemFont(ofSize: 11, weight: .medium)
        hint.textColor = .secondaryLabelColor
        footer.addSubview(snap)
        footer.addSubview(hint)
        controls += [snap, hint]
        refresh()
    }

    func dismiss() {
        palette.dismiss()
    }

    func refresh() {
        let hidden = canvas.tool != .crop
        if hidden && ratio.isHidden { return }
        if hidden != ratio.isHidden {
            for control in controls { control.isHidden = hidden }
        }
        guard !hidden, let session = canvas.cropSession else {
            dismiss()
            customColor.deactivate()
            return
        }
        let edge = crop.superview?.bounds.width ?? 990
        cancel.frame.origin.x = edge - 129
        crop.frame.origin.x = edge - 58
        if let value = session.ratio {
            if components.width != components.height, abs(value * CGFloat(components.width) - CGFloat(components.height)) < 0.00001 {
                displayRatio(chosen == "Original Ratio" ? chosen : "Custom Ratio", components.height, components.width)
            }
        } else if width.isEnabled {
            displayRatio("Freeform", 0, 0)
        }
        color.markColor = session.color
        snap.state = session.snap ? .on : .off
        hint.stringValue = session.snap ? "Hold Command ⌘ to disable snapping." : "Hold Command ⌘ to enable snapping."
        let selection = pixels(canvas.cropSelection ?? canvas.document.canvasBounds)
        let w = Int(canvas.document.outputWidth ?? CGFloat(selection.width))
        let h = max(1, Int((CGFloat(w) * CGFloat(selection.height) / CGFloat(selection.width)).rounded()))
        let title = "\(w) × \(h) px"
        size.caption = title
        size.setAccessibilityValue(title)
        size.frame.size.width = 105 + CGFloat(max(0, title.count - 12)) * 8
    }

    private func ratioMenu() {
        let menu = NSMenu()
        menu.minimumWidth = 114
        func add(_ title: String, _ w: Int, _ h: Int) {
            menu.addItem(EditorItem(title) { [weak self] in
                guard let self else { return }
                self.displayRatio(title, w, h)
                self.canvas.setCropRatio(h == 0 ? nil : CGFloat(w) / CGFloat(h), preservingSelection: true)
                if title == "Custom Ratio" { self.width.selectText(nil) }
            })
        }
        let image = pixels(canvas.document.canvasBounds)
        let current = components.width > 0 ? components : pixels(canvas.cropSelection ?? canvas.document.canvasBounds)
        add("Custom Ratio", current.width, current.height)
        add("Freeform", 0, 0)
        menu.addItem(.separator())
        add("Original Ratio", image.width, image.height)
        add("1 : 1 (Square)", 1, 1)
        add("5 : 4 (10 : 8)", 5, 4)
        add("7 : 5", 7, 5)
        add("4 : 3", 4, 3)
        add("3 : 2 (6 : 4)", 3, 2)
        add("16 : 9", 16, 9)
        menu.popUp(positioning: menu.item(withTitle: chosen), at: CGPoint(x: 0, y: 24), in: ratio)
    }

    private func pixels(_ rect: CGRect) -> (width: Int, height: Int) {
        let scale = canvas.source.scale
        let bounds = rect.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
        return (max(1, Int(bounds.width)), max(1, Int(bounds.height)))
    }

    private func displayRatio(_ title: String, _ w: Int, _ h: Int) {
        chosen = title
        components = (w, h)
        for (field, number) in [(width, w), (height, h)] {
            field.isEnabled = number > 0
            field.isBezeled = number > 0
            field.drawsBackground = true
            field.backgroundColor = number > 0 ? .textBackgroundColor : .quaternaryLabelColor
            field.stringValue = number > 0 ? String(number) : ""
        }
    }

    @objc private func swapRatio() {
        let pair = components.width > 0 ? components : pixels(canvas.cropSelection ?? canvas.document.canvasBounds)
        displayRatio("Custom Ratio", pair.height, pair.width)
        canvas.setCropRatio(CGFloat(pair.height) / CGFloat(pair.width))
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let w = Int(width.stringValue), let h = Int(height.stringValue),
              (1...65536).contains(w), (1...65536).contains(h) else { return }
        components = (w, h)
        chosen = "Custom Ratio"
        canvas.setCropRatio(CGFloat(w) / CGFloat(h), preservingSelection: true)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        displayRatio(chosen, components.width, components.height)
    }

    @objc private func toggleSnap() {
        canvas.cropSession?.snap = snap.state == .on
        refresh()
    }

    private func showPalette() {
        guard let session = canvas.cropSession else { return }
        palette.show(from: color, color: session.color) { [weak self] value in
            guard let self else { return }
            self.customColor.color = value ?? session.color
            if value == nil {
                self.customColor.activate(true)
                NSColorPanel.shared.orderFront(nil)
            } else {
                self.customColor.deactivate()
                self.pickedColor()
            }
        }
    }

    @objc private func pickedColor() {
        canvas.cropSession?.color = customColor.color
        color.markColor = customColor.color
    }
}
