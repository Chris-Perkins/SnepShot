import AppKit

@main
@MainActor
struct EditorCropTests {
    static let bounds = CGRect(x: 0, y: 0, width: 288, height: 180)
    static let mark = CGRect(x: 96, y: 40, width: 40, height: 40)

    static func main() {
        _ = NSApplication.shared
        checkRatios()
        checkTransforms()
        checkResize(width: 240, height: nil, flatten: false, expected: CGRect(x: 36, y: 20, width: 20, height: 20))
        checkResize(width: 480, height: 180, flatten: false, expected: CGRect(x: 72, y: 20, width: 40, height: 20))
        checkResize(width: 240, height: 180, flatten: true, expected: CGRect(x: 36, y: 20, width: 20, height: 20))
        print("PASS crop ratios, transforms, cancel, apply, undo, redo, resize, flatten and Retina export")
    }

    static func makeCanvas() -> EditorCanvas {
        let context = CGContext(data: nil, width: 576, height: 360, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: 2, y: 2)
        context.setFillColor(NSColor.white.cgColor)
        context.fill(bounds)
        context.setFillColor(NSColor.black.cgColor)
        context.fill(mark)
        let canvas = EditorCanvas(NSImage(cgImage: context.makeImage()!, size: bounds.size))
        var style = EditorStyle(.rectangle)
        style.filled = true
        style.color = .red
        style.width = 8
        let rectangle = EditorMark(tool: .rectangle, style: style, points: [mark.origin, CGPoint(x: mark.maxX, y: mark.maxY)])
        canvas.restore(EditorDocument(crop: bounds, marks: [rectangle]))
        canvas.choose(.pen)
        return canvas
    }

    static func checkSize(_ image: NSImage, _ width: Int, _ height: Int) {
        let pixels = image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        precondition(pixels.width == width && pixels.height == height, "Expected \(width) × \(height), got \(pixels.width) × \(pixels.height)")
        precondition(image.size == CGSize(width: CGFloat(width) / 2, height: CGFloat(height) / 2))
    }

    static func checkInk(_ image: NSImage, in rect: CGRect, red: Bool) {
        let bitmap = NSBitmapImageRep(cgImage: image.cgImage(forProposedRect: nil, context: nil, hints: nil)!)
        let color = bitmap.colorAt(x: Int(rect.midX * 2), y: bitmap.pixelsHigh - 1 - Int(rect.midY * 2))!.usingColorSpace(.sRGB)!
        precondition(color.alphaComponent > 0.95 && color.greenComponent < 0.1 && color.blueComponent < 0.1)
        precondition(red ? color.redComponent > 0.9 : color.redComponent < 0.1)
    }

    static func checkOriginal(_ canvas: EditorCanvas) {
        precondition(canvas.cropSession == nil && canvas.cropSelection == nil && !canvas.canUndo)
        precondition(canvas.document.crop == bounds && canvas.document.transformedSource == nil)
        precondition(canvas.document.marks.count == 1 && canvas.document.marks[0].bounds == mark)
        precondition(canvas.document.marks[0].style.width == 8)
        checkSize(canvas.export()!, 576, 360)
    }

    static func checkRatios() {
        let canvas = makeCanvas()
        canvas.choose(.crop)
        canvas.setCropRatio(1)
        canvas.setCropRatio(nil)
        precondition(canvas.cropSelection == bounds && canvas.cropSession?.ratio == nil)
        let freeform = canvas.cropSession!.dragged(CGPoint(x: 40, y: 30), anchor: CGPoint(x: 153, y: 117),
                                                  before: nil, handle: nil, bounds: bounds, zoom: 1, flags: [])
        precondition(freeform == CGRect(x: 40, y: 30, width: 113, height: 87))
        canvas.cancel()
        checkOriginal(canvas)

        let sizes: [(CGFloat, Int, Int)] = [
            (bounds.width / bounds.height, 576, 360), (1, 360, 360), (5 / 4, 450, 360), (7 / 5, 504, 360),
            (4 / 3, 480, 360), (3 / 2, 540, 360), (16 / 9, 576, 324), (2, 576, 288), (1 / 2, 180, 360)
        ]
        for (ratio, width, height) in sizes {
            canvas.choose(.crop)
            canvas.setCropRatio(ratio)
            let selection = canvas.cropSelection!
            precondition(canvas.cropSession?.ratio == ratio && abs(selection.width / selection.height - ratio) < 0.000001)
            precondition(selection.midX == bounds.midX && selection.midY == bounds.midY)
            canvas.applyCrop()
            precondition(canvas.tool == .pen && canvas.cropSession == nil && canvas.cropSelection == nil)
            precondition(canvas.document.marks[0].bounds == mark)
            checkSize(canvas.source.image, 576, 360)
            checkSize(canvas.export()!, width, height)
            canvas.undoChange()
            checkOriginal(canvas)
        }
    }

