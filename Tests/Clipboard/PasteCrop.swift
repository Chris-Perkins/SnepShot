import AppKit

@MainActor
struct PasteCrop {
    private static let base = CGRect(x: 0, y: 0, width: 320, height: 160)
    private static let first = CGRect(x: 80, y: -80, width: 160, height: 80)
    private static let second = CGRect(x: 120, y: -120, width: 80, height: 40)
    private static let combined = CGRect(x: 0, y: -120, width: 320, height: 280)

    static func run() {
        let canvas = EditorCanvas(PasteGeometry.image(base.size, .white))
        let black = PasteGeometry.image(first.size, .black)
        let red = PasteGeometry.image(second.size, .red)
        let viewport = NSScrollView(frame: CGRect(x: 0, y: 0, width: 800, height: 420))
        viewport.documentView = canvas
        canvas.changeZoom(2)
        precondition(canvas.insertImages([black, red]))
        precondition(canvas.zoom == viewport.contentSize.height / combined.height)
        canvas.changeZoom(2)
        precondition(canvas.zoom == 2 && canvas.bounds.height >= combined.height * canvas.zoom)

        func checkOriginal() {
            precondition(canvas.cropSession == nil && canvas.cropSelection == nil)
            precondition(canvas.source.bounds == base && canvas.document.crop == base)
            precondition(canvas.document.canvasBounds == combined && canvas.document.frame == combined)
            precondition(canvas.document.marks.map(\.bounds) == [first, second])
            precondition(canvas.document.marks[0].image === black && canvas.document.marks[1].image === red)
        }

        checkOriginal()
        canvas.choose(.crop)
        precondition(canvas.cropSelection == combined)
        canvas.setCropRatio(2)
        let selection = CGRect(x: 0, y: -60, width: 320, height: 160)
        precondition(canvas.cropSelection == selection)
        precondition(canvas.resizeImage(width: 320, height: nil, flatten: true))
        precondition(canvas.document.marks.isEmpty)
        canvas.cancel()
        checkOriginal()
        canvas.undoChange()
        precondition(canvas.document.marks.isEmpty && !canvas.canUndo)
        canvas.undoChange(true)
        checkOriginal()

        canvas.choose(.crop)
        canvas.setCropRatio(2)
        canvas.applyCrop()
        let clipped = CGRect(x: 80, y: 0, width: 160, height: 60)
        precondition(canvas.document.crop == base && canvas.document.canvasBounds == base)
        precondition(canvas.document.marks.map(\.bounds) == [clipped])
        precondition(canvas.document.marks[0].image?.size == clipped.size)
        let output = canvas.export()!.representations.first as! NSBitmapImageRep
        precondition(output.pixelsWide == 640 && output.pixelsHigh == 320)
        checkPixel(output, x: 320, y: 190, color: .white)
        checkPixel(output, x: 320, y: 210, color: .black)
        canvas.undoChange()
        checkOriginal()

        canvas.choose(.crop)
        canvas.setCropRatio(8)
        canvas.applyCrop()
        precondition(canvas.document.canvasBounds == CGRect(x: 0, y: 0, width: 320, height: 40))
        precondition(canvas.document.marks.isEmpty)
        canvas.undoChange()
        checkOriginal()

        for flatten in [false, true] {
            precondition(canvas.resizeImage(width: 320, height: nil, flatten: flatten))
            precondition(canvas.document.canvasBounds == CGRect(x: 0, y: 0, width: 160, height: 140))
            if flatten {
                precondition(canvas.document.marks.isEmpty)
            } else {
                let resized = [CGRect(x: 40, y: 20, width: 80, height: 40), CGRect(x: 60, y: 0, width: 40, height: 20)]
                precondition(canvas.document.marks.map(\.bounds) == resized)
                precondition(canvas.document.marks[0].image === black && canvas.document.marks[1].image === red)
            }
            let source = canvas.source.image.representations.first as! NSBitmapImageRep
            checkPixel(source, x: 160, y: 200, color: flatten ? .black : .white)
            checkPixel(source, x: 160, y: 260, color: flatten ? .red : .white)
            let resized = canvas.export()!.representations.first as! NSBitmapImageRep
            precondition(resized.pixelsWide == 320 && resized.pixelsHigh == 280)
            checkPixel(resized, x: 160, y: 80, color: .white)
            checkPixel(resized, x: 160, y: 200, color: .black)
            checkPixel(resized, x: 160, y: 260, color: .red)
            canvas.undoChange()
            checkOriginal()
        }
        print("PASS zoomed paste, crop cancellation, clipping, editable resize and flatten below the source")
    }

    private static func checkPixel(_ bitmap: NSBitmapImageRep, x: Int, y: Int, color: NSColor) {
        let actual = bitmap.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
        let expected = color.usingColorSpace(.sRGB)!
        precondition(actual.alphaComponent > 0.95 && abs(actual.redComponent - expected.redComponent) < 0.1 &&
                     abs(actual.greenComponent - expected.greenComponent) < 0.1 && abs(actual.blueComponent - expected.blueComponent) < 0.1,
                     "Unexpected pixel at (\(x), \(y))")
    }
}
