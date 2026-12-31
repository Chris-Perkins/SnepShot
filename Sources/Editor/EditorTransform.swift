import AppKit

enum EditorTransform: String, CaseIterable {
    case right = "Rotate Right   ⌘R"
    case left = "Rotate Left   ⇧⌘L"
    case horizontal = "Flip Horizontally"
    case vertical = "Flip Vertically"

    func mapping(_ size: CGSize) -> CGAffineTransform {
        switch self {
        case .right: return CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: size.width)
        case .left: return CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: size.height, ty: 0)
        case .horizontal: return CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: size.width, ty: 0)
        case .vertical: return CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: size.height)
        }
    }

    func render(_ image: NSImage) -> NSImage? {
        guard let input = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let pixels = CGSize(width: input.width, height: input.height)
        let transform = mapping(pixels)
        let bounds = CGRect(origin: .zero,size: pixels)
        let output = bounds.applying(transform).standardized
        guard let context = CGContext(data: nil, width: Int(output.width), height: Int(output.height), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .none
        context.concatenate(transform)
        context.draw(input, in: bounds)
        guard let cg = context.makeImage() else { return nil }
        return NSImage(cgImage: cg, size: CGRect(origin: .zero, size: image.size).applying(mapping(image.size)).standardized.size)
    }
}
