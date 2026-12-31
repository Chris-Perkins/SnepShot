import AppKit
import AVFoundation
import UniformTypeIdentifiers
import Vision

struct Media {
    let url: URL
    var name: String { url.lastPathComponent }
    var video: Bool { ["mp4", "mov", "m4v"].contains(url.pathExtension.lowercased()) }
    var animated: Bool { url.pathExtension.lowercased() == "gif" }
    var date: Date { (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast }
    var size: Int { (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
    var image: NSImage? { video ? nil : NSImage(contentsOf: url) }
    static var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SnepShot/History", isDirectory: true)
    }
    static var destination: URL {
        if let folder = LocalFiles.directory { return folder }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }
    static func canExport(to url: URL) -> Bool {
        guard LocalFiles.accept(url) else { return false }
        let history = root.resolvingSymlinksInPath().standardizedFileURL.path
        let location = url.resolvingSymlinksInPath().standardizedFileURL.path
        guard location != history, !location.hasPrefix(history + "/") else {
            Actions.error("Choose a destination outside the temporary capture history.")
            return false
        }
        return true
    }
    private static func register(_ url: URL) -> Media {
        var owned = prefs.stringArray(forKey: "historyNames") ?? []
        owned.insert(url.lastPathComponent, at: 0)
        prefs.set(owned, forKey: "historyNames")
        NotificationCenter.default.post(name: .snepMediaAdded, object: nil)
        return Media(url: url)
    }
    static func recent() -> [Media] {
        let owned = prefs.stringArray(forKey: "historyNames") ?? []
        return owned.compactMap { name in
            guard !name.contains("/") else { return nil }
            let url = root.appendingPathComponent(name)
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
            return Media(url: url)
        }
    }
    static func prune() {
        let days = prefs.integer(forKey: "historyDays")
        guard days >= 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400)
        let retained = recent().filter { item in
            guard let date = try? item.url.resourceValues(forKeys: [.creationDateKey]).creationDate, date < cutoff else { return true }
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                return false
            } catch { return true }
        }
        prefs.set(retained.map(\.name), forKey: "historyNames")
    }
    static let defaultFilenamePrefix = "SnepShot"
    static var filenamePrefix: String {
        let raw = (prefs.string(forKey: "prefix") ?? "").replacingOccurrences(of: "/", with: "-")
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return clean.isEmpty ? defaultFilenamePrefix : String(clean.prefix(48))
    }
    static func nextURL(_ ext: String) throws -> URL {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let prefix = filenamePrefix
        var count = prefs.integer(forKey: "counter")
        var url: URL
        repeat {
            count += 1
            let filename = "\(prefix) \(formatter.string(from: Date())) \(String(format: "%06d", count)).\(ext)"
            url = root.appendingPathComponent(filename)
        } while FileManager.default.fileExists(atPath: url.path)
        prefs.set(count, forKey: "counter")
        return url
    }
    static func store(_ image: NSImage) throws -> Media {
        let url = try nextURL(prefs.string(forKey: "format") == "jpg" ? "jpg" : "png")
        try encode(image, to: url)
        return register(url)
    }
    static func storeRecording(_ source: URL) throws -> Media {
        let url = try nextURL(source.pathExtension)
        try FileManager.default.moveItem(at: source, to: url)
        return register(url)
    }
    static func encode(_ image: NSImage, to url: URL) throws {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { throw CocoaError(.fileWriteUnknown) }
        let rep = NSBitmapImageRep(cgImage: cg)
        rep.size = image.size
        let type: NSBitmapImageRep.FileType = ["jpg","jpeg"].contains(url.pathExtension.lowercased()) ? .jpeg : .png
        guard let data = rep.representation(using: type, properties: [.compressionFactor: 0.94]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url, options: .atomic)
    }
    func preview(maxPixel: Int = 600) async -> NSImage? {
        if video {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(offline: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
            guard let (frame, _) = try? await generator.image(at: .zero) else { return nil }
            return NSImage(cgImage: frame, size: .zero)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                kCGImageSourceCreateThumbnailWithTransform: true
              ] as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: .zero)
    }
    @discardableResult func copy(to board: NSPasteboard = .general) -> Bool {
        if video || animated { return Actions.copy(url as NSURL, to: board) }
        guard let image else { return false }
        return Actions.copy(image, to: board)
    }
    func trash() throws {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        for panel in Overlay.panels where panel.media.url == url { panel.dismiss() }
        if Overlay.last?.url == url { Overlay.last = nil }
        prefs.set((prefs.stringArray(forKey: "historyNames") ?? []).filter { $0 != name }, forKey: "historyNames")
        NotificationCenter.default.post(name: .snepMediaAdded, object: nil)
    }
    @discardableResult func save(ask: Bool = false, useDefault: Bool = true) -> Bool {
        if ask || (useDefault && prefs.bool(forKey: "askSave")) {
            let panel = NSSavePanel()
            panel.directoryURL = Self.destination
            panel.nameFieldStringValue = name
            if let type = UTType(filenameExtension: url.pathExtension) { panel.allowedContentTypes = [type] }
            NSApp.activate(ignoringOtherApps: true)
            guard panel.runModal() == .OK, let target = panel.url, Self.canExport(to: target) else { return false }
            do {
                if target != url {
                    if FileManager.default.fileExists(atPath: target.path) {
                        let replacement = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
                        defer { try? FileManager.default.removeItem(at: replacement) }
                        let temp = replacement.appendingPathComponent(name)
                        try FileManager.default.copyItem(at: url, to: temp)
                        _ = try FileManager.default.replaceItemAt(target, withItemAt: temp)
                    } else {
                        try FileManager.default.copyItem(at: url, to: target)
                    }
                }
                Toast.show("Saved", symbol: "checkmark.circle")
                return true
            } catch { Actions.error(error.localizedDescription); return false }
        }
        guard let folder = LocalFiles.directory ?? LocalFiles.chooseDirectory() else { return false }
        return export(to: folder)
    }
    func export(to folder: URL) -> Bool {
        guard Self.canExport(to: folder) else { return false }
        var target = folder.appendingPathComponent(name)
        var index = 1
        while FileManager.default.fileExists(atPath: target.path) {
            index += 1
            target = folder.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent) \(index).\(url.pathExtension)")
        }
        do {
            try FileManager.default.copyItem(at: url, to: target)
            Toast.show("Saved to \(folder.lastPathComponent)", symbol: "checkmark.circle")
            return true
        } catch { Actions.error(error.localizedDescription); return false }
    }
    func edit() {
        if video || animated { MovieEditor.open(url) }
        else if let image { ImageEditor.open(image) }
        else { Actions.error("The image could not be opened.") }
    }
}

