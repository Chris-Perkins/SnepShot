import AppKit

@main
@MainActor
struct EditorMenuActions {
    static func main() {
        _ = NSApplication.shared
        let keys = EditorTool.allCases.map { "editorStyle.\($0)" } + ["editorRedactionBlur"]
        let saved = keys.map { ($0, prefs.object(forKey: $0)) }
        defer {
            for (key, value) in saved { prefs.set(value, forKey: key) }
        }
        for key in keys { prefs.removeObject(forKey: key) }

        for tool in EditorTool.allCases where tool.hasColor {
            checkStyle(tool, tool.sizes, \.width, menu: EditorOptions.sizes)
        }
        checkStyle(.arrow, EditorArrow.choices, \.arrow)
        checkStyle(.text, EditorTextBackground.choices, \.textBackground)
        checkStyle(.spotlight, EditorSpotlight.allCases, \.spotlight)
        checkStyle(.number, EditorCounter.sizes, \.width) { canvas in
            let submenus = EditorOptions.styles(canvas).items.compactMap(\.submenu)
            precondition(submenus.count == 1, "Missing counter size submenu")
            return submenus[0]
        }
        checkSequences()
        checkRedactions()
        checkPalette()
        checkEditSelection()
        print("PASS editor size, arrow, text, spotlight, counter, redaction and color palette actions")
    }

    static func makeCanvas(_ tool: EditorTool) -> EditorCanvas {
        let image = NSImage(size: CGSize(width: 64, height: 64), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            return true
        }
        let canvas = EditorCanvas(image)
        canvas.choose(tool)
        return canvas
    }

    static func choice(_ menu: NSMenu, index: Int, count: Int) -> EditorItem {
        let items = menu.items.compactMap { $0 as? EditorItem }
        precondition(items.count == count, "Expected \(count) choices, got \(items.count)")
        return items[index]
    }

    static func checkStyle<Value>(_ tool: EditorTool, _ values: [Value], _ property: WritableKeyPath<EditorStyle, Value>,
                                  menu: (EditorCanvas) -> NSMenu = EditorOptions.styles) {
        precondition(values.count > 1)
        for (index, value) in values.enumerated() {
            let canvas = makeCanvas(tool)
            canvas.setStyle { $0[keyPath: property] = values[(index + 1) % values.count] }
            var expected = canvas.style
            expected[keyPath: property] = value
            precondition(canvas.style != expected, "Expected a different initial \(tool) style")
            choice(menu(canvas), index: index, count: values.count).invoke()
            precondition(canvas.contextTool == tool && canvas.style == expected, "Failed to apply \(tool) choice \(value)")
        }
    }

    static func checkSequences() {
        let sequences = EditorCounter.Sequence.allCases
        for (index, sequence) in sequences.enumerated() {
            let canvas = makeCanvas(.number)
            canvas.setCounter {
                $0.sequence = sequences[(index + 1) % sequences.count]
                $0.startingNumber = 7
            }
            choice(EditorOptions.styles(canvas), index: index, count: sequences.count).invoke()
            precondition(canvas.counter == EditorCounter(sequence: sequence, startingNumber: 7), "Failed to apply \(sequence)")
            precondition(choice(EditorOptions.styles(canvas), index: index, count: sequences.count).state == .on)
        }
    }

    static func checkRedactions() {
        let redactions = EditorRedaction.allCases
        for tool in [EditorTool.pixelate, .blur] {
            for (index, redaction) in redactions.enumerated() {
                let canvas = makeCanvas(tool)
                if tool == .blur {
                    canvas.changeRedaction(redaction == .smoothBlur ? .secureBlur : .smoothBlur)
                }
                choice(EditorOptions.styles(canvas), index: index, count: redactions.count).invoke()
                precondition(canvas.contextTool == redaction.tool && canvas.preferredRedaction == redaction.tool)
                precondition(canvas.style.redaction == redaction, "Failed to apply \(redaction) from \(tool)")
            }
        }
    }

