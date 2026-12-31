import AppKit

@MainActor
struct PasteDensity {
    static func run() {
        let retina = PasteGeometry.image(CGSize(width: 120, height: 60), .black)
        let bitmap = retina.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        precondition(bitmap.width == 240 && bitmap.height == 120)
        let standard = NSImage(cgImage: bitmap, size: CGSize(width: 240, height: 120))

        func check(_ image: NSImage, points: CGRect, width: Int, height: Int) {
            let base = PasteGeometry.original
            let canvas = EditorCanvas(PasteGeometry.image(base.size, .white))
            precondition(canvas.source.scale == 2)
            precondition(canvas.insertImages([image]))
            precondition(canvas.document.marks.map(\.bounds) == [points])
            precondition(canvas.document.canvasBounds == base.union(points))

            let pixels = canvas.export()!.representations.first as! NSBitmapImageRep
            let top = Int(base.height * 2)
            precondition(pixels.pixelsWide == Int(base.width * 2) && pixels.pixelsHigh == top + height)
            func isBlack(_ x: Int, _ y: Int) -> Bool {
                let color = pixels.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
                return color.alphaComponent > 0.95 && color.redComponent < 0.1 &&
                       color.greenComponent < 0.1 && color.blueComponent < 0.1
            }
            let left = (pixels.pixelsWide - width) / 2
            let row = (0..<pixels.pixelsWide).filter { isBlack($0, top + height / 2) }
            let column = (0..<pixels.pixelsHigh).filter { isBlack(pixels.pixelsWide / 2, $0) }
            precondition(row.elementsEqual(left..<(left + width)))
            precondition(column.elementsEqual(top..<(top + height)))
        }

        check(standard, points: CGRect(x: 60, y: -120, width: 240, height: 120), width: 480, height: 240)
        check(retina, points: PasteGeometry.narrow, width: 240, height: 120)
        print("PASS identical 240 × 120 pixel images at 1x and 2x retain their point sizes on a Retina canvas and export")
    }
}
