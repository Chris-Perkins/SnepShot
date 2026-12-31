import AppKit
import Quartz

extension PreviewCard {
    func context() -> NSMenu {
        let menu = NSMenu()
        if recording {
            menu.addItem(CommandItem("Open Video Editor…", "film", key: "e") { self.edit() })
        } else {
            menu.addItem(CommandItem("Open Annotation Tool…", "pencil", key: "e") { self.edit() })
            menu.addItem(CommandItem("Pin to the Screen", "pin.fill") { self.pin() })
            menu.addItem(CommandItem("Extract text", "textformat") { if let image = self.media.image { Actions.recognize(image) } })
            menu.addItem(.separator())
            menu.addItem(CommandItem("Rotate Left", "rotate.left.fill") { self.transform(EditorTransform.left.render) })
            menu.addItem(CommandItem("Flip Horizontal", "arrow.left.and.right.righttriangle.left.righttriangle.right.fill") { self.transform(EditorTransform.horizontal.render) })
            if let image = media.image, let pixels = image.representations.first?.pixelsWide, CGFloat(pixels) > image.size.width + 1 {
                menu.addItem(CommandItem("Scale Retina to 1x", "arrow.down.to.line") {
                    self.transform { Self.resize($0, width: Int($0.size.width.rounded())) }
                })
            }
            menu.addItem(CommandItem("Resize…", "arrow.up.left.and.arrow.down.right.square") { self.resizeDialog() })
        }
        menu.addItem(.separator())
        menu.addItem(CommandItem("Quick Look", key: " ", flags: []) { self.quickLook() })
        if !recording { menu.addItem(CommandItem("Print…") { self.printImage() }) }
        menu.addItem(CommandItem("Save As…") { self.save(ask: true) })
        menu.addItem(.separator())
        let open = menu.addItem(withTitle: "Open With", action: nil, keyEquivalent: "")
        open.submenu = applications()
        menu.addItem(.separator())
        menu.addItem(CommandItem("Move to Trash") {
            do { try self.media.trash() }
            catch { Actions.error(error.localizedDescription) }
        })
        menu.addItem(CommandItem("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([self.media.url]) })
        menu.addItem(.separator())
        menu.addItem(CommandItem("Temporarily Hide") { Overlay.toggle() })
        if Overlay.panels.count > 1 {
            menu.addItem(CommandItem("Save All…") { Self.saveAll() })
            menu.addItem(CommandItem("Close All…") { Overlay.closeAll() })
        }
        menu.addItem(CommandItem("Close", key: "w") { self.dismiss() })
        return menu
    }

    private func applications() -> NSMenu {
        let menu = NSMenu()
        let workspace = NSWorkspace.shared
        let source = media.url
        var seen = Set<String>()
        let apps = workspace.urlsForApplications(toOpen: source).sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        for app in apps where app.isFileURL && app.pathExtension == "app" {
            let name = app.deletingPathExtension().lastPathComponent
            guard name != "SnepShot", seen.insert(name).inserted else { continue }
            let item = CommandItem(name) {
                workspace.open([source], withApplicationAt: app, configuration: .init()) { _, error in
                    if let error { DispatchQueue.main.async { Actions.error(error.localizedDescription) } }
                }
            }
            let image = workspace.icon(forFile: app.path)
            image.size = NSSize(width: 16, height: 16)
            item.image = image
            menu.addItem(item)
        }
        return menu
    }

    func quickLook() { TrayQuickLook.show(media) }

    private func printImage() {
        guard let image = media.image, let info = NSPrintInfo.shared.copy() as? NSPrintInfo else { return }
        info.horizontalPagination = .fit
        info.verticalPagination = .fit
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = true
        let view = NSImageView(frame: NSRect(origin: .zero, size: image.size))
        view.image = image
        NSApp.activate(ignoringOtherApps: true)
        NSPrintOperation(view: view, printInfo: info).run()
    }

    private static func saveAll() {
        let cards = Overlay.panels.reversed()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = Media.destination
        panel.prompt = "Save All"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let folder = panel.url, Media.canExport(to: folder) else { return }
        for card in cards where card.media.export(to: folder) { card.dismiss() }
    }

    func transform(_ action: (NSImage) -> NSImage?) {
        guard let input = media.image, let output = action(input) else {
            Actions.error("Couldn’t apply this change to the image.")
            return
        }
        do { replace(with: try Media.store(output)) }
        catch { Actions.error(error.localizedDescription) }
    }

    static func resize(_ image: NSImage, width: Int) -> NSImage? {
        guard (1...32768).contains(width), let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let height = max(1, Int((Double(cg.height) * Double(width) / Double(cg.width)).rounded()))
        guard height <= 32768, width * height <= 64_000_000,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let result = context.makeImage() else { return nil }
        let resized = NSImage(size: CGSize(width: width, height: height))
        resized.addRepresentation(NSBitmapImageRep(cgImage: result))
        return resized
    }

    private func resizeDialog() {
        guard let image = media.image, let rep = image.representations.first else { return }
        let alert = NSAlert()
        alert.messageText = "Resize Image"
        alert.informativeText = "Enter a width in pixels. The height will scale to keep the original proportions (\(rep.pixelsWide) × \(rep.pixelsHigh))."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 250, height: 24))
        field.stringValue = String(rep.pixelsWide)
        field.setAccessibilityLabel("Width in pixels")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "Resize")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let width = field.integerValue
        transform { Self.resize($0, width: width) }
    }
}

private final class TrayQuickLook: NSPanel {
    private static var current: TrayQuickLook?
    override var canBecomeKey: Bool { true }
    static func show(_ media: Media) {
        current?.close()
        let screen = NSScreen.pointer?.visibleFrame.size ?? CGSize(width: 1200, height: 800)
        let bounds = NSRect(x: 0, y: 0, width: min(screen.width * 0.8, 960), height: min(screen.height * 0.8, 680))
        guard let preview = QLPreviewView(frame: bounds, style: .normal) else { return }
        let panel = TrayQuickLook(contentRect: bounds, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        panel.title = media.name
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.contentView = preview
        preview.shouldCloseWithWindow = true
        preview.autostarts = true
        preview.previewItem = media.url as NSURL
        panel.center()
        current = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49 || event.keyCode == 53 { close() }
        else { super.keyDown(with: event) }
    }
    override func close() {
        if Self.current === self { Self.current = nil }
        super.close()
    }
}
