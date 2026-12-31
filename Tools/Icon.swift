import AppKit

let input = URL(fileURLWithPath: CommandLine.arguments[1])
let directory = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let data = try Data(contentsOf: input)
guard let image = NSBitmapImageRep(data: data)?.cgImage, image.width == image.height, image.width >= 1024 else {
    fatalError("The icon source must be a square PNG at least 1024 pixels wide.")
}
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let suffix = scale == 2 ? "@2x" : ""
        let target = directory.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
        rep.size = NSSize(width: points, height: points)
        try rep.representation(using: .png, properties: [:])!.write(to: target, options: .atomic)
    }
}
