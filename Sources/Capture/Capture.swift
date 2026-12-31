import AppKit
import ScreenCaptureKit

typealias CaptureResult = (NSImage, CGRect, NSScreen) -> Void

final class Capture {
    static let shared = Capture()
    private var operation: Task<Void, Never>?
    private var selection: CaptureSelection?
    private var cancellation: (() -> Void)?

    func cancel() {
        let onCancel = cancellation
        cancellation = nil
        stop()
        onCancel?()
    }

    private func stop() {
        operation?.cancel()
        operation = nil
        selection?.close()
        selection = nil
    }

    private func start(onCancel: (() -> Void)? = nil, _ work: @escaping @MainActor () async throws -> Void) {
        let replaced = cancellation
        cancellation = onCancel
        run(work)
        replaced?()
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        stop()
        operation = Task { @MainActor in
            do {
                try await work()
            } catch {
                guard !Task.isCancelled else { return }
                cancel()
                Actions.error(error.localizedDescription)
            }
        }
    }

    func area(window: Bool = false, onCancel: (() -> Void)? = nil, completion: @escaping CaptureResult) {
        start(onCancel: onCancel) { [self] in
            let source = try await CaptureSource(listWindows: true)
            let frozen = UserDefaults.standard.bool(forKey: "freeze")
            let frames = frozen ? try await source.frames(in: source.bounds) : [:]
            try Task.checkCancellation()
            let picker = CaptureSelection(source: source, frames: frames, window: window)
            selection = picker
            picker.onCancel = { self.cancel() }
            picker.onSelect = { rect, screen, target, shadow in
                self.run {
                    let image: NSImage
                    if let target {
                        let shot = try await source.window(target, shadow: shadow)
                        image = WindowBackdrop.apply(shot, screen: screen)
                    } else if frozen {
                        image = try source.image(in: rect, frames: frames)
                    } else {
                        try await Task.sleep(for: .milliseconds(40))
                        image = try await source.snapshot(in: rect)
                    }
                    try Task.checkCancellation()
                    self.cancellation = nil
                    completion(image, rect, screen)
                }
            }
            picker.show()
        }
    }

    func full(all: Bool = false, completion: @escaping CaptureResult) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let rect = all ? NSScreen.screens.reduce(CGRect.null) { $0.union($1.frame) } : screen.frame
        region(rect, on: screen, completion: completion)
    }

    func region(_ rect: CGRect, on screen: NSScreen, completion: @escaping CaptureResult) {
        start {
            let source = try await CaptureSource()
            let area = rect.integral.intersection(source.bounds)
            guard !area.isEmpty else { throw CaptureFailure.noScreen }
            let image = try await source.snapshot(in: area)
            try Task.checkCancellation()
            completion(image, area, screen)
        }
    }
}

private enum CaptureFailure: LocalizedError {
    case noScreen, noImage
    var errorDescription: String? {
        switch self {
        case .noScreen: return "The selected display is no longer available."
        case .noImage: return "Couldn’t create an image of the selection."
        }
    }
}

extension NSScreen {
    var captureID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    func captureRect(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX - frame.minX, y: frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }
}

struct CaptureSource {
    let screens: [NSScreen]
    let bounds: CGRect
    let windows: [SCWindow]
    private let content: SCShareableContent
    private let excluded: [SCWindow]
    private let cursor = UserDefaults.standard.bool(forKey: "includeCursor")

