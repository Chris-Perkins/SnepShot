import AppKit

private final class LazyImageProvider: NSObject, NSPasteboardItemDataProvider {
    let png: Data
    let tiff: Data
    private(set) var requests: [NSPasteboard.PasteboardType] = []

    init(png: Data, tiff: Data) {
        self.png = png
        self.tiff = tiff
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        requests.append(type)
        precondition(item.setData(type == .png ? png : tiff, forType: type))
    }
}

@MainActor
struct PasteProvider {
    static func run() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let canvas = EditorCanvas(PasteGeometry.image(PasteGeometry.original.size, .white))
        let png = ClipboardTests.fixture(.png, width: 24)
        let tiff = ClipboardTests.fixture(.tiff, width: 32)
        let malformed = Data("Invalid image".utf8)
        let preferred = LazyImageProvider(png: png, tiff: tiff)
        let fallback = LazyImageProvider(png: malformed, tiff: tiff)
        let invalid = LazyImageProvider(png: malformed, tiff: malformed)

        func write(_ providers: [LazyImageProvider]) {
            let items = providers.map { provider in
                let item = NSPasteboardItem()
                precondition(item.setDataProvider(provider, forTypes: [.png, .tiff]))
                return item
            }
            board.prepareForNewContents(with: [.currentHostOnly])
            precondition(board.writeObjects(items))
            precondition(providers.allSatisfy { $0.requests.isEmpty })
        }

        write([preferred, fallback])
        precondition(canvas.pasteImages(from: board))
        precondition(preferred.requests == [.png])
        precondition(fallback.requests == [.png, .tiff])
        precondition(canvas.selected == 1)
        canvas.undoChange()
        precondition(canvas.document.marks.isEmpty && !canvas.canUndo && canvas.canRedo)

        write([invalid])
        precondition(!canvas.pasteImages(from: board))
        precondition(invalid.requests == [.png, .tiff])
        precondition(canvas.document.marks.isEmpty && !canvas.canUndo && canvas.canRedo)
        canvas.undoChange(true)
        let widths = canvas.document.marks.map { $0.image?.representations.first?.pixelsWide }
        precondition(widths == [24, 32])
        print("PASS lazy private pasteboard PNG preference, TIFF fallback, invalid data and batch undo and redo")
    }
}
