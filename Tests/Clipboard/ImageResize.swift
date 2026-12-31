import AppKit

@MainActor
struct ImageResizeTests {
    static func run() {
        let context = CGContext(data: nil, width: 32, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let corners: [(Int, Int, NSColor)] = [(8, 0, .red), (31, 0, .green), (31, 7, .blue), (8, 7, .yellow)]
        for (x, y, color) in corners {
            context.setFillColor(color.usingColorSpace(.sRGB)!.cgColor)
            context.fill(CGRect(x: x, y: y, width: 1, height: 1))
        }
        let image = NSImage(cgImage: context.makeImage()!, size: CGSize(width: 16, height: 8))
        let mark = EditorMark(tool: .image, style: EditorStyle(.image), points: [CGPoint(x: -8, y: -8), CGPoint(x: 8, y: 0)], image: image)
        checkResize(mark)
        checkCrop(mark)
        print("PASS pasted image corner resizing, aspect ratio, minimum size and Retina crop pixels")
    }

    static func checkResize(_ mark: EditorMark) {
        let targets = CGRect(x: -16, y: -16, width: 32, height: 24).editorCorners
        for (handle, target) in targets.enumerated() {
            let opposite = (handle + 2) % 4
            let anchor = mark.handles[opposite]
            let free = mark.resizedImageRect(handle: handle, toward: target, proportional: false)
            precondition(free.editorCorners[handle] == target && free.editorCorners[opposite] == anchor)
            let locked = mark.resizedImageRect(handle: handle, toward: target, proportional: true)
            precondition(locked.size == CGSize(width: 24, height: 12) && locked.editorCorners[opposite] == anchor)
            let crossed = mark.resizedImageRect(handle: handle, toward: targets[opposite], proportional: true)
            precondition(crossed.size == CGSize(width: 1, height: 0.5) && crossed.editorCorners[opposite] == anchor)
        }
        let minimum = mark.resizedImageRect(handle: 2, toward: CGPoint(x: -10, y: -10), proportional: false)
        precondition(minimum == CGRect(x: -8, y: -8, width: 0.5, height: 0.5))
    }

    static func checkCrop(_ mark: EditorMark) {
        var resized = mark
        let frame = mark.resizedImageRect(handle: 2, toward: CGPoint(x: 16, y: 8), proportional: false)
        resized.points = [frame.origin, frame.editorCorners[2]]
        precondition(resized.croppedImage(to: frame)?.image === mark.image)
        precondition(resized.croppedImage(to: frame.offsetBy(dx: frame.width, dy: 0)) == nil)
        let crop = CGRect(x: -2, y: -12, width: 24, height: 12)
        guard let clipped = resized.croppedImage(to: crop), let image = clipped.image else {
            preconditionFailure("Expected a partial crop of the resized image")
        }
        precondition(clipped.bounds == CGRect(x: -2, y: -8, width: 18, height: 8))
        precondition(image.size == CGSize(width: 12, height: 4))
        let pixels = NSBitmapImageRep(cgImage: image.cgImage(forProposedRect: nil, context: nil, hints: nil)!)
        precondition(pixels.pixelsWide == 24 && pixels.pixelsHigh == 8)
        let reference = NSBitmapImageRep(cgImage: mark.image!.cgImage(forProposedRect: nil, context: nil, hints: nil)!)
        let expected = [(0, 0), (23, 0), (23, 7), (0, 7)].map { x, y in
            (x, y, reference.colorAt(x: x + 8, y: y + 8)!)
        }
        for (x, y, color) in expected {
            let actual = pixels.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
            let target = color.usingColorSpace(.sRGB)!
            precondition(actual.alphaComponent > 0.99 && abs(actual.redComponent - target.redComponent) < 0.01 &&
                         abs(actual.greenComponent - target.greenComponent) < 0.01 && abs(actual.blueComponent - target.blueComponent) < 0.01,
                         "Wrong cropped pixel at (\(x), \(y))")
        }
    }
}
