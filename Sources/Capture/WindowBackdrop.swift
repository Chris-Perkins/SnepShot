import AppKit

enum WindowBackdrop {
    static func apply(_ image: NSImage, screen: NSScreen) -> NSImage {
        let mode = prefs.string(forKey: "windowBackground") ?? "transparent"
        guard mode != "transparent", image.size.width > 0, image.size.height > 0,
              let window = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        let padding = CGFloat(max(0, prefs.object(forKey: "windowPadding") as? Int ?? 20))
        let size = CGSize(width: image.size.width + 2 * padding, height: image.size.height + 2 * padding)
        let width = (size.width * CGFloat(window.width) / image.size.width).rounded()
        let height = (size.height * CGFloat(window.height) / image.size.height).rounded()
        guard width * height <= 150_000_000,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        switch mode {
        case "white", "black":
            context.setFillColor(mode == "white" ? NSColor.white.cgColor : NSColor.black.cgColor)
            context.fill(bounds)
        case "gradient", "desktop", "custom":
            let colors = [NSColor(srgbRed: 0.24, green: 0.71, blue: 0.99, alpha: 1).cgColor,
                          NSColor(srgbRed: 0.29, green: 0.22, blue: 0.76, alpha: 1).cgColor]
            guard let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil) else { return image }
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: height), end: CGPoint(x: width, y: 0), options: [])
            let url: URL?
            switch mode {
            case "desktop": url = NSWorkspace.shared.desktopImageURL(for: screen)
            case "custom": url = LocalFiles.windowImage
            default: url = nil
            }
            if let url, LocalFiles.isLocal(url), let background = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                let scale = max(width / CGFloat(background.width), height / CGFloat(background.height))
                let w = CGFloat(background.width) * scale
                let h = CGFloat(background.height) * scale
                context.interpolationQuality = .high
                context.draw(background, in: CGRect(x: (width - w) / 2, y: (height - h) / 2, width: w, height: h))
            }
        default: return image
        }
        context.draw(window, in: bounds.insetBy(dx: (width - CGFloat(window.width)) / 2, dy: (height - CGFloat(window.height)) / 2))
        guard let result = context.makeImage() else { return image }
        return NSImage(cgImage: result, size: size)
    }
}
