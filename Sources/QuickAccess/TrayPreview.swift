import AppKit
import CoreImage

final class TrayPreview: NSView {
    private let photo = CALayer()
    private let frost = CALayer()
    private let wash = CALayer()
    private var blurTask: Task<Void, Never>?
    private nonisolated static let context = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, .cacheIntermediates: false])

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for surface in [photo, frost, wash] {
            surface.contentsGravity = .resizeAspectFill
            surface.masksToBounds = true
            layer?.addSublayer(surface)
        }
        let hoverBrightness: CGFloat = 0.5
        let whiteTint: CGFloat = 0.09
        let opacity = 1 - hoverBrightness * (1 - whiteTint)
        wash.backgroundColor = NSColor(white: hoverBrightness * whiteTint / opacity, alpha: opacity).cgColor
        frost.opacity = 0
        wash.opacity = 0
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for surface in [photo, frost, wash] { surface.frame = bounds }
        CATransaction.commit()
    }

    func clear() {
        blurTask?.cancel()
        blurTask = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        photo.contents = nil
        frost.contents = nil
        CATransaction.commit()
    }

    func display(_ image: CGImage) {
        blurTask?.cancel()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        photo.contents = image
        frost.contents = nil
        CATransaction.commit()
        let scale = min(CGFloat(image.width) / bounds.width, CGFloat(image.height) / bounds.height)
        let crop = CGRect(x: (CGFloat(image.width) - bounds.width * scale) / 2, y: (CGFloat(image.height) - bounds.height * scale) / 2,
                          width: bounds.width * scale, height: bounds.height * scale)
        blurTask = Task { @MainActor [weak self] in
            let blurred = await Self.blurred(image, radius: max(1, scale * 8), crop: crop)
            guard !Task.isCancelled else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self?.frost.contents = blurred
            CATransaction.commit()
        }
    }

    private nonisolated static func blurred(_ image: CGImage, radius: CGFloat, crop: CGRect) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let source = CIImage(cgImage: image)
        let average = source.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: crop)])
        let blur = source.clampedToExtent().applyingGaussianBlur(sigma: radius)
        let output = blur.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: average.clampedToExtent(), kCIInputTimeKey: 0.625])
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.32])
        return context.createCGImage(output, from: source.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    func hover(_ over: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.14)
        frost.opacity = over ? 1 : 0
        wash.opacity = over ? 1 : 0
        CATransaction.commit()
    }
}

final class TrayButton: NSButton {
    private let perform: (TrayButton) -> Void
    private var hovering = false
    private let glyph: NSImage?
    private let icon: String?
    private let glyphSize: CGFloat

