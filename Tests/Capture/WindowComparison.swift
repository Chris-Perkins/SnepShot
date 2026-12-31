import AppKit
import ScreenCaptureKit

@main
struct WindowComparison {
    @MainActor static func main() async throws {
        guard CGPreflightScreenCaptureAccess() else {
            print("SKIP window comparison requires screen recording permission for the test runner")
            return
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let source = try await CaptureSource()
        checkPresentation(source)
        checkSelector(source)
        let test = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 240, height: 140), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        test.isOpaque = false
        test.backgroundColor = .clear
        test.hasShadow = true
        let square = NSView(frame: CGRect(x: 0, y: 0, width: 240, height: 140))
        square.wantsLayer = true
        square.layer?.backgroundColor = NSColor.red.cgColor
        square.layer?.cornerRadius = 24
        test.contentView = square
        test.level = .init(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        test.orderFrontRegardless()
        defer { test.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(180))
        let content = try await SCShareableContent.currentProcess
        guard let window = content.windows.first(where: { $0.windowID == test.windowNumber }) else {
            preconditionFailure("The generated test window could not be found")
        }
        for shadow in [false, true] {
            let baselineURL = folder.appendingPathComponent("Native.png")
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = ["-x"] + (shadow ? [] : ["-o"]) + ["-l", String(test.windowNumber), baselineURL.path]
            try process.run()
            process.waitUntilExit()
            precondition(process.terminationStatus == 0)
            let reference = NSBitmapImageRep(data: try Data(contentsOf: baselineURL))!.cgImage!
            let image = try await source.window(window, shadow: shadow)
            let output = folder.appendingPathComponent("SnepShot.png")
            try Media.encode(image, to: output)
            let actual = NSBitmapImageRep(data: try Data(contentsOf: output))!.cgImage!
            print("Shadow enabled", shadow, "native", reference.width, reference.height, "saved", actual.width, actual.height)
            precondition(actual.width == reference.width && actual.height == reference.height)
            let a = pixelData(reference)
            let b = pixelData(actual)
            var changedPixels = 0
            var maxError = 0
            for index in stride(from: 0, to: a.count, by: 4) {
                var error = 0
                for channel in 0...3 { error = max(error, abs(Int(a[index + channel]) - Int(b[index + channel]))) }
                if error > 0 { changedPixels += 1 }
                maxError = max(maxError, error)
            }
            precondition(changedPixels == 0, "\(changedPixels) differing pixels, maximum channel delta \(maxError)")
            print("PASS all \(a.count / 4) pixels match the native window capture")
        }
        try await checkTray(folder)
    }

    @MainActor static func checkTray(_ folder: URL) async throws {
        SnepApp.registerDefaults()
        for (width, height) in [(1200, 160), (192, 820), (420, 300)] {
            let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            let bounds = CGRect(x: 0, y: 0, width: width, height: height)
            bitmap.setFillColor(NSColor.black.cgColor)
            bitmap.fill(bounds)
            bitmap.setFillColor(NSColor.white.cgColor)
            bitmap.fill(bounds.insetBy(dx: max(0, (bounds.width - 1.5 * bounds.height) / 2),
                                       dy: max(0, (bounds.height - 0.8 * bounds.width) / 2)))
            let input = folder.appendingPathComponent("Source-\(width).png")
            try Media.encode(NSImage(cgImage: bitmap.makeImage()!, size: .zero), to: input)
            Overlay.show(Media(url: input))
            let card = Overlay.panels[0]
            defer { Overlay.closeAll() }
            card.panel.ignoresMouseEvents = true
            card.panel.level = .init(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
            card.hover(false)
            try await Task.sleep(for: .milliseconds(390))
            let file = folder.appendingPathComponent("Tray-\(width).png")
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            task.arguments = ["-o", "-x", "-l", String(card.panel.windowNumber), file.path]
            try task.run()
            task.waitUntilExit()
            precondition(task.terminationStatus == 0)
            let shot = NSBitmapImageRep(data: try Data(contentsOf: file))!.cgImage!
            let scale = Int(card.panel.backingScaleFactor)
            precondition(shot.width == 210 * scale && shot.height == 150 * scale)
            let pixels = pixelData(shot)
            func checkWhite(_ x: Int, _ y: Int) {
                let start = 4 * (x + y * shot.width)
                precondition(pixels[start..<(start + 4)].allSatisfy { $0 >= 249 }, "Unexpected tray margin at \(x), \(y)")
            }
            for x in scale..<(shot.width - scale) { checkWhite(x, shot.height / 2) }
            for y in scale..<(shot.height - scale) { checkWhite(shot.width / 2, y) }
            print("PASS no dark margins in rendered \(width) × \(height) tray preview")
        }
    }

    @MainActor static func checkPresentation(_ source: CaptureSource) {
        for windowMode in [false, true] {
            let picker = CaptureSelection(source: source, frames: [:], window: windowMode)
            picker.show()
            let panels = NSApp.windows.filter { $0.isVisible && $0.contentView is CaptureCanvas }
            precondition(panels.count == source.screens.count)
            for display in source.screens {
                precondition(panels.contains { $0.frame == display.frame && $0.animationBehavior == .none })
            }
            picker.close()
            precondition(panels.allSatisfy { !$0.isVisible })
        }
        print("PASS area and window overlays cover each display without animation")
    }

    @MainActor static func checkSelector(_ source: CaptureSource) {
        let window = NSPanel(contentRect: NSRect(x: 43, y: 75, width: 525, height: 300), styleMask: .borderless, backing: .buffered, defer: false)
        let selector = CaptureSelection(source: source, frames: [:], window: false)
        defer { selector.close() }
        var selection: CGRect?
        selector.onSelect = { rect, _, _, _ in selection = rect }
        func send(_ kind: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
            let event = NSEvent.mouseEvent(with: kind, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
            selector.handle(event)
        }
        func press(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
            selector.handle(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!)
        }
        send(.leftMouseDown, 42, 260)
        send(.leftMouseDragged, 199, 72)
        send(.leftMouseUp, 402, 34)
        precondition(selection == window.convertToScreen(CGRect(x: 42, y: 34, width: 360, height: 226)))
        selection = nil
        press(0, .control)
        press(8, .option)
        precondition(!selector.adjustAfterDrag && !selector.centered)
        press(0)
        send(.leftMouseDown, 180, 150)
        send(.leftMouseDragged, 205, 182)
        press(8)
        send(.leftMouseUp, 205, 182)
        precondition(selection == nil && selector.editing)
        precondition(selector.selection == window.convertToScreen(CGRect(x: 155, y: 118, width: 50, height: 64)))
        press(124, .command)
        press(126, [.command, .shift])
        press(36)
        precondition(selection?.size == NSSize(width: 51, height: 74))
        press(53)
        press(49)
        let before = selector.shadow
        press(1)
        precondition(selector.windowMode && selector.shadow != before)
        print("PASS area drag, centered selection, modifier filtering, resize and window shadow toggle")
    }

    static func pixelData(_ image: CGImage) -> [UInt8] {
        let count = image.width * image.height * 4
        let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: count))
    }
}