    static func checkEditSelection() {
        let canvas = makeCanvas(.line)
        let window = NSWindow(contentRect: canvas.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = canvas
        defer { window.close() }
        func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        func draw(_ start: CGPoint, _ end: CGPoint) {
            canvas.mouseDown(with: event(.leftMouseDown, start))
            canvas.mouseDragged(with: event(.leftMouseDragged, end))
            canvas.mouseUp(with: event(.leftMouseUp, end))
        }
        func select(_ point: CGPoint) {
            canvas.choose(.select)
            canvas.mouseDown(with: event(.leftMouseDown, point))
            canvas.mouseUp(with: event(.leftMouseUp, point))
        }
        let start = CGPoint(x: 8, y: 15), end = CGPoint(x: 56, y: 15), mid = CGPoint(x: 32, y: 15)
        EditorOptions.sizes(canvas).performActionForItem(at: 2)
        draw(start, end)
        precondition(canvas.document.marks.count == 1 && canvas.document.marks[0].style.width == 7 && canvas.selected == nil)
        select(mid)
        precondition(canvas.contextTool == .line && canvas.selected == 0)
        EditorOptions.sizes(canvas).performActionForItem(at: 5)
        precondition(canvas.document.marks[0].style.width == 25)
        canvas.undoChange()
        precondition(canvas.document.marks[0].style.width == 7)
        canvas.undoChange(true)
        precondition(canvas.document.marks[0].style.width == 25)
        canvas.choose(.arrow)
        EditorOptions.styles(canvas).performActionForItem(at: 2)
        draw(CGPoint(x: 8, y: 40), CGPoint(x: 56, y: 40))
        let middle = CGPoint(x: 32, y: 40), target = CGPoint(x: 32, y: 56)
        select(middle)
        precondition(canvas.contextTool == .arrow && canvas.selected == 1)
        draw(middle, target)
        precondition(canvas.document.marks[1].handles.last == target)
        EditorOptions.styles(canvas).performActionForItem(at: 1)
        precondition(canvas.document.marks[1].handles.count == 2)
        canvas.undoChange()
        precondition(canvas.document.marks[1].handles.last == target)
        precondition(canvas.export() != nil)
        print("PASS native menu dispatch, selection, thickness edits, arrow bending, undo, redo and export")
    }

    static func checkPalette() {
        func rgb(_ color: NSColor) -> Int {
            guard let value = color.usingColorSpace(.sRGB), value.alphaComponent == 1 else {
                preconditionFailure("Expected an opaque RGB color")
            }
            return [value.redComponent, value.greenComponent, value.blueComponent].reduce(0) {
                $0 * 256 + Int(($1 * 255).rounded())
            }
        }

        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 240, height: 500),
                              styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        guard let content = window.contentView else { preconditionFailure("Missing window content") }
        let canvas = makeCanvas(.rectangle)
        let sender = EditorButton(nil, "Color")
        content.addSubview(canvas)
        sender.position(in: content, x: 100, y: 460)
        let palette = EditorPalette()
        let choices: [(String, Int?)] = [
            ("Black", 0x000000), ("Red", 0xf63642), ("Orange", 0xff8d00),
            ("Yellow", 0xffe100), ("Green", 0x41d756), ("Teal", 0x2bcec2),
            ("Blue", 0x007aff), ("Purple", 0x8e52ff), ("Pink", 0xff2d66),
            ("White", 0xffffff), ("Custom Color…", nil)
        ]
        canvas.choose(.arrow)
        let arrowStyle = canvas.style
        canvas.choose(.rectangle)
        for (label, color) in choices {
            let expected = color ?? rgb(canvas.style.color)
            var callbacks: [Int?] = []
            palette.show(from: sender, color: canvas.style.color) { selected in
                callbacks.append(selected.map(rgb))
                if let selected { canvas.setStyle { $0.color = selected } }
            }
            let buttons = palette.subviews.compactMap { $0 as? NSButton }
            precondition(buttons.count == choices.count)
            guard let button = buttons.first(where: { $0.accessibilityLabel() == label }) else {
                preconditionFailure("Missing palette button \(label)")
            }
            button.performClick(nil)
            precondition(callbacks == [color], "Wrong palette callback for \(label)")
            precondition(palette.superview == nil && palette.subviews.isEmpty, "Palette remained open after \(label)")
            precondition(rgb(canvas.style.color) == expected, "Unexpected rectangle color after \(label)")
            canvas.choose(.arrow)
            precondition(canvas.style == arrowStyle, "\(label) changed the arrow style")
            canvas.choose(.rectangle)
            precondition(rgb(canvas.style.color) == expected, "Lost \(label) on tool switch")
        }
        palette.show(from: sender, color: canvas.style.color) { _ in preconditionFailure("Dismissal chose a color") }
        palette.dismiss()
        precondition(palette.superview == nil && palette.subviews.isEmpty)
    }
}
