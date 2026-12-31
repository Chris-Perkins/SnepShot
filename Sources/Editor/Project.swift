import AppKit
import ImageIO
import UniformTypeIdentifiers

enum Project {
    private static let maxBytes = 1_000_000_000
    private static let maxMarks = 100_000

    private struct ProjectTooLarge: LocalizedError {
        var errorDescription: String? { "The project exceeds the image or file size limits. Resize images or remove annotations and try again." }
    }

    static func save(_ source: EditorSource, _ document: EditorDocument, in window: NSWindow, onSave: @escaping () -> Void = {}) {
        let panel = NSSavePanel()
        panel.directoryURL = Media.destination
        panel.nameFieldStringValue = "\(Media.filenamePrefix).snepshot"
        if let type = UTType(filenameExtension: "snepshot") { panel.allowedContentTypes = [type] }
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url, Media.canExport(to: url) else { return }
            do {
                try write(source, document, to: url)
                onSave()
                Toast.show("Project Saved", symbol: "checkmark.circle")
            } catch { Actions.error(error.localizedDescription) }
        }
    }

    static func write(_ source: EditorSource, _ document: EditorDocument, to url: URL) throws {
        guard document.marks.count <= maxMarks else { throw ProjectTooLarge() }
        var budget = ImageBudget()
        var rasters: [ObjectIdentifier: Raster] = [:]
        func encode(_ image: NSImage) throws -> Raster {
            let id = ObjectIdentifier(image)
            if let raster = rasters[id] { return raster }
            let raster = try Raster(image, budget: &budget)
            rasters[id] = raster
            return raster
        }
        let backdrop = document.backdrop
        let archive = try Archive(source: encode(source.image), crop: document.crop, outputWidth: document.outputWidth,
                                  preset: backdrop.preset, padding: backdrop.padding, corners: backdrop.corners,
                                  shadow: backdrop.shadow, fill: backdrop.fill.map(Color.init), photo: backdrop.photo.map(encode),
                                  ratio: backdrop.ratio, inset: backdrop.inset, autoBalance: backdrop.autoBalance,
                                  alignment: backdrop.alignment, legacyGradient: backdrop.legacyGradient,
                                  counter: document.counter, marks: document.marks.map { try Mark($0, encode: encode) })
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(archive)
        guard data.count <= maxBytes else { throw ProjectTooLarge() }
        try data.write(to: url, options: .atomic)
    }

    static func read(_ url: URL) throws -> (NSImage, EditorDocument) {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= maxBytes else { throw invalid }
        let archive = try PropertyListDecoder().decode(Archive.self, from: data)
        let counter = archive.counter ?? EditorCounter()
        guard archive.crop.size.width >= 0.01, archive.crop.size.height >= 0.01,
              EditorCounter.starts.contains(counter.startingNumber),
              CGRect(origin: .zero, size: archive.source.size).contains(archive.crop),
              (1...65536).contains(archive.outputWidth ?? 1),
              EditorBackdrop.presets.indices.contains(archive.preset ?? 0),
              (0...200).contains(archive.padding), (0...80).contains(archive.corners),
              (0...80).contains(archive.inset ?? 0), (0...8).contains(archive.alignment ?? 4),
              (0.1...10).contains(archive.ratio ?? 1), (0...80).contains(archive.shadow), archive.marks.count <= maxMarks else { throw invalid }
        var budget = ImageBudget()
        var images: [Raster: NSImage] = [:]
        func decode(_ raster: Raster) throws -> NSImage {
            if let image = images[raster] { return image }
            let image = try raster.image(budget: &budget)
            images[raster] = image
            return image
        }
        let image = try decode(archive.source)
        var document = EditorDocument(crop: archive.crop)
        document.counter = counter
        document.outputWidth = archive.outputWidth
        document.backdrop = try EditorBackdrop(preset: archive.preset, padding: archive.padding, corners: archive.corners,
                                               shadow: archive.shadow, fill: archive.fill?.color(),
                                               photo: archive.photo.map(decode), ratio: archive.ratio,
                                               inset: archive.inset ?? 0, autoBalance: archive.autoBalance ?? false,
                                               alignment: archive.alignment ?? 4, legacyGradient: archive.legacyGradient ?? (archive.preset != nil))
        if document.backdrop.autoBalance { document.originalSource = EditorSource(image) }
        document.marks = try archive.marks.map { try $0.mark(counter: counter, decode: decode) }
        return (image, document)
    }

    private static let invalid = CocoaError(.fileReadCorruptFile)

    private struct Archive: Codable {
        let source: Raster
        let crop: CGRect
        let outputWidth: CGFloat?
        let preset: Int?
        let padding, corners, shadow: CGFloat
        let fill: Color?
        let photo: Raster?
        let ratio: CGFloat?
        let inset: CGFloat?
        let autoBalance: Bool?
        let alignment: Int?
        let legacyGradient: Bool?
        let counter: EditorCounter?
        let marks: [Mark]
    }

    private struct ImageBudget {
        private var remainingPixels = 250_000_000

        mutating func reserve(_ size: CGSize, width: Int, height: Int) -> Bool {
            guard (0.5...65536).contains(size.width), (0.5...65536).contains(size.height),
                  (1...65536).contains(width), (1...65536).contains(height), width * height <= remainingPixels else { return false }
            remainingPixels -= width * height
            return true
        }
    }

    private struct Raster: Codable, Hashable {
        let size: CGSize
        let png: Data

        init(_ image: NSImage, budget: inout ImageBudget) throws {
            guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { throw CocoaError(.fileWriteUnknown) }
            guard budget.reserve(image.size, width: cg.width, height: cg.height) else { throw ProjectTooLarge() }
            guard let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else {
                throw CocoaError(.fileWriteUnknown)
            }
            size = image.size
            png = data
        }

        func image(budget: inout ImageBudget) throws -> NSImage {
            guard let source = CGImageSourceCreateWithData(png as CFData, nil),
                  CGImageSourceGetType(source) as String? == UTType.png.identifier,
                  let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
                  budget.reserve(size, width: w, height: h),
                  let cg = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { throw invalid }
            return NSImage(cgImage: cg, size: size)
        }
    }

    private struct Color: Codable {
        let red, green, blue, alpha: CGFloat

        init(_ color: NSColor) throws {
            guard let rgb = color.usingColorSpace(.sRGB) else { throw CocoaError(.fileWriteUnknown) }
            red = rgb.redComponent
            green = rgb.greenComponent
            blue = rgb.blueComponent
            alpha = rgb.alphaComponent
        }

        func color() throws -> NSColor {
            guard [red, green, blue, alpha].allSatisfy({ (0...1).contains($0) }) else { throw invalid }
            return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        }
    }

    private struct Mark: Codable {
        let tool: String
        let points: [CGPoint]
        let label: String
        let image: Raster?
        let color: Color
        let width: CGFloat
        let filled, shadow: Bool
        let arrow: EditorArrow?
        let textBackground: EditorTextBackground?
        let redaction: EditorRedaction?
        let spotlight: EditorSpotlight?

        init(_ mark: EditorMark, encode: (NSImage) throws -> Raster) throws {
            tool = String(describing: mark.tool)
            points = mark.points
            label = mark.numberIndex.map { String($0) } ?? mark.label
            image = try mark.image.map(encode)
            color = try Color(mark.style.color)
            width = mark.style.width
            filled = mark.style.filled
            shadow = mark.style.shadow
            arrow = mark.tool == .arrow ? mark.style.arrow : nil
            textBackground = mark.tool == .text ? mark.style.textBackground : nil
            redaction = mark.tool.isFilter ? mark.style.redaction : nil
            spotlight = mark.tool == .spotlight ? mark.style.spotlight : nil
        }

        func mark(counter: EditorCounter, decode: (Raster) throws -> NSImage) throws -> EditorMark {
            guard let kind = EditorTool.allCases.first(where: { String(describing: $0) == tool }),
                  kind != .crop, kind != .select, (kind == .image) == (image != nil),
                  kind.persistedWidthRange.contains(width),
                  points.count >= ([.pen, .highlighter, .text, .number].contains(kind) ? 1 : 2),
                  points.allSatisfy({ abs($0.x) <= 1_000_000 && abs($0.y) <= 1_000_000 }) else { throw invalid }
            var style = EditorStyle(kind)
            style.color = try color.color()
            style.width = width
            style.filled = filled
            style.shadow = shadow
            if let arrow { style.arrow = arrow }
            if let textBackground { style.textBackground = textBackground }
            if let redaction {
                guard redaction.tool == kind else { throw invalid }
                style.redaction = redaction
            }
            if kind == .spotlight { style.spotlight = spotlight ?? (filled ? .ellipse : .rounded) }
            var mark = try EditorMark(tool: kind, style: style, points: points, label: label, image: image.map(decode))
            if kind == .number {
                guard let ordinal = Int(label), (1...Int(Int32.max)).contains(ordinal) else { throw invalid }
                mark.setNumber(ordinal, using: counter)
            }
            return mark
        }
    }
}
