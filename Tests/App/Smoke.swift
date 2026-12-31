import AppKit
import Carbon.HIToolbox
import ImageIO
import AVFoundation
import UniformTypeIdentifiers

@main
struct Smoke {
    static func checkFilenamePrefix() throws {
        for initial in ["ScreenShot", "Custom Shots"] {
            let name = "filename-" + UUID().uuidString
            let values = UserDefaults(suiteName: name)!
            defer { values.removePersistentDomain(forName: name) }
            values.set(initial, forKey: "prefix")
            SnepApp.updateFilenamePrefix(in: values)
            precondition(values.string(forKey: "prefix") == (initial == "ScreenShot" ? "SnepShot" : initial))
            values.set("ScreenShot", forKey: "prefix")
            SnepApp.updateFilenamePrefix(in: values)
            precondition(values.string(forKey: "prefix") == "ScreenShot")
        }
        let saved = prefs.persistentDomain(forName: Bundle.main.bundleIdentifier!)
        defer {
            prefs.set(saved?["prefix"], forKey: "prefix")
            prefs.set(saved?["counter"], forKey: "counter")
        }
        prefs.removeObject(forKey: "prefix")
        precondition(prefs.string(forKey: "prefix") == "SnepShot")
        let standard = try Media.nextURL("png")
        precondition(standard.lastPathComponent.hasPrefix("SnepShot "))
        prefs.set("  \t\n", forKey: "prefix")
        let blank = try Media.nextURL("png")
        precondition(blank.lastPathComponent.hasPrefix("SnepShot "))
        prefs.set("Release Notes", forKey: "prefix")
        let custom = try Media.nextURL("png")
        precondition(custom.lastPathComponent.hasPrefix("Release Notes "))
        print("PASS default, blank and custom capture filename prefixes")
    }