enum Actions {
    static func error(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "SnepShot"
        alert.informativeText = message
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
    @discardableResult static func copy(_ item: NSPasteboardWriting, to board: NSPasteboard = .general) -> Bool {
        board.prepareForNewContents(with: [.currentHostOnly])
        guard board.writeObjects([item]) else { return false }
        Toast.show("Copied to Clipboard", symbol: "doc.on.doc")
        return true
    }
    static func pin(_ image: NSImage) { Pins.show(image) }
    @discardableResult static func save(_ image: NSImage) -> Bool {
        do { return try Media.store(image).save() } catch { self.error(error.localizedDescription); return false }
    }
    @discardableResult static func saveAs(_ image: NSImage) -> Bool {
        let panel = NSSavePanel()
        panel.directoryURL = Media.destination
        panel.nameFieldStringValue = "\(Media.filenamePrefix).\(prefs.string(forKey: "format") ?? "png")"
        panel.allowedContentTypes = [.png, .jpeg]
        panel.allowsOtherFileTypes = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url, Media.canExport(to: url) else { return false }
        do { try Media.encode(image, to: url); return true }
        catch { self.error(error.localizedDescription); return false }
    }
    static func done(_ image: NSImage) { receive(image, action: "overlay") }
    static func receive(_ image: NSImage, action: String? = nil, screen: NSScreen? = nil) {
        do {
            let item = try Media.store(image)
            switch action ?? prefs.string(forKey: "after") {
            case "copy": copy(image)
            case "save": item.save()
            case "annotate": ImageEditor.open(image)
            case "pin": pin(image)
            case "ocr": recognize(image)
            case "both": item.save(); copy(image)
            default:
                if prefs.bool(forKey: "alsoCopy") { copy(image) }
                if prefs.bool(forKey: "alsoSave") { item.save() }
                Overlay.show(item, screen: screen)
            }
        } catch { self.error(error.localizedDescription) }
    }
    static func recorded(_ url: URL) {
        do {
            let item = try Media.storeRecording(url)
            if prefs.bool(forKey: "alsoSave") { item.save() }
            if prefs.bool(forKey: "alsoCopy") { item.copy() }
            Overlay.show(item)
            if prefs.bool(forKey: "editRecording") { item.edit() }
        } catch { self.error("The recording remains at \(url.path).\n\(error.localizedDescription)") }
    }
    static func recognize(_ image: NSImage) {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let text = VNRecognizeTextRequest()
                text.recognitionLevel = .accurate
                text.automaticallyDetectsLanguage = true
                let code = VNDetectBarcodesRequest()
                try VNImageRequestHandler(cgImage: cg).perform([text, code])
                let values = code.results?.compactMap(\.payloadStringValue) ?? []
                let lines = text.results?.compactMap { $0.topCandidates(1).first?.string } ?? []
                let result = (values.isEmpty ? lines : values).joined(separator: "\n")
                DispatchQueue.main.async {
                    if result.isEmpty { Toast.show("No Text Found", symbol: "text.viewfinder"); return }
                    let board = NSPasteboard.general
                    board.prepareForNewContents(with: [.currentHostOnly])
                    board.setString(result, forType: .string)
                    Toast.show(values.isEmpty ? "Text Copied" : "Barcode Copied", symbol: "text.viewfinder")
                }
            } catch { DispatchQueue.main.async { self.error(error.localizedDescription) } }
        }
    }
}