    init(_ label: String, icon: String? = nil, size: CGFloat = 10, run: @escaping (TrayButton) -> Void) {
        perform = run
        self.icon = icon
        glyph = icon.map { symbol($0, size, weight: .bold) }
        glyphSize = size
        let width: CGFloat = icon == nil ? (label == "Copy" ? 52 : 50) : 22
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: icon == nil ? 27 : 22))
        title = label
        if icon != nil { toolTip = label }
        setAccessibilityLabel(label)
        isBordered = false
        focusRingType = .none
        target = self
        action = #selector(invoke)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func invoke() { perform(self) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 1, alpha: isHighlighted ? 0.60 : hovering ? 1 : 0.77).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        if icon == "pin.fill" {
            let pin = NSBezierPath()
            pin.move(to: NSPoint(x: 6.5, y: 15.5))
            pin.line(to: NSPoint(x: 8.8, y: 12))
            pin.line(to: NSPoint(x: 7.1, y: 10.3))
            pin.curve(to: NSPoint(x: 10.3, y: 9.3), controlPoint1: NSPoint(x: 6.1, y: 9.3), controlPoint2: NSPoint(x: 8.9, y: 8.5))
            pin.line(to: NSPoint(x: 12.4, y: 6.8))
            pin.curve(to: NSPoint(x: 13.7, y: 6.8), controlPoint1: NSPoint(x: 12.7, y: 6.4), controlPoint2: NSPoint(x: 13.3, y: 6.4))
            pin.line(to: NSPoint(x: 15.2, y: 8.3))
            pin.curve(to: NSPoint(x: 15.2, y: 9.6), controlPoint1: NSPoint(x: 15.6, y: 8.7), controlPoint2: NSPoint(x: 15.6, y: 9.3))
            pin.line(to: NSPoint(x: 12.7, y: 11.7))
            pin.curve(to: NSPoint(x: 11.7, y: 14.9), controlPoint1: NSPoint(x: 13.5, y: 13.1), controlPoint2: NSPoint(x: 12.7, y: 15.9))
            pin.line(to: NSPoint(x: 10, y: 13.2))
            pin.close()
            NSColor.black.setFill()
            pin.fill()
        } else if icon == "pencil" {
            let shape = NSBezierPath()
            shape.move(to: NSPoint(x: 6.5, y: 15.5))
            shape.line(to: NSPoint(x: 8, y: 10.5))
            shape.line(to: NSPoint(x: 12, y: 6.5))
            shape.curve(to: NSPoint(x: 13, y: 6.5), controlPoint1: NSPoint(x: 12.3, y: 6.2), controlPoint2: NSPoint(x: 12.7, y: 6.2))
            shape.line(to: NSPoint(x: 15.5, y: 9))
            shape.curve(to: NSPoint(x: 15.5, y: 10), controlPoint1: NSPoint(x: 15.8, y: 9.3), controlPoint2: NSPoint(x: 15.8, y: 9.7))
            shape.line(to: NSPoint(x: 11.5, y: 14))
            shape.close()
            shape.move(to: NSPoint(x: 8.4, y: 11.2))
            shape.line(to: NSPoint(x: 7.8, y: 13.1))
            shape.line(to: NSPoint(x: 8.9, y: 14.2))
            shape.line(to: NSPoint(x: 10.8, y: 13.6))
            shape.close()
            shape.windingRule = .evenOdd
            NSColor(white: 0.08, alpha: 1).setFill()
            shape.fill()
        } else if let glyph {
            let scale = glyphSize / max(glyph.size.width, glyph.size.height)
            let rect = NSRect(x: bounds.midX - glyph.size.width * scale / 2, y: bounds.midY - glyph.size.height * scale / 2,
                              width: glyph.size.width * scale, height: glyph.size.height * scale)
            let context = NSGraphicsContext.current?.cgContext
            context?.beginTransparencyLayer(auxiliaryInfo: nil)
            glyph.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NSColor(white: 0.08, alpha: 1).setFill()
            bounds.fill(using: .sourceIn)
            context?.endTransparencyLayer()
        } else {
            let text = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium),
                                                                       .foregroundColor: NSColor(white: 0.13, alpha: 1)])
            let size = text.size()
            text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: floor((bounds.height - size.height) / 2) - 0.5))
        }
    }
}

final class RecordingStrip: NSView {
    private var showsCamera = false
    private let duration = NSTextField(labelWithString: "")
    private let fileSize = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.20, alpha: 0.25).cgColor
        for field in [duration, fileSize] {
            field.font = .systemFont(ofSize: 11, weight: .medium)
            field.textColor = .white
            addSubview(field)
        }
        duration.frame = NSRect(x: 32, y: 5, width: 85, height: 16)
        fileSize.font = .systemFont(ofSize: 11, weight: .regular)
        fileSize.frame = NSRect(x: 0, y: 3.5, width: frame.width - 6, height: 16)
        fileSize.autoresizingMask = [.width]
        fileSize.alignment = .right
        fileSize.textColor = .white.withAlphaComponent(0.72)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard showsCamera else { return }
        NSColor.white.setFill()
        NSBezierPath(roundedRect: NSRect(x: 10, y: 8, width: 11, height: 10), xRadius: 2, yRadius: 2).fill()
        let lens = NSBezierPath()
        lens.move(to: NSPoint(x: 22, y: 11))
        lens.line(to: NSPoint(x: 25.5, y: 9))
        lens.curve(to: NSPoint(x: 27, y: 10), controlPoint1: NSPoint(x: 26.5, y: 8.6), controlPoint2: NSPoint(x: 27, y: 9))
        lens.line(to: NSPoint(x: 27, y: 16))
        lens.curve(to: NSPoint(x: 25.5, y: 17), controlPoint1: NSPoint(x: 27, y: 17), controlPoint2: NSPoint(x: 26.5, y: 17.4))
        lens.line(to: NSPoint(x: 22, y: 15))
        lens.close()
        lens.fill()
    }

    func update(_ media: Media, seconds: Double? = nil) {
        isHidden = !media.video && !media.animated
        guard !isHidden else { return }
        showsCamera = media.video
        needsDisplay = true
        duration.setFrameOrigin(NSPoint(x: media.animated ? 8 : 32, y: 3.5))
        if media.animated { duration.stringValue = "GIF" }
        else if let seconds, seconds.isFinite, seconds >= 0, seconds < 1e9 {
            let time = Int(seconds)
            duration.stringValue = time < 60 ? "\(time)s" : "\(time / 60)m \(time % 60)s"
        } else { duration.stringValue = "" }
        fileSize.stringValue = ByteCountFormatter.string(fromByteCount: Int64(media.size), countStyle: .file)
    }
}
