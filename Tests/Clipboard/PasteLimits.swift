import AppKit

@MainActor
struct PasteLimits {
    static func run() {
        let canvas = EditorCanvas(PasteGeometry.image(PasteGeometry.original.size, .white))
        let existing = PasteGeometry.image(PasteGeometry.narrow.size, .black)
        let valid = PasteGeometry.image(PasteGeometry.wide.size, .red)
        let oversized = NSImage(size: CGSize(width: 32_769, height: 1))

        precondition(canvas.insertImages([existing]))
        precondition(!canvas.insertImages([valid, oversized]))
        precondition(canvas.selected == 0 && canvas.document.marks.first?.image === existing)
        precondition(canvas.document.marks.map(\.bounds) == [PasteGeometry.narrow])
        precondition(canvas.document.crop == PasteGeometry.original)

        canvas.undoChange()
        precondition(canvas.document.marks.isEmpty && !canvas.canUndo && canvas.canRedo)
        canvas.choose(.crop)
        canvas.setCropRatio(1)
        let selection = canvas.cropSelection
        precondition(selection != nil && selection != PasteGeometry.original)
        precondition(!canvas.insertImages([valid, oversized]))
        precondition(canvas.tool == .crop && canvas.cropSession?.ratio == 1 && canvas.cropSelection == selection)
        precondition(canvas.document.crop == PasteGeometry.original && canvas.document.marks.isEmpty)
        precondition(!canvas.canUndo && canvas.canRedo)

        canvas.cancel()
        canvas.undoChange(true)
        precondition(canvas.document.marks.map(\.bounds) == [PasteGeometry.narrow])
        precondition(canvas.document.marks.first?.image === existing && !canvas.canRedo)
        print("PASS oversized paste rejects the whole batch and preserves selection, crop and redo")
    }
}
