import AppKit

@MainActor
struct PasteTransforms {
    static func run() {
        let source = CGRect(x: 0, y: 0, width: 160, height: 96)
        let rotated = CGRect(x: 0, y: 0, width: 96, height: 160)
        let pasted = CGRect(x: 40, y: -40, width: 80, height: 40)
        let cases: [(EditorTransform, CGRect, CGRect, Int)] = [
            (.left, rotated, CGRect(x: 96, y: 40, width: 40, height: 80), 1),
            (.right, rotated, CGRect(x: -40, y: 40, width: 40, height: 80), 3),
            (.horizontal, source, pasted, 1),
            (.vertical, source, CGRect(x: 40, y: 96, width: 80, height: 40), 3)
        ]
        for (transform, base, layer, blackCorner) in cases {
            let canvas = EditorCanvas(image(source.size, .green))
            canvas.insert(image(pasted.size, .red))
            check(canvas, source, pasted, blackCorner: 0)
            canvas.transformImage(transform)
            check(canvas, base, layer, blackCorner: blackCorner)
            canvas.undoChange()
            check(canvas, source, pasted, blackCorner: 0)
            canvas.undoChange(true)
            check(canvas, base, layer, blackCorner: blackCorner)
        }
        print("PASS rotations and flips preserve pasted image placement and orientation through Retina export, undo and redo")
    }

    private static func image(_ size: CGSize, _ color: NSColor) -> NSImage {
        let context = CGContext(data: nil, width: Int(size.width * 2), height: Int(size.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: 2, y: 2)
        context.setFillColor(color.cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        context.setFillColor(NSColor.black.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 12, height: 12))
        return NSImage(cgImage: context.makeImage()!, size: size)
    }

    private static func check(_ canvas: EditorCanvas, _ source: CGRect, _ pasted: CGRect, blackCorner: Int) {
        let document = canvas.document
        let frame = source.union(pasted)
        precondition(canvas.source.bounds == source && document.crop == source)
        precondition(document.marks.count == 1 && document.marks[0].bounds == pasted)
        precondition(document.marks[0].tool == .image && document.marks[0].image?.size == pasted.size)
        precondition(document.canvasBounds == frame && document.frame == frame)
        let output = canvas.export()!
        let pixels = output.representations.first as! NSBitmapImageRep
        precondition(output.size == frame.size)
        precondition(pixels.pixelsWide == Int(frame.width * 2) && pixels.pixelsHigh == Int(frame.height * 2))
        for (rect, fill) in [(source, NSColor.green), (pasted, NSColor.red)] {
            for (index, point) in rect.insetBy(dx: 6, dy: 6).editorCorners.enumerated() {
                let x = Int((point.x - frame.minX) * 2)
                let y = Int((frame.maxY - point.y) * 2)
                let actual = pixels.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
                let expected = (index == blackCorner ? NSColor.black : fill).usingColorSpace(.sRGB)!
                precondition(actual.alphaComponent > 0.95 && abs(actual.redComponent - expected.redComponent) < 0.1 &&
                             abs(actual.greenComponent - expected.greenComponent) < 0.1 && abs(actual.blueComponent - expected.blueComponent) < 0.1,
                             "Wrong transformed pixel at (\(x), \(y)) in \(frame)")
            }
        }
    }
}
