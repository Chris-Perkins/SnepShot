import AppKit

@MainActor
struct ImageFilterTests {
    static func image(left: NSColor, right: NSColor) -> NSImage {
        let context = CGContext(data: nil, width: 96, height: 48, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(left.usingColorSpace(.sRGB)!.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 48, height: 48))
        context.setFillColor(right.usingColorSpace(.sRGB)!.cgColor)
        context.fill(CGRect(x: 48, y: 0, width: 48, height: 48))
        return NSImage(cgImage: context.makeImage()!, size: CGSize(width: 96, height: 48))
    }

    static func run() {
        let source = EditorSource(image(left: .green, right: .green))
        let paste = EditorMark(tool: .image, style: EditorStyle(.image),
                               points: [CGPoint(x: 0, y: -48), CGPoint(x: 96, y: 0)], image: image(left: .red, right: .blue))
        var document = EditorDocument(crop: source.bounds, marks: [paste])
        let before = source.render(document)!.representations.first as! NSBitmapImageRep

        var black = EditorStyle(.blur)
        black.redaction = .blackOut
        var blur = EditorStyle(.blur)
        blur.width = 4
        document.marks.append(EditorMark(tool: .blur, style: black, points: [CGPoint(x: 8, y: -40), CGPoint(x: 24, y: -8)]))
        let blurMark = EditorMark(tool: .blur, style: blur, points: [CGPoint(x: 32, y: -40), CGPoint(x: 64, y: -8)])
        document.marks.append(blurMark)
        let after = source.render(document)!.representations.first as! NSBitmapImageRep
        precondition(after.pixelsWide == 96 && after.pixelsHigh == 96)
        for y in 0..<96 {
            for x in 0..<96 {
                let original = before.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
                let filtered = after.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
                if (56..<88).contains(y) && (8..<24).contains(x) {
                    precondition(original.redComponent > 0.9)
                    precondition(filtered.alphaComponent > 0.99 && filtered.redComponent < 0.01 && filtered.greenComponent < 0.01 && filtered.blueComponent < 0.01)
                } else if (56..<88).contains(y) && (32..<64).contains(x) {
                    if x == 47 || x == 48 {
                        precondition(min(original.redComponent, original.blueComponent) < 0.1)
                        precondition(filtered.redComponent > 0.2 && filtered.blueComponent > 0.2 && filtered.greenComponent < 0.1)
                    }
                } else {
                    precondition(filtered == original, "Unexpected change outside filter at (\(x), \(y))")
                }
            }
        }
        print("PASS black out and blur affect only masked pixels on an image pasted below the source")

        let blackout = EditorMark(tool: .blur, style: black, points: [CGPoint(x: 24, y: -32), CGPoint(x: 40, y: -16)])
        for filters in [[blackout, blurMark], [blurMark, blackout]] {
            document.marks = [paste] + filters
            let result = source.render(document)!.representations.first as! NSBitmapImageRep
            for y in 64..<80 {
                for x in 24..<40 {
                    let pixel = result.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
                    precondition(pixel.alphaComponent > 0.99 && pixel.redComponent < 0.01 && pixel.greenComponent < 0.01 && pixel.blueComponent < 0.01,
                                 "Expected opaque black at (\(x), \(y)) with \(filters[0].style.redaction) first")
                }
                let blurred = result.colorAt(x: 47, y: y)!.usingColorSpace(.sRGB)!
                precondition(blurred.redComponent > 0.2 && blurred.blueComponent > 0.2 && blurred.greenComponent < 0.1)
            }
        }
        print("PASS overlapping blackout and blur preserve opaque black in either order")
    }
}