    @MainActor static func checkMenu() throws {
        let name = "test-" + UUID().uuidString
        let values = UserDefaults(suiteName: name)!
        defer { values.removePersistentDomain(forName: name) }
        let expected: [Command: String] = [.area: "⇧⌘4", .window: "⇧⌘5", .full: "⇧⌘3", .record: "⇧⌘R", .stop: "⇧⌘.", .history: "⇧⌘H"]
        for command in Command.allCases {
            precondition(Shortcuts.preferred(command, defaults: values)?.label == expected[command])
        }
        let screenshotPanelKey = KeyCombo(kVK_ANSI_5, flags: [.command, .shift])
        precondition(Shortcuts.systemHint(for: screenshotPanelKey) == "Screenshot and recording options")
        if #available(macOS 27, *) {
            precondition(Shortcuts.systemHint(for: KeyCombo(kVK_ANSI_6, flags: [.command, .shift])) == "Ask Siri about selected area")
        }
        let obsolete = KeyCombo(code: 21, modifiers: UInt32(cmdKey | optionKey | controlKey | shiftKey))
        values.set(try JSONEncoder().encode(obsolete), forKey: "shortcut.area")
        precondition(Shortcuts.preferred(.area, defaults: values)?.label == "⇧⌘4")
        for flag in [NSEvent.ModifierFlags.option, .control, []] {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flag.union([.command, .shift]), timestamp: 0, windowNumber: 0, context: nil, characters: "4", charactersIgnoringModifiers: "4", isARepeat: false, keyCode: 21)!
            precondition((KeyCombo.recorded(event) != nil) == flag.isEmpty)
        }
        precondition(NSWorkspace.shared.urlForApplication(toOpen: Shortcuts.settingsURL) != nil)
        let menu = NSMenu()
        let app = SnepApp()
        Shortcuts.shared.install()
        defer { Shortcuts.shared.suspend() }
        app.menuNeedsUpdate(menu)
        precondition(menu.minimumWidth == 244 && menu.font?.pointSize == 13)
        var rows = ["Capture Area"]
        if prefs.string(forKey: "lastRect") != nil { rows.append("Capture Previous Area") }
        rows.append("Capture Fullscreen")
        if NSScreen.screens.count > 1 { rows.append("Capture All Displays") }
        rows += ["Capture Window", "Scrolling Capture", "Record Screen", "Record GIF", "-", "Capture History…", "-", "Settings…", "-", "Quit"]
        precondition(menu.items.filter { !$0.isHidden }.map { $0.isSeparatorItem ? "-" : $0.title } == rows)
        let shortcuts = menu.items.filter(\.isHidden)
        precondition(shortcuts.count == 1 && shortcuts[0].allowsKeyEquivalentWhenHidden && shortcuts[0].keyEquivalent == "v")
        for item in menu.items where !item.isSeparatorItem && !item.isHidden {
            precondition(item.keyEquivalentModifierMask.intersection([.option, .control]).isEmpty)
            if !["Settings…", "Quit"].contains(item.title) {
                precondition(item.image?.size == NSSize(width: 23, height: 24) && item.image?.isTemplate == true)
                #if canImport(AppKit, _version: 2700)
                if #available(macOS 27, *) { precondition(item.preferredImageVisibility == .visible) }
                #endif
            }
        }
        for (command, key) in Shortcuts.shared.requested {
            precondition(key.permitted)
            precondition((Shortcuts.shared.active[command] == key) != (Shortcuts.shared.conflicts[command] != nil))
        }
        print("PASS menu, icons, shortcut defaults, migration, filtering and System Settings link")
        print("Detected conflicts", Shortcuts.shared.conflictMessage)
    }

    @MainActor static func verifyCopyAndDismissal(_ copying: PreviewCard, board: NSPasteboard, expectedSize: NSSize) async throws {
        copying.hover(true)
        try await Task.sleep(for: .milliseconds(220))
        let copyButton = copying.hitTest(NSPoint(x: 105, y: 93)) as! TrayButton
        board.clearContents()
        copying.copyMedia(copyButton, to: board)
        precondition(LocalFiles.image(from: board)?.size == expectedSize)
        precondition(copyButton.title == "Copied" && copying.panel.ignoresMouseEvents)

        let countBeforeRetry = board.changeCount
        copying.copyMedia(copyButton, to: board)
        precondition(board.changeCount == countBeforeRetry)

        try await Task.sleep(for: .milliseconds(100))
        precondition(copying.panel.isVisible)
        try await Task.sleep(for: .milliseconds(440))
        precondition(!copying.panel.isVisible && Overlay.panels.isEmpty)
        print("PASS immediate local copy, duplicate-click protection and animated tray dismissal")
    }

    @MainActor static func main() async throws {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        SnepApp.registerDefaults()
        verifySandbox()
        try checkFilenamePrefix()
        try checkMenu()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let graph = CGContext(data: nil, width: 600, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        graph.setFillColor(NSColor.systemIndigo.cgColor)
        graph.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
        graph.setFillColor(NSColor.systemMint.cgColor)
        graph.fillEllipse(in: CGRect(x: 110, y: 40, width: 300, height: 300))
        let image = NSImage(cgImage: graph.makeImage()!, size: NSSize(width: 300, height: 200))
        let url = dir.appendingPathComponent("SnepShot.png")
        precondition(LocalFiles.isLocal(dir))
        precondition(LocalFiles.isLocal(url))
        precondition(!LocalFiles.isLocal(URL(string: "file://remote.invalid/folder")!))
        precondition(!LocalFiles.isLocal(URL(string: "https://example.invalid/file")!))
        precondition(!LocalFiles.isLocal(dir.appendingPathComponent("Library/CloudStorage")))
        try Media.encode(image, to: url)
        precondition(LocalFiles.isLocal(url))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.prepareForNewContents(with: [.currentHostOnly])
        board.writeObjects([image])
        precondition(LocalFiles.image(from: board)?.size == image.size)
        let backup = dir.appendingPathComponent("Captures", isDirectory: true)
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
        precondition(LocalFiles.remember(backup, for: .directory))
        defer { prefs.removeObject(forKey: LocalFiles.Resource.directory.key) }
        let data = prefs.data(forKey: LocalFiles.Resource.directory.key)!
        var stale = false
        let resolved = try URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale)
        precondition(resolved.standardizedFileURL.path == backup.standardizedFileURL.path)
        LocalFiles.restore()
        precondition(Media(url: url).save())
        precondition(FileManager.default.fileExists(atPath: backup.appendingPathComponent(url.lastPathComponent).path))
        print("PASS local file filters, local clipboard, folder bookmarks and automatic save")
        let media = Media(url: url)
        let loaded = media.image!
        precondition(abs(loaded.size.width - 300) < 1)
        precondition(loaded.representations[0].pixelsWide == 600)
        let thumbnail = await media.preview(maxPixel: 120)
        let thumbSize = thumbnail?.cgImage(forProposedRect: nil, context: nil, hints: nil)?.width
        precondition(thumbSize == 120)
        let source = EditorSource(image)
        var doc = EditorDocument(crop: NSRect(x: 5,y: 6,width: 100,height: 110))
        let tools = EditorTool.allCases.filter { ![.crop,.select].contains($0) }
        for tool in tools {
            var mark = EditorMark(tool: tool, style: EditorStyle(tool), points: [CGPoint(x: 20,y: 23),CGPoint(x: 60,y: 74)])
            if tool == .image { mark.image = image }
            if tool == .text || tool == .number { mark.label = "1" }
            doc.marks.append(mark)
            let result = source.render(doc)!
            precondition(result.representations[0].pixelsWide == 200)
            precondition(result.representations[0].pixelsHigh == 220)
        }
        doc.backdrop.photo = image
        doc.backdrop.ratio = 1
        let project = dir.appendingPathComponent("Annotations.snepshot")
        try Project.write(source, doc, to: project)
        let (base, restored) = try Project.read(project)
        precondition(restored.marks.count == tools.count && restored.crop == doc.crop && base.size == image.size)
        let reopened = EditorCanvas(base)
        reopened.restore(restored)
        precondition(reopened.document.backdrop.photo != nil && reopened.document.backdrop.ratio == 1)
        precondition(reopened.export()?.representations.first?.pixelsWide == 412)
        print("PASS editable project round-trip")
        let canvas = EditorCanvas(image)
        canvas.transformImage(.right)
        precondition(canvas.source.bounds.size == NSSize(width: 200, height: 300))
        canvas.undoChange()
        precondition(canvas.source.bounds.size == image.size)
        canvas.insert(image)
        let appended = canvas.source.bounds.offsetBy(dx: 0, dy: -image.size.height)
        let stacked = canvas.source.bounds.union(appended)
        precondition(canvas.document.marks.first?.bounds == appended && canvas.document.canvasBounds == stacked)
        canvas.duplicateSelected()
        precondition(canvas.document.marks.count == 2)
        canvas.undoChange()
        precondition(canvas.document.marks.count == 1 && canvas.document.canvasBounds == stacked)
        canvas.undoChange(true)
        precondition(canvas.document.marks.count == 2)
        let expanded = stacked.union(canvas.document.marks[1].bounds)
        canvas.setBackdrop { $0.padding = 10; $0.preset = 0 }
        let padded = expanded.insetBy(dx: -10, dy: -10)
        let exported = canvas.export()?.representations.first
        precondition(exported?.pixelsWide == Int(padded.width * 2) && exported?.pixelsHigh == Int(padded.height * 2))
        print("PASS image encoding, Retina scale, preview, \(tools.count) drawing modes, background, undo and redo")
        Overlay.show(media)
        try await Task.sleep(for: .milliseconds(220))
        precondition(Overlay.panels.count == 1 && Overlay.panels[0].panel.isVisible)
        let oldest = Overlay.panels[0]
        let frame = oldest.panel.frame
        precondition(frame.size == NSSize(width: 210, height: 150))
        let titles = oldest.context().items.map(\.title)
        precondition(titles.contains("Pin to the Screen") && titles.contains("Scale Retina to 1x") && !titles.contains("Close All…"))
        let resized = PreviewCard.resize(loaded, width: 300)
        precondition(resized?.representations.first?.pixelsWide == 300 && resized?.representations.first?.pixelsHigh == 200)
        precondition(PreviewCard.resize(loaded, width: 0) == nil && PreviewCard.resize(loaded, width: 65536) == nil)
        let wide = dir.appendingPathComponent("panorama.png")
        let panorama = graph.makeImage()!.cropping(to: CGRect(x: 0, y: 0, width: 600, height: 50))!
        try Media.encode(NSImage(cgImage: panorama, size: .zero), to: wide)
        let original = try Data(contentsOf: wide)
        Overlay.show(Media(url: wide))
        try await Task.sleep(for: .milliseconds(230))
        let newest = Overlay.panels[0]
        precondition(oldest.panel.frame == frame && newest.panel.frame == frame.offsetBy(dx: 0, dy: 160))
        let surface = newest.subviews.first as! TrayPreview
        precondition(surface.frame == newest.bounds)
        precondition(surface.layer?.sublayers?.first?.contentsGravity == .resizeAspectFill)
        precondition(surface.layer?.sublayers?.first?.frame == newest.bounds)
        precondition(newest.context().items.contains { $0.title == "Save All…" })
        newest.hover(true)
        try await Task.sleep(for: .milliseconds(190))
        for (title, x, y) in [("Copy",105,93),("Save",105,56),("Close",17,133),("Pin to the Screen",193,133),("Open Annotation Tool…",17,17),("More Actions",193,17)] {
            let button = newest.hitTest(NSPoint(x: x, y: y)) as? TrayButton
            precondition(button?.title == title, "Tray hit test for " + title)
        }
        prefs.set(240, forKey: "popupWidth")
        Overlay.layout()
        precondition(oldest.panel.frame.width == 240 && newest.panel.frame.minY == oldest.panel.frame.maxY + 10)
        prefs.removeObject(forKey: "popupWidth")
        Overlay.layout()
        newest.save()
        let saved = try Data(contentsOf: backup.appendingPathComponent("panorama.png"))
        precondition(saved == original && Overlay.panels.count == 1)
        precondition(oldest.panel.frame == frame)
        Overlay.show(media)
        precondition(Overlay.panels.count == 1)
        print("PASS tray size, spacing, edge-to-edge fill, hover targets, menus, live resizing and uncropped file export")
        Overlay.toggle()
        precondition(!Overlay.panels[0].panel.isVisible)
        Overlay.toggle()
        Overlay.closeAll()
        Overlay.restore()
        precondition(Overlay.panels.count == 1)
        try await verifyCopyAndDismissal(Overlay.panels[0], board: board, expectedSize: loaded.size)
        Overlay.restore()
        let first = Overlay.panels[0]
        let total = Int(first.display.frame.height / 160) + 2
        for index in 0..<total {
            let path = dir.appendingPathComponent("Stack-\(index).png")
            try original.write(to: path)
            Overlay.show(Media(url: path))
        }
        precondition(!first.panel.isVisible && Overlay.panels.count == total + 1)
        let visible = Overlay.panels.filter { $0.panel.isVisible }
        let next = Overlay.panels[visible.count]
        visible.first!.dismiss()
        precondition(next.panel.isVisible && Overlay.panels.count == total)
        Overlay.closeAll()
        prefs.set(0.15, forKey: "popupSeconds")
        defer { prefs.removeObject(forKey: "popupSeconds") }
        Overlay.show(media)
        let timed = Overlay.panels[0]
        timed.hover(true)
        try await Task.sleep(for: .milliseconds(230))
        precondition(timed.panel.isVisible)
        timed.hover(false)
        try await Task.sleep(for: .milliseconds(260))
        precondition(Overlay.panels.isEmpty)
        prefs.removeObject(forKey: "popupSeconds")
        print("PASS tray overflow, automatic dismissal and pause while hovering")
        Overlay.closeAll()
        Pins.show(image)
        let pin = Pins.active[0]
        precondition(pin.panel.isVisible && pin.panel.level == .statusBar)
        pin.lock()
        precondition(pin.panel.ignoresMouseEvents)
        Pins.unlock()
        precondition(!pin.panel.ignoresMouseEvents)
        Pins.closeAll()
        precondition(Pins.active.isEmpty)
        print("PASS overlay, restore, pin, lock and unlock")
        let gif = dir.appendingPathComponent("sample.gif")
        let output = CGImageDestinationCreateWithURL(gif as CFURL, UTType.gif.identifier as CFString, 10, nil)!
        for i in 0..<10 {
            graph.setFillColor(NSColor.white.cgColor)
            graph.fill(CGRect(x: 5+i*50,y: 0,width: 20,height: 100))
            CGImageDestinationAddImage(output,graph.makeImage()!,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:0.10]] as CFDictionary)
        }
        precondition(CGImageDestinationFinalize(output))
        let video = dir.appendingPathComponent("test.mp4")
        try await MovieExport.prepareGIF(gif, to: video) { _ in }
        let trim = dir.appendingPathComponent("short.mp4")
        try await MovieExport(url: video, start: 0.1, end: 0.9, speed: 2, muted: true, gif: false).write(to: trim) { _ in }
        let duration = try await AVURLAsset(url: trim).load(.duration).seconds
        precondition(abs(duration-0.4) < 0.1)
        let result = try await RecorderExport.finish([video,video], gif: true) { _ in }
        defer { try? FileManager.default.removeItem(at: result) }
        let count = CGImageSourceGetCount(CGImageSourceCreateWithURL(result as CFURL,nil)!)
        precondition(count >= 18)
        Overlay.show(Media(url: gif))
        Overlay.show(Media(url: video))
        try await Task.sleep(for: .milliseconds(260))
        for card in Overlay.panels {
            let menu = card.context()
            precondition(menu.items.first?.title == "Open Video Editor…" && menu.items.contains { $0.title == "Quick Look" })
            precondition(!menu.items.contains { $0.title == "Pin to the Screen" })
            precondition(card.subviews.contains { $0 is RecordingStrip && !$0.isHidden && $0.frame.height == 25 })
        }
        Overlay.closeAll()
        print("PASS GIF import, video trim, speed change, paused segment joining, animated GIF export with \(count) frames")
    }
}
