import AppKit
import CoreImage

extension NSColor {
    convenience init(sidebarRGB value: Int) {
        self.init(srgbRed: CGFloat(value >> 16) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}

final class BackgroundPicture {
    private static let directory = Media.root.deletingLastPathComponent().appendingPathComponent("Wallpapers", isDirectory: true)
    private static let context = CIContext(options: [.cacheIntermediates: false])

    let name: String
    let key: String
    let file: URL?
    private let render: () -> NSImage?
    private(set) var loaded: NSImage?

    init(_ name: String, key: String, file: URL? = nil, render: @escaping () -> NSImage?) {
        self.name = name
        self.key = key
        self.file = file
        self.render = render
    }

    var image: NSImage? {
        if loaded == nil { loaded = render() }
        return loaded
    }

    static func wallpapers() -> [BackgroundPicture] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey], options: .skipsHiddenFiles)) ?? []
        let local = urls.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { url -> BackgroundPicture? in
            guard url.pathExtension == "png", (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == false else { return nil }
            return wallpaper(url)
        }
        return [BackgroundPicture("Coast", key: "coast") { coast }] + local
    }

    private static func wallpaper(_ url: URL) -> BackgroundPicture {
        BackgroundPicture("Wallpaper", key: url.lastPathComponent, file: url) { NSImage(contentsOf: url) }
    }

    static func add(_ image: NSImage) throws -> BackgroundPicture {
        let url = directory.appendingPathComponent(UUID().uuidString + ".png")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url, options: .atomic)
        let picture = wallpaper(url)
        picture.loaded = image
        return picture
    }

    func blurred(crop: CGRect? = nil, dark: Bool = false) -> BackgroundPicture {
        let prefix = dark ? "Dark Blurred" : "Blurred"
        return BackgroundPicture("\(prefix) \(name)", key: "\(prefix)-\(key)") { [self] in
            guard let image, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            let source = CIImage(cgImage: cg)
            let region = crop.map { $0.applying(CGAffineTransform(scaleX: source.extent.width / image.size.width, y: source.extent.height / image.size.height)) } ?? source.extent
            let scale = min(1, 1024 / max(region.width, region.height))
            let patch = source.cropped(to: region).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let result = patch.clampedToExtent().applyingGaussianBlur(sigma: min(patch.extent.width, patch.extent.height) * 0.055)
            let output = dark ? result.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -2]) : result
            guard let raster = Self.context.createCGImage(output, from: patch.extent) else { return nil }
            return NSImage(cgImage: raster, size: .zero)
        }
    }

    private static let coast = NSImage(size: CGSize(width: 1920, height: 1200), flipped: false) { rect in
        let sky = [0xffc98b, 0xb3a1a2, 0x53688a, 0x34517d].map(NSColor.init(sidebarRGB:))
        NSGradient(colors: sky)?.draw(in: CGRect(x: 0, y: 500, width: rect.width, height: 700), angle: 70)
        NSGradient(starting: NSColor(sidebarRGB: 0x34465d), ending: NSColor(sidebarRGB: 0xe4b69a))?.draw(in: CGRect(x: 0, y: 0, width: rect.width, height: 540), angle: 95)
        for layer in 0..<3 {
            let ridge = NSBezierPath()
            ridge.move(to: CGPoint(x: 0, y: 540))
            for x in stride(from: CGFloat(0), through: rect.width, by: 2) {
                let phase = x + CGFloat(layer * 165)
                let height = 72 * cos(phase * 0.0032) + 34 * sin(phase * 0.011) + 7 * sin(phase * 0.085)
                ridge.line(to: CGPoint(x: x, y: 690 - 53 * CGFloat(layer) + height))
            }
            ridge.line(to: CGPoint(x: rect.width, y: 540))
            NSColor(sidebarRGB: [0x96674b, 0x664536, 0x362d34][layer]).setFill()
            ridge.fill()
        }
        for i in 1...850 {
            let t = CGFloat(i)
            let y = 260 + 257 * sin(t * 1.337)
            let x = 960 + 970 * cos(t * 3.271)
            let width = 66 + 58 * cos(t * 0.72)
            let color = NSColor(sidebarRGB: i % 3 == 0 ? 0xffddad : 0x435d78)
            color.withAlphaComponent(0.32).setFill()
            NSBezierPath(ovalIn: CGRect(x: x, y: y, width: width, height: 2 + width / 30)).fill()
        }
        for i in 1...56 {
            let t = CGFloat(i)
            let x = 960 + 970 * cos(t * 1.91)
            let y = 218 + 245 * sin(t * 2.38)
            let radius = (580 - y) * (0.11 + 0.1 * sin(t * 4.22))
            let rock = NSBezierPath(ovalIn: CGRect(x: x, y: y - radius / 2, width: radius * 2, height: radius))
            NSGradient(starting: NSColor(sidebarRGB: 0x121925), ending: NSColor(sidebarRGB: 0x554946))?.draw(in: rock, angle: 120)
        }
        return true
    }
}
