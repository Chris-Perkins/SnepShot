import AppKit
import UniformTypeIdentifiers

@MainActor
struct ClipboardTests {
    static func fixture(_ format: NSBitmapImageRep.FileType, width: Int) -> Data {
        let context = CGContext(data: nil, width: width, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(red: 0.3, green: 0.4, blue: 0.7, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: 16))
        return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: format, properties: [:])!
    }

    static func item(_ type: NSPasteboard.PasteboardType, _ data: Data) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        precondition(item.setData(data, forType: type))
        return item
    }

    static func run() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        func width(_ image: NSImage) -> Int {
            image.cgImage(forProposedRect: nil, context: nil, hints: nil)!.width
        }

        func check(_ items: [NSPasteboardItem], _ expected: [Int], line: UInt = #line) {
            board.prepareForNewContents(with: [.currentHostOnly])
            if !items.isEmpty { precondition(board.writeObjects(items)) }
            let widths = LocalFiles.images(from: board).map(width)
            precondition(widths == expected, "Expected \(expected), got \(widths)", line: line)
            precondition(LocalFiles.image(from: board).map(width) == expected.first, "Incorrect first image", line: line)
        }

        let png = fixture(.png, width: 24)
        let tiff = fixture(.tiff, width: 32)
        let jpeg = fixture(.jpeg, width: 40)
        let jpegType = NSPasteboard.PasteboardType(UTType.jpeg.identifier)
        let malformed = Data("Invalid image".utf8)
        check([], [])
        check([item(.string, malformed), item(.png, malformed)], [])
        check([item(.png, png)], [24])
        check([item(.tiff, tiff)], [32])
        check([item(jpegType, jpeg)], [40])

        let alternate = item(.png, png)
        precondition(alternate.setData(fixture(.tiff, width: 24), forType: .tiff))
        check([alternate], [24])
        let fallback = item(.png, malformed)
        precondition(fallback.setData(tiff, forType: .tiff))
        check([fallback], [32])

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Clipboard \(UUID().uuidString).png")
        try png.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        func fileItem() -> NSPasteboardItem {
            let file = NSPasteboardItem()
            precondition(file.setString(url.absoluteString, forType: .fileURL))
            return file
        }
        check([fileItem()], [24])
        check([item(.png, malformed), item(jpegType, jpeg), fileItem(), item(.string, malformed), item(.tiff, tiff)], [40, 24, 32])
        print("PASS clipboard image formats, malformed data, alternate representations, local files and item order")
    }
}
