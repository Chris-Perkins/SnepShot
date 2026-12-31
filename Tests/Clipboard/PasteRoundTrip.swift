import AppKit

@MainActor
struct PasteRoundTrip {
    static func run() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let canvas = EditorCanvas(PasteGeometry.image(PasteGeometry.original.size, .white))
        let first = PasteGeometry.narrow
        let second = PasteGeometry.wide
        let layer = PasteGeometry.image(second.size, .red)

        func readImage() -> NSImage {
            guard let image = LocalFiles.image(from: board),
                  let pixels = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                preconditionFailure("Missing image on the private pasteboard")
            }
            precondition(image.size == second.size)
            precondition(pixels.width == Int(second.width * 2) && pixels.height == Int(second.height * 2))
            return image
        }

        canvas.insert(PasteGeometry.image(first.size, .black))
        canvas.insert(layer)
        precondition(canvas.copySelectedImage(to: board, cut: false))
        precondition(canvas.selected == 1 && canvas.document.marks.map(\.bounds) == [first, second])
        precondition(canvas.document.marks[1].image === layer)

        let copy = readImage()
        board.prepareForNewContents(with: [.currentHostOnly])
        precondition(canvas.copySelectedImage(to: board, cut: true))
        _ = readImage()
        precondition(canvas.selected == nil && canvas.document.marks.map(\.bounds) == [first])

        canvas.undoChange()
        precondition(canvas.document.marks.map(\.bounds) == [first, second])
        precondition(canvas.document.marks[1].image === layer)
        canvas.insert(copy)
        precondition(canvas.selected == 2 && canvas.document.marks[2].bounds == second.offsetBy(dx: 0, dy: -second.height))
        print("PASS selected image copy, Retina paste, cut and undo on a private pasteboard")
    }
}
