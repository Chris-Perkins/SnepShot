import AppKit

@main
@MainActor
struct EditorBackgroundTests {
    static let size = CGSize(width: 80, height: 48)
    static let green = NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)

    static func main() {
        _ = NSApplication.shared
        checkPresets()
        checkAlignment()
        print("PASS background presets, previous settings, gradients, solid colors, alignment, ratios, undo, redo and Retina export")
    }

    static func makeCanvas() -> EditorCanvas {
        let context = CGContext(data: nil, width: 160, height: 96, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        return EditorCanvas(NSImage(cgImage: context.makeImage()!, size: size))
    }

    static func applyingDefault(_ name: String?, remembering style: EditorBackdrop? = nil) -> EditorCanvas {
        let keys = ["backgroundPresets", "defaultBackgroundPreset", "previousBackground"]
        let saved = keys.map { ($0, prefs.object(forKey: $0)) }
        defer { for (key, value) in saved { prefs.set(value, forKey: key) } }
        for key in keys { prefs.removeObject(forKey: key) }
        if let style {
            let sidebar = EditorBackground(makeCanvas())
            sidebar.canvas.setBackdrop { $0 = style }
            sidebar.rememberBackground()
            sidebar.canvas.setBackdrop { $0 = EditorBackdrop() }
            sidebar.rememberBackground()
            if let previous = prefs.data(forKey: "previousBackground") {
                prefs.set(["Saved": previous], forKey: "backgroundPresets")
            }
        }
        prefs.set(name, forKey: "defaultBackgroundPreset")
        let canvas = makeCanvas()
        EditorBackground(canvas).applyDefaultPreset()
        return canvas
    }

    @discardableResult
    static func export(_ canvas: EditorCanvas, _ width: Int, _ height: Int) -> NSBitmapImageRep {
        let image = canvas.export()!
        let pixels = image.representations.first as! NSBitmapImageRep
        precondition(canvas.document.crop == CGRect(origin: .zero, size: size))
        precondition(image.size == CGSize(width: CGFloat(width) / 2, height: CGFloat(height) / 2))
        precondition(pixels.pixelsWide == width && pixels.pixelsHigh == height)
        return pixels
    }

    static func checkPresets() {
        for name in [nil, "Missing"] {
            let canvas = applyingDefault(name)
            precondition(!canvas.document.backdrop.enabled && !canvas.canUndo)
        }
        precondition(applyingDefault("").document.backdrop.preset == 0)

        let gradient = EditorBackdrop(preset: 1, padding: 10, corners: 5, shadow: 3, ratio: 1, inset: 2, autoBalance: true, alignment: 7)
        let canvas = applyingDefault("Saved", remembering: gradient)
        let style = canvas.document.backdrop
        precondition(style.preset == 1 && !style.legacyGradient && style.fill == nil && style.photo == nil)
        precondition(style.padding == 10 && style.corners == 5 && style.shadow == 3 && style.inset == 2)
        precondition(style.ratio == 1 && style.autoBalance && style.alignment == 7)
        let pixels = export(canvas, 208, 208)
        let first = pixels.colorAt(x: 4, y: 4)!.usingColorSpace(.sRGB)!
        let last = pixels.colorAt(x: 203, y: 203)!.usingColorSpace(.sRGB)!
        precondition(first.alphaComponent > 0.99 && last.alphaComponent > 0.99)
        precondition(abs(first.redComponent - last.redComponent) > 0.3)
        canvas.undoChange()
        precondition(!canvas.document.backdrop.enabled && !canvas.canUndo && canvas.canRedo)
        export(canvas, 160, 96)
        canvas.undoChange(true)
        precondition(canvas.document.backdrop.preset == 1 && !canvas.canRedo)
        export(canvas, 208, 208)
    }

    static func checkAlignment() {
        let solid = EditorBackdrop(padding: 10, corners: 0, shadow: 0, fill: green, inset: 2)
        let canvas = applyingDefault("Saved", remembering: solid)
        let style = canvas.document.backdrop
        precondition(style.fill == green && style.preset == nil && style.photo == nil && style.ratio == nil)
        export(canvas, 208, 144)
        for alignment in 0...8 {
            canvas.setBackdrop {
                $0.alignment = alignment
                $0.ratio = 1
            }
            let y = -44 + 16 * (alignment / 3)
            precondition(canvas.document.frame == CGRect(x: -12, y: y, width: 104, height: 104))
            let square = export(canvas, 208, 208)
            let top = 20 + 32 * (alignment / 3)
            checkBoundary(square, x: 104, y: top, dx: 0, dy: 2)

            canvas.setBackdrop { $0.ratio = 16 / 9 }
            let x = -12 - 12 * (alignment % 3)
            precondition(canvas.document.frame == CGRect(x: x, y: -12, width: 128, height: 72))
            let wide = export(canvas, 256, 144)
            let left = 20 + 24 * (alignment % 3)
            checkBoundary(wide, x: left, y: 72, dx: 2, dy: 0)
        }
    }

    static func checkBoundary(_ bitmap: NSBitmapImageRep, x: Int, y: Int, dx: Int, dy: Int) {
        let outside = bitmap.colorAt(x: x - dx, y: y - dy)!.usingColorSpace(.sRGB)!
        let inside = bitmap.colorAt(x: x + dx, y: y + dy)!.usingColorSpace(.sRGB)!
        precondition(outside.redComponent < 0.1 && outside.greenComponent > 0.9 && outside.blueComponent < 0.1)
        precondition(inside.redComponent > 0.9 && inside.greenComponent > 0.9 && inside.blueComponent > 0.9)
    }
}
