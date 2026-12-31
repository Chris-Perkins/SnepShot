import AppKit

@main
@MainActor
struct EditorInteractionTests {
    static func main() {
        _ = NSApplication.shared
        let arguments = prefs.volatileDomain(forName: UserDefaults.argumentDomain)
        let lineStyle = prefs.object(forKey: "editorStyle.line")
        defer {
            prefs.set(lineStyle, forKey: "editorStyle.line")
            prefs.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        }
        func lockDrawing(_ locked: Bool) {
            let values = arguments.merging(["unlockDrawing": !locked]) { _, value in value }
            prefs.setVolatileDomain(values, forName: UserDefaults.argumentDomain)
        }

        let image = NSImage(size: CGSize(width: 320, height: 200), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            return true
        }
        let canvas = EditorCanvas(image)
        let window = NSWindow(contentRect: canvas.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = canvas
        defer { window.close() }

        let line = EditorMark(tool: .line, style: EditorStyle(.line), points: [CGPoint(x: 30, y: 40), CGPoint(x: 210, y: 40)])
        var text = EditorMark(tool: .text, style: EditorStyle(.text), points: [CGPoint(x: 40, y: 160)], label: "ABCDEFGH")
        text.style.textBackground = .monoBox
        let original = [line, text]
        canvas.restore(EditorDocument(crop: canvas.bounds, marks: original))
        let onLine = CGPoint(x: 120, y: 40)
        let afterB = CGPoint(x: text.start.x + text.style.textSize("AB").width, y: text.bounds.midY)
        let empty = CGPoint(x: 270, y: 100)

        func gesture(_ start: CGPoint, to end: CGPoint? = nil, clicks: Int = 1, flags: NSEvent.ModifierFlags = []) {
            func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: canvas.convert(point, to: nil), modifierFlags: flags, timestamp: 0,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
            }
            canvas.mouseDown(with: event(.leftMouseDown, start))
            if let end { canvas.mouseDragged(with: event(.leftMouseDragged, end)) }
            canvas.mouseUp(with: event(.leftMouseUp, end ?? start))
            precondition(!canvas.isManipulating)
        }
        func checkChange(_ expected: [EditorMark]) {
            precondition(canvas.document.marks == expected && canvas.canUndo && !canvas.canRedo)
            canvas.undoChange()
            precondition(canvas.document.marks == original && !canvas.canUndo && canvas.canRedo)
            canvas.undoChange(true)
            precondition(canvas.document.marks == expected && !canvas.canRedo)
            canvas.undoChange()
        }

        canvas.choose(.text)
        precondition(canvas.cursor(at: onLine) == .arrow && canvas.cursor(at: empty) == .iBeam)
        gesture(onLine)
        precondition(canvas.selected == 0 && canvas.contextTool == .line && !canvas.typing && !canvas.canUndo)
        var thicker = line
        thicker.style.width = 15
        canvas.setStyle { $0.width = thicker.style.width }
        checkChange([thicker, text])

        canvas.choose(.line)
        precondition(canvas.cursor(at: afterB) == .iBeam && canvas.cursor(at: empty) == .crosshair)
        gesture(afterB, to: CGPoint(x: afterB.x + 1, y: afterB.y))
        precondition(canvas.selected == 1 && canvas.contextTool == .text && canvas.typing && !canvas.canUndo)
        guard let field = window.firstResponder as? NSTextView else { preconditionFailure("Text did not receive focus") }
        precondition(field.selectedRange() == NSRange(location: 2, length: 0), "Expected the caret after B, got \(field.selectedRange())")
        field.insertText("!", replacementRange: field.selectedRange())
        precondition(canvas.cursor(at: CGPoint(x: text.bounds.maxX + 7, y: text.bounds.midY)) == .iBeam)
        gesture(onLine)
        precondition(!canvas.typing && canvas.selected == 0 && canvas.contextTool == .line)
        var edited = text
        edited.label = "AB!CDEFGH"
        checkChange([line, edited])

        gesture(afterB, to: CGPoint(x: afterB.x + 30, y: afterB.y - 20))
        precondition(canvas.selected == 1 && !canvas.typing)
        var moved = text
        moved.move(30, -20)
        checkChange([line, moved])

        gesture(afterB, clicks: 2)
        let selectedText = (window.firstResponder as? NSTextView)?.selectedRange()
        precondition(selectedText == NSRange(location: 0, length: text.label.utf16.count))
        canvas.finishText(false)
        gesture(afterB, flags: .command)
        precondition(canvas.selected == 1 && !canvas.typing)
        gesture(onLine, flags: .shift)
        precondition(canvas.document.marks == original && !canvas.canUndo)
        gesture(onLine, to: CGPoint(x: 120, y: 70), flags: .shift)
        var copy = line
        copy.move(0, 30)
        checkChange(original + [copy])

        lockDrawing(false)
        for tool in [EditorTool.select, .arrow, .rectangle, .ellipse, .number, .spotlight, .pen] {
            canvas.choose(tool)
            gesture(onLine)
            precondition(canvas.selected == 0 && canvas.contextTool == .line && !canvas.typing, "Failed to select line with \(tool)")
            precondition(canvas.document.marks == original && !canvas.canUndo)
        }

        lockDrawing(true)
        canvas.choose(.pen)
        gesture(onLine)
        precondition(canvas.selected == 0 && canvas.document.marks == original && !canvas.canUndo)
        gesture(empty)
        precondition(canvas.selected == nil && canvas.document.marks == original && !canvas.canUndo)
        canvas.choose(.pen)
        let stroke = EditorMark(tool: .pen, style: canvas.style, points: [onLine, empty])
        gesture(onLine, to: empty)
        checkChange(original + [stroke])

        canvas.choose(.crop)
        precondition(canvas.cursor(at: afterB) == .crosshair)
        gesture(afterB)
        precondition(canvas.cropSelection == canvas.bounds && canvas.selected == nil && !canvas.typing)
        gesture(onLine, to: CGPoint(x: 140, y: 60))
        precondition(canvas.cropSelection == canvas.bounds.offsetBy(dx: 20, dy: 20))
        precondition(canvas.document.marks == original && !canvas.canUndo)
        canvas.cancel()

        let corners = [CGPoint(x: 70, y: 10), CGPoint(x: 170, y: 70)]
        for tool in [EditorTool.rectangle, .ellipse] {
            let outline = EditorMark(tool: tool, style: EditorStyle(tool), points: corners)
            canvas.restore(EditorDocument(crop: canvas.bounds, marks: [line, outline]))
            canvas.choose(.text)
            gesture(onLine)
            precondition(canvas.selected == 0 && !canvas.typing)
            gesture(CGPoint(x: 120, y: 70))
            precondition(canvas.selected == 1 && !canvas.typing)
        }
        var blackout = EditorMark(tool: .pixelate, style: EditorStyle(.pixelate), points: corners)
        blackout.style.redaction = .blackOut
        canvas.restore(EditorDocument(crop: canvas.bounds, marks: [blackout, line]))
        canvas.choose(.arrow)
        gesture(onLine)
        precondition(canvas.selected == 0 && canvas.contextTool == .pixelate)
        print("PASS transparent interiors, outline hit testing and blackout stacking")
        print("PASS cross-tool selection, cursors, in-place text editing, drag, undo, redo, locked pen and crop isolation")
    }
}
