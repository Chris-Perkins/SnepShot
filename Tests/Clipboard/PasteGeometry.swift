import AppKit

@MainActor
struct PasteGeometry {
    static let original = CGRect(x: 0, y: 0, width: 360, height: 226)
    static let narrow = CGRect(x: 120, y: -60, width: 120, height: 60)
    static let wide = CGRect(x: -65, y: -184, width: 490, height: 124)

    static func run() throws {
        _ = NSApplication.shared
        let canvas = EditorCanvas(image(original.size, .white))
        canvas.insert(image(narrow.size, .black))
        precondition(canvas.tool == .rectangle && canvas.selected == 0)
        check(canvas, marks: [narrow])

        canvas.insert(image(wide.size, .red))
        precondition(canvas.tool == .rectangle && canvas.selected == 1)
        check(canvas, marks: [narrow, wide])

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).snepshot")
        defer { try? FileManager.default.removeItem(at: url) }
        try Project.write(canvas.source, canvas.document, to: url)
        let (base, document) = try Project.read(url)
        let reopened = EditorCanvas(base)
        reopened.restore(document)
        check(reopened, marks: [narrow, wide])

        canvas.deleteSelected()
        precondition(canvas.selected == nil)
        check(canvas, marks: [narrow])
        canvas.undoChange()
        check(canvas, marks: [narrow, wide])
        canvas.undoChange()
        check(canvas, marks: [narrow])
        canvas.undoChange()
        check(canvas, marks: [])
        precondition(!canvas.canUndo && canvas.canRedo)
        canvas.undoChange(true)
        check(canvas, marks: [narrow])
        canvas.undoChange(true)
        check(canvas, marks: [narrow, wide])
        canvas.undoChange(true)
        check(canvas, marks: [narrow])
        precondition(!canvas.canRedo)
        print("PASS stacked paste placement, selection, Retina export, project round trip, deletion, undo and redo")
    }

    static func image(_ size: CGSize, _ color: NSColor) -> NSImage {
        let context = CGContext(data: nil, width: Int(size.width * 2), height: Int(size.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(color.usingColorSpace(.sRGB)!.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        return NSImage(cgImage: context.makeImage()!, size: size)
    }

    static func check(_ canvas: EditorCanvas, marks: [CGRect]) {
        let document = canvas.document
        let bounds = marks.reduce(original) { $0.union($1) }
        precondition(document.crop == original && canvas.source.bounds == original)
        precondition(document.marks.map(\.bounds) == marks)
        precondition(document.marks.allSatisfy { $0.tool == .image && $0.image?.size == $0.bounds.size })
        precondition(document.canvasBounds == bounds && document.frame == bounds)
        let output = canvas.export()!
        let pixels = output.representations.first as! NSBitmapImageRep
        precondition(output.size == bounds.size)
        precondition(pixels.pixelsWide == Int(bounds.width * 2) && pixels.pixelsHigh == Int(bounds.height * 2))
        for (rect, fill) in zip([original] + marks, [NSColor.white, .black, .red]) {
            let expected = fill.usingColorSpace(.sRGB)!
            for point in rect.insetBy(dx: 2, dy: 2).editorCorners {
                let x = Int((point.x - bounds.minX) * 2)
                let y = Int((bounds.maxY - point.y) * 2)
                let color = pixels.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
                precondition(color.alphaComponent > 0.95)
                precondition(abs(color.redComponent - expected.redComponent) < 0.1)
                precondition(abs(color.greenComponent - expected.greenComponent) < 0.1, "expected \(expected), got \(color)")
                precondition(abs(color.blueComponent - expected.blueComponent) < 0.1)
            }
        }
    }
}