    @MainActor init(listWindows: Bool = false) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        self.content = content
        screens = NSScreen.screens.filter { screen in content.displays.contains { $0.displayID == screen.captureID } }
        guard !screens.isEmpty else { throw CaptureFailure.noScreen }
        bounds = screens.reduce(CGRect.null) { $0.union($1.frame) }
        let hideIcons = UserDefaults.standard.bool(forKey: "hideIcons")
        let pid = ProcessInfo.processInfo.processIdentifier
        excluded = content.windows.filter { window in
            let app = window.owningApplication
            return app?.processID == pid || (hideIcons && app?.bundleIdentifier == "com.apple.finder" && window.windowLayer < 0)
        }
        guard listWindows else { windows = []; return }
        let candidates = content.windows.filter {
            $0.isOnScreen && $0.windowLayer >= 0 && $0.windowLayer < 101 && $0.owningApplication?.processID != pid && !$0.frame.isEmpty
        }
        let order = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let lookup = Dictionary(uniqueKeysWithValues: candidates.map { ($0.windowID, $0) })
        windows = order.compactMap { entry in
            guard let id = entry[kCGWindowNumber as String] as? CGWindowID,
                  (entry[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { return nil }
            return lookup[id]
        }
    }

    func frame(of window: SCWindow) -> CGRect {
        let rect = window.frame
        return CGRect(x: rect.minX, y: screens[0].frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    func window(at point: CGPoint) -> SCWindow? {
        windows.first { frame(of: $0).contains(point) }
    }

    func frame(on screen: NSScreen, in area: CGRect, hideCursor: Bool = false) async throws -> CGImage {
        guard let display = content.displays.first(where: { $0.displayID == screen.captureID }) else { throw CaptureFailure.noScreen }
        let filter = SCContentFilter(display: display, excludingWindows: excluded)
        let config = SCStreamConfiguration()
        config.captureResolution = .best
        config.showsCursor = cursor && !hideCursor
        config.sourceRect = screen.captureRect(area)
        config.width = Int(area.width * screen.backingScaleFactor)
        config.height = Int(area.height * screen.backingScaleFactor)
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    func frames(in area: CGRect) async throws -> [CGDirectDisplayID: CGImage] {
        try await withThrowingTaskGroup(of: (CGDirectDisplayID, CGImage).self) { group in
            for screen in screens where screen.frame.intersects(area) {
                group.addTask { (screen.captureID, try await frame(on: screen, in: screen.frame)) }
            }
            var result: [CGDirectDisplayID: CGImage] = [:]
            for try await (id, frame) in group { result[id] = frame }
            return result
        }
    }

    func snapshot(in area: CGRect) async throws -> NSImage {
        if let screen = screens.first(where: { $0.frame.contains(area) }) {
            let cg = try await frame(on: screen, in: area)
            return NSImage(cgImage: cg, size: area.size)
        }
        return try await image(in: area, frames: frames(in: area))
    }

    func image(in area: CGRect, frames: [CGDirectDisplayID: CGImage]) throws -> NSImage {
        let displays = screens.filter { $0.frame.intersects(area) }
        guard let scale = displays.map(\.backingScaleFactor).max() else { throw CaptureFailure.noScreen }
        if let screen = displays.first, screen.frame.contains(area), let frame = frames[screen.captureID] {
            let pixels = screen.captureRect(area).applying(CGAffineTransform(scaleX: scale, y: scale))
            guard let crop = frame.cropping(to: pixels) else { throw CaptureFailure.noImage }
            return NSImage(cgImage: crop, size: area.size)
        }
        return try render(size: area.size, scale: scale) { context in
            for screen in displays {
                if let frame = frames[screen.captureID] {
                    context.draw(frame, in: screen.frame.offsetBy(dx: -area.minX, dy: -area.minY))
                }
            }
        }
    }

    func window(_ target: SCWindow, shadow: Bool) async throws -> NSImage {
        let filter = SCContentFilter(desktopIndependentWindow: target)
        let scale = CGFloat(filter.pointPixelScale)
        let size = filter.contentRect.size
        if #available(macOS 26, *) {
            let config = SCScreenshotConfiguration()
            config.showsCursor = cursor
            config.ignoreShadows = !shadow
            config.ignoreClipping = true
            config.includeChildWindows = false
            let result = try await SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: config)
            guard let image = result.sdrImage else { throw CaptureFailure.noImage }
            return NSImage(cgImage: image, size: CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale))
        }
        let config = SCStreamConfiguration()
        config.width = Int(size.width * scale)
        config.height = Int(size.height * scale)
        config.showsCursor = cursor
        config.ignoreGlobalClipSingleWindow = true
        config.ignoreShadowsSingleWindow = true
        config.shouldBeOpaque = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard shadow else { return NSImage(cgImage: image, size: size) }
        let padded = CGSize(width: size.width + 100, height: size.height + 100)
        return try render(size: padded, scale: scale) { context in
            context.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 38 * scale, color: NSColor.black.withAlphaComponent(0.38).cgColor)
            context.draw(image, in: CGRect(origin: CGPoint(x: 50, y: 50), size: size))
        }
    }

    private func render(size: CGSize, scale: CGFloat, draw: (CGContext) -> Void) throws -> NSImage {
        guard let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw CaptureFailure.noImage }
        context.scaleBy(x: scale, y: scale)
        draw(context)
        guard let image = context.makeImage() else { throw CaptureFailure.noImage }
        return NSImage(cgImage: image, size: size)
    }
}
