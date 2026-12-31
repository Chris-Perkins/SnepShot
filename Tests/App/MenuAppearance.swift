import AppKit

@main
struct MenuAppearance {
    @MainActor static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        application.finishLaunching()
        SnepApp.registerDefaults()
        let app = SnepApp()
        let menu = NSMenu()
        let screen = NSScreen.main!.visibleFrame
        let panel = NSWindow(contentRect: NSRect(x: screen.midX - 220, y: screen.midY - 275, width: 440, height: 550),
                             styleMask: .borderless, backing: .buffered, defer: false)
        panel.level = .floating
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        var size: NSSize?
        for dark in [false, true] {
            let mode = dark ? "Dark" : "Light"
            application.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            panel.backgroundColor = NSColor(white: dark ? 0.09 : 1, alpha: 1)
            panel.display()
            app.menuNeedsUpdate(menu)
            for item in menu.items where !item.isHidden {
                let command = Command.allCases.first { $0.name == item.title || ($0 == .history && item.title == "Capture History…") }
                if let command, let key = Shortcuts.preferred(command, defaults: prefs) {
                    item.keyEquivalent = key.key
                    item.keyEquivalentModifierMask = key.flags
                }
            }
            precondition(size == nil || size == menu.size)
            size = menu.size
            let snapshot: @MainActor @Sendable () -> Void = {
                defer { menu.cancelTrackingWithoutAnimation() }
                let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
                for item in list {
                    guard item[kCGWindowOwnerPID as String] as? Int32 == getpid(),
                          let number = item[kCGWindowNumber as String] as? Int, number != panel.windowNumber,
                          let values = item[kCGWindowBounds as String] as? [String:Double],
                          let frame = CGRect(dictionaryRepresentation: values as CFDictionary),
                          frame.width >= menu.size.width, frame.height >= menu.size.height else { continue }
                    let region = CGRect(x: frame.midX - menu.size.width / 2 - 10, y: frame.midY - menu.size.height / 2 - 10,
                                        width: menu.size.width + 20, height: menu.size.height + 20)
                    let box = [region.minX, region.minY, region.width, region.height].map { String(Int($0)) }.joined(separator: ",")
                    let capture = Process()
                    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    capture.arguments = ["-x", "-R" + box, ".build/Menu\(mode).png"]
                    try! capture.run()
                    capture.waitUntilExit()
                    precondition(capture.terminationStatus == 0)
                    let file = URL(fileURLWithPath: ".build/Menu\(mode).png")
                    let bitmap = NSBitmapImageRep(data: try! Data(contentsOf: file))!
                    let scale = bitmap.pixelsWide / Int(region.width)
                    func level(_ x: Int, _ y: Int) -> CGFloat {
                        bitmap.colorAt(x: x * scale, y: y * scale)!.usingColorSpace(.sRGB)!.greenComponent
                    }
                    let background = level(180, 60)
                    precondition(dark ? background < 0.5 : background > 0.5)
                    for row in menu.items.prefix(while: { !$0.isSeparatorItem }).indices {
                        let center = 30 + row * 30
                        let contrast = ((center - 8)...(center + 8)).flatMap { y in
                            (28...44).map { x in abs(level(x, y) - background) }
                        }
                        precondition(contrast.max()! > 0.45, "Missing visible template icon on row \(row)")
                    }
                    print("PASS \(mode) menu \(menu.size)")
                    return
                }
                preconditionFailure("The menu did not open")
            }
            let tick = Timer(timeInterval: 0.45, repeats: false) { _ in
                MainActor.assumeIsolated { snapshot() }
            }
            RunLoop.main.add(tick, forMode: .eventTracking)
            RunLoop.main.add(tick, forMode: .default)
            menu.popUp(positioning: nil, at: NSPoint(x: screen.midX - menu.size.width / 2, y: screen.midY + menu.size.height / 2), in: nil)
        }
    }
}
