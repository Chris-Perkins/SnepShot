import AppKit

@MainActor
struct PasteActions {
    static func run() {
        let status = NSMenu()
        var didOpen = false
        status.addItem(SnepApp.clipboardShortcut { didOpen = true })
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0,
                                  context: nil, characters: "v", charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9)!
        precondition(status.performKeyEquivalent(with: key) && didOpen)
        print("PASS status menu paste shortcut opens without a visible menu entry")
        let canvas = EditorCanvas(PasteGeometry.image(CGSize(width: 160, height: 100), .white))
        canvas.choose(.arrow)
        var requests = 0
        canvas.onChooseImage = { requests += 1 }
        canvas.choose(.image)
        precondition(requests == 1 && canvas.tool == .arrow)
        precondition(canvas.document.marks.isEmpty && !canvas.canUndo)

        let size = CGSize(width: 40, height: 20)
        let capture = PasteGeometry.image(size, .red)
        let paste = PasteGeometry.image(size, .green)
        let file = PasteGeometry.image(size, .blue)
        let menu = EditorAddMenu.make(
            capture: { canvas.insert(capture) },
            paste: { canvas.insertImages([paste]) },
            choose: { canvas.insertImages([file]) }
        )
        precondition(menu.items.map(\.title) == ["Take Screenshot", "Paste From Clipboard", "", "Choose From File..."])
        precondition(menu.items.map(\.keyEquivalent) == ["i", "", "", "i"])
        precondition(menu.items[0].keyEquivalentModifierMask == [.command, .shift])
        precondition(menu.items[2].isSeparatorItem && menu.items[3].keyEquivalentModifierMask == .command)

        for (index, image) in [capture, paste, file].enumerated() {
            menu.performActionForItem(at: index == 2 ? 3 : index)
            precondition(canvas.document.marks.count == index + 1)
            precondition(canvas.document.marks[index].image === image, "Wrong action for \(menu.items[index].title)")
            precondition(canvas.selected == index && canvas.contextTool == .image && canvas.tool == .arrow)
        }
        print("PASS image tool action, Add menu order, capture and file shortcuts, native dispatch and inserted image selection")
    }
}