    static func checkTransforms() {
        let cases: [(EditorTransform, CGPoint)] = [
            (.left, CGPoint(x: 100, y: 96)), (.right, CGPoint(x: 40, y: 152)),
            (.horizontal, CGPoint(x: 152, y: 40)), (.vertical, CGPoint(x: 96, y: 100))
        ]
        for (transform, origin) in cases {
            let canvas = makeCanvas()
            canvas.choose(.crop)
            canvas.setCropRatio(4 / 3)
            canvas.transformImage(transform)
            let rotated = transform == .left || transform == .right
            let crop = rotated ? CGRect(x: 0, y: 24, width: 180, height: 240) : CGRect(x: 24, y: 0, width: 240, height: 180)
            let moved = CGRect(origin: origin, size: mark.size)
            precondition(canvas.cropSelection == crop && canvas.cropSession?.ratio == crop.width / crop.height)
            precondition(canvas.document.marks[0].bounds == moved && !canvas.canUndo)
            checkSize(canvas.source.image, rotated ? 360 : 576, rotated ? 576 : 360)
            checkInk(canvas.source.image, in: moved, red: false)
            canvas.applyCrop()
            precondition(canvas.document.crop == crop && canvas.canUndo)
            canvas.undoChange()
            checkOriginal(canvas)
            canvas.undoChange(true)
            precondition(canvas.document.crop == crop && canvas.document.marks[0].bounds == moved)
            let output = canvas.export()!
            checkSize(output, rotated ? 360 : 480, rotated ? 480 : 360)
            checkInk(output, in: moved.offsetBy(dx: -crop.minX, dy: -crop.minY), red: true)
        }
    }

    static func checkResize(width: Int, height: Int?, flatten: Bool, expected: CGRect) {
        let canvas = makeCanvas()
        canvas.choose(.crop)
        canvas.transformImage(.left)
        precondition(canvas.resizeImage(width: 180, height: nil, flatten: true))
        canvas.cancel()
        precondition(canvas.tool == .pen && !canvas.canRedo)
        checkOriginal(canvas)

        canvas.choose(.crop)
        canvas.setCropRatio(4 / 3)
        precondition(canvas.resizeImage(width: CGFloat(width), height: height.map { CGFloat($0) }, flatten: flatten))
        precondition(canvas.cropSelection == canvas.source.bounds && canvas.cropSession?.ratio == nil && !canvas.canUndo)
        checkSize(canvas.source.image, width, 180)
        checkInk(canvas.source.image, in: expected, red: flatten)
        let output = canvas.export()!
        precondition(canvas.cropSession == nil && canvas.canUndo && canvas.document.outputWidth == nil)
        checkSize(output, width, 180)
        checkInk(output, in: expected, red: true)
        canvas.undoChange()
        checkOriginal(canvas)
        canvas.undoChange(true)
        checkSize(canvas.export()!, width, 180)
        if flatten {
            precondition(canvas.document.marks.isEmpty)
        } else {
            precondition(canvas.document.marks.count == 1)
            let rectangle = canvas.document.marks[0]
            precondition(rectangle.tool == .rectangle && rectangle.bounds == expected && rectangle.style.width == 4)
        }
    }
}
