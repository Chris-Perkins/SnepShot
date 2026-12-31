import AppKit
import AVFoundation
import UniformTypeIdentifiers

enum LocalFiles {
    enum Resource: String, CaseIterable {
        case directory, windowImage
        var key: String { rawValue + "Bookmark" }
    }

    private static var resources: [Resource: URL] = [:]
    static var directory: URL? { resources[.directory] }
    static var windowImage: URL? { resources[.windowImage] }

    static func isLocal(_ url: URL) -> Bool {
        guard url.isFileURL, ["", "localhost"].contains(url.host?.lowercased() ?? "") else { return false }
        let file = url.standardizedFileURL.resolvingSymlinksInPath()
        let path = file.path.lowercased() + "/"
        guard !path.contains("/library/cloudstorage/"), !path.contains("/library/mobile documents/") else { return false }
        let keys: Set<URLResourceKey> = [.volumeIsLocalKey, .isUbiquitousItemKey]
        guard let values = (try? file.resourceValues(forKeys: keys)) ?? (try? file.deletingLastPathComponent().resourceValues(forKeys: keys)) else { return false }
        return values.volumeIsLocal == true && values.isUbiquitousItem != true
    }

    static func accept(_ url: URL) -> Bool {
        guard isLocal(url) else {
            Actions.error("Choose a local file or folder on this Mac.")
            return false
        }
        return true
    }

    static func restore() {
        for resource in Resource.allCases {
            guard let data = prefs.data(forKey: resource.key) else { continue }
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale),
                  url.startAccessingSecurityScopedResource() else { continue }
            guard isLocal(url) else { url.stopAccessingSecurityScopedResource(); continue }
            resources[resource]?.stopAccessingSecurityScopedResource()
            resources[resource] = url
            if stale { try? persist(url, for: resource) }
        }
    }

    private static func persist(_ url: URL, for resource: Resource) throws {
        var options: URL.BookmarkCreationOptions = [.withSecurityScope]
        if resource == .windowImage { options.insert(.securityScopeAllowOnlyReadAccess) }
        let data = try url.bookmarkData(options: options, includingResourceValuesForKeys: nil, relativeTo: nil)
        prefs.set(data, forKey: resource.key)
    }

    @discardableResult static func remember(_ url: URL, for resource: Resource) -> Bool {
        guard accept(url) else { return false }
        do { try persist(url, for: resource) }
        catch {
            prefs.removeObject(forKey: resource.key)
            Actions.error("SnepShot can use this location until you quit. Choose it again after restarting.\n\(error.localizedDescription)")
        }
        _ = url.startAccessingSecurityScopedResource()
        resources[resource]?.stopAccessingSecurityScopedResource()
        resources[resource] = url
        return true
    }

    static func chooseDirectory() -> URL? {
        let panel = NSOpenPanel()
        panel.message = "Choose where SnepShot saves captures on this Mac."
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = Media.destination
        panel.prompt = "Choose"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url, Media.canExport(to: url), remember(url, for: .directory) else { return nil }
        return url
    }

    private static let imageDataTypes: [NSPasteboard.PasteboardType] = {
        let preferred: [NSPasteboard.PasteboardType] = [.png, .tiff]
        let raster = NSBitmapImageRep.imageTypes.map { NSPasteboard.PasteboardType($0) }
        return preferred + raster.filter { !preferred.contains($0) } + [.pdf, .init(UTType.image.identifier)]
    }()

    static var imagePasteboardTypes: [NSPasteboard.PasteboardType] { [.fileURL] + imageDataTypes }

    static func image(from board: NSPasteboard) -> NSImage? {
        for item in board.pasteboardItems ?? [] {
            if let image = image(from: item) { return image }
        }
        return nil
    }

    static func images(from board: NSPasteboard) -> [NSImage] {
        (board.pasteboardItems ?? []).compactMap { image(from: $0) }
    }

    private static func image(from item: NSPasteboardItem) -> NSImage? {
        let types = Set(item.types)
        if types.contains(.fileURL) {
            guard let string = item.string(forType: .fileURL), let url = URL(string: string), isLocal(url),
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
            return validated(NSImage(contentsOf: url))
        }
        for type in imageDataTypes where types.contains(type) {
            if let data = item.data(forType: type), let image = validated(NSImage(data: data)) { return image }
        }
        return nil
    }

    private static func validated(_ image: NSImage?) -> NSImage? {
        guard let image, let rep = image.representations.first,
              rep is NSBitmapImageRep || rep is NSPDFImageRep, image.isValid,
              image.size.width.isFinite, image.size.height.isFinite,
              image.size.width > 0, image.size.height > 0 else { return nil }
        return image
    }
}

extension AVURLAsset {
    convenience init(offline url: URL) {
        self.init(url: url, options: [AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue])
    }
}
