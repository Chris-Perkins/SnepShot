import AppKit

@MainActor
struct ImageProjectTests {
    private static func fixture(width: Int, height: Int) -> NSImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 0.5)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.clear(CGRect(x: 0, y: 1, width: width, height: 1))
        return NSImage(cgImage: context.makeImage()!, size: CGSize(width: CGFloat(width) / 2, height: CGFloat(height) / 2))
    }

    static func run() throws {
        let source = EditorSource(fixture(width: 32, height: 32))
        let strip = fixture(width: 1, height: 3)
        let marks = [CGFloat(2), 8].map { x in
            let rect = CGRect(origin: CGPoint(x: x, y: 4), size: strip.size)
            return EditorMark(tool: .image, style: EditorStyle(.image), points: [rect.origin, rect.editorCorners[2]], image: strip)
        }
        let document = EditorDocument(crop: source.bounds, marks: marks)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).snepshot")
        defer { try? FileManager.default.removeItem(at: url) }
        try Project.write(source, document, to: url)
        let (base, restored) = try Project.read(url)

        precondition(EditorSource(base).scale == 2 && restored.crop == source.bounds)
        precondition(restored.marks.map(\.points) == marks.map(\.points))
        precondition(restored.marks.allSatisfy { $0.tool == .image })
        guard let image = restored.marks[0].image else { preconditionFailure("Missing image mark") }
        precondition(image === restored.marks[1].image, "Repeated marks should share the decoded image")
        precondition(image.size == CGSize(width: 0.5, height: 1.5))
        let pixels = NSBitmapImageRep(cgImage: image.cgImage(forProposedRect: nil, context: nil, hints: nil)!)
        precondition(pixels.pixelsWide == 1 && pixels.pixelsHigh == 3)
        precondition(abs(pixels.colorAt(x: 0, y: 0)!.alphaComponent - 0.5) < 0.01)
        precondition(pixels.colorAt(x: 0, y: 1)!.alphaComponent == 0)
        print("PASS project round trip preserves one-pixel Retina marks, shared images and transparency")
    }
}
