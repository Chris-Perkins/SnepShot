import AppKit

@main
struct EditorAppearance {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        SnepApp.registerDefaults()

        let folder = URL(fileURLWithPath: ".build/annot", isDirectory: true)
        let fixture = folder.appendingPathComponent("Fixture.png")
        let output = folder.appendingPathComponent("Ours.png")
        let baseline = folder.appendingPathComponent("Base.png")
        guard let screen = NSScreen.screens.first(where: { $0.backingScaleFactor == 2 }) else {
            print("SKIP editor appearance requires a 2× display")
            return
        }
        guard let image = NSImage(contentsOf: fixture) else {
            preconditionFailure("Cannot open \(fixture.path)")
        }
        ImageEditor.open(image, imported: true)
        guard let window = app.windows.first(where: { $0.delegate is ImageEditor && $0.isVisible }) else {
            preconditionFailure("The image editor did not open")
        }
        defer { window.close() }
        if window.backingScaleFactor != 2 {
            let area = screen.visibleFrame
            window.setFrameOrigin(CGPoint(x: area.midX - window.frame.width / 2, y: area.midY - window.frame.height / 2))
        }
        window.display()
        let delay = CommandLine.arguments.dropFirst().first.flatMap(Double.init) ?? 0.5
        RunLoop.main.run(until: Date(timeIntervalSinceNow: delay))
        precondition(window.isVisible && window.windowNumber > 0 && window.backingScaleFactor == 2)

        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-o", "-x", "-l", String(window.windowNumber), output.path]
        try capture.run()
        capture.waitUntilExit()
        precondition(capture.terminationStatus == 0, "Could not capture the editor window")

        let ours = try measure(output)
        precondition(ours.width == Int(window.frame.width * 2) && ours.height == Int(window.frame.height * 2), "Expected a 2× capture")
        if FileManager.default.fileExists(atPath: baseline.path) {
            let base = try measure(baseline)
            print("Ours minus Base in pixels, width \(ours.width - base.width), height \(ours.height - base.height), top \(ours.top - base.top), bottom \(ours.bottom - base.bottom)")
        }
    }

    static func measure(_ url: URL) throws -> (width: Int, height: Int, top: Int, bottom: Int) {
        guard let bitmap = NSBitmapImageRep(data: try Data(contentsOf: url)) else {
            preconditionFailure("Cannot decode \(url.path)")
        }
        let width = bitmap.pixelsWide
        let height = bitmap.pixelsHigh
        func isCanvasMargin(_ y: Int) -> Bool {
            let color = bitmap.colorAt(x: width / 4, y: y)!.usingColorSpace(.sRGB)!
            return color.greenComponent > 0.96
        }
        var top = height / 2
        var bottom = height / 2
        while top > 0 && isCanvasMargin(top - 1) { top -= 1 }
        while bottom < height && isCanvasMargin(bottom) { bottom += 1 }
        precondition(top > 0 && top < bottom && bottom < height, "Cannot locate toolbar dividers in \(url.path)")
        print("\(url.lastPathComponent) window \(width) × \(height) px, top toolbar \(top) px, bottom toolbar \(height - bottom) px")
        return (width, height, top, height - bottom)
    }
}
