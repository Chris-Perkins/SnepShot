import AppKit

@MainActor
struct PasteGestures {
    static func run() {
        _ = NSApplication.shared
        let source = CGRect(x: 0, y: 0, width: 320, height: 200)
        let pasted = CGRect(x: 100, y: -60, width: 120, height: 60)
        let canvas = EditorCanvas(image(source.size, .white))
        let overlay = image(pasted.size, .black)
        let viewport = NSScrollView(frame: CGRect(x: 0, y: 0, width: 800, height: 640))
        let window = NSWindow(contentRect: viewport.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = viewport
        viewport.documentView = canvas
        defer { window.close() }

        func drag(from start: CGPoint, to end: CGPoint) {
            let frame = canvas.document.frame
            func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
                let local = CGPoint(x: canvas.bounds.midX + (point.x - frame.midX) * canvas.zoom,
                                    y: canvas.bounds.midY + (point.y - frame.midY) * canvas.zoom)
                return NSEvent.mouseEvent(with: type, location: canvas.convert(local, to: nil), modifierFlags: [],
                                          timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                          eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            let middle = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
            canvas.mouseDown(with: event(.leftMouseDown, start))
            canvas.mouseDragged(with: event(.leftMouseDragged, middle))
            canvas.mouseDragged(with: event(.leftMouseDragged, end))
            canvas.mouseUp(with: event(.leftMouseUp, end))
        }

        func check(_ expected: CGRect) {
            let document = canvas.document
            precondition(document.crop == source && canvas.source.bounds == source)
            precondition(document.marks.count == 1 && document.marks[0].image === overlay)
            precondition(document.marks[0].bounds == expected, "Expected \(expected), got \(document.marks[0].bounds)")
            precondition(document.canvasBounds == source.union(expected) && document.frame == document.canvasBounds)
        }

        canvas.insert(overlay)
        precondition(canvas.selected == 0 && canvas.tool == .rectangle)
        check(pasted)

        let moved = pasted.offsetBy(dx: 40, dy: 30)
        drag(from: CGPoint(x: pasted.midX, y: pasted.midY), to: CGPoint(x: moved.midX, y: moved.midY))
        precondition(canvas.selected == 0)
        check(moved)

        let shrunk = CGRect(x: 200, y: 0, width: 60, height: 30)
        drag(from: moved.origin, to: CGPoint(x: shrunk.minX, y: shrunk.minY + 5))
        precondition(canvas.selected == 0)
        check(shrunk)

        canvas.nudge(0, -1)
        check(shrunk.offsetBy(dx: 0, dy: -1))
        for previous in [shrunk, moved, pasted] {
            canvas.undoChange()
            check(previous)
        }
        print("PASS pasted image drag, proportional shrink, nudge and undo across the source edge")

        let start = CGPoint(x: 120, y: -40)
        let end = CGPoint(x: 200, y: -20)
        canvas.changeZoom(2)
        canvas.choose(.select)
        precondition(canvas.zoom == 2 && canvas.selected == nil)
        drag(from: start, to: end)
        precondition(canvas.selected == 0)
        check(pasted.offsetBy(dx: 80, dy: 20))
        canvas.undoChange()
        check(pasted)

        let arguments = prefs.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { prefs.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain) }
        prefs.setVolatileDomain(arguments.merging(["unlockDrawing": true]) { _, value in value }, forName: UserDefaults.argumentDomain)
        canvas.choose(.pen)
        precondition(!canvas.drawingLocked && canvas.zoom == 2 && canvas.selected == nil)
        drag(from: start, to: end)
        let marks = canvas.document.marks
        precondition(marks.count == 2 && marks[0].image === overlay && marks[0].bounds == pasted)
        precondition(marks[1].tool == .pen && marks[1].points == [start, CGPoint(x: 160, y: -30), end])
        canvas.undoChange()
        check(pasted)
        print("PASS zoomed drag moves an unselected image with Select and draws over it with the unlocked pen")
    }

    static func image(_ size: CGSize, _ color: NSColor) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            color.setFill()
            rect.fill()
            return true
        }
    }
}
