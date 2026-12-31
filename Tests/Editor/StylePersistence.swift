import AppKit

@main
struct StylePersistence {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let bitmap = CGContext(data: nil, width: 256, height: 160, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        bitmap.setFillColor(NSColor.white.cgColor)
        bitmap.fill(CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height))
        bitmap.setFillColor(NSColor.blue.cgColor)
        bitmap.fillEllipse(in: CGRect(x: 74, y: 46, width: 108, height: 68))
        let image = NSImage(cgImage: bitmap.makeImage()!, size: CGSize(width: bitmap.width, height: bitmap.height))
        let canvas = EditorCanvas(image)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".snepshot")
        defer { try? FileManager.default.removeItem(at: url) }

        let cases: [(EditorTool, [CGFloat])] = [(.text, [1, 96, 144, 216, 288]), (.pen, [1, 96])]
        for (tool, widths) in cases {
            let key = "editorStyle.\(tool)"
            let original = prefs.object(forKey: key)
            defer { prefs.set(original, forKey: key) }
            prefs.removeObject(forKey: key)
            canvas.choose(tool)
            var document = canvas.document
            for width in widths {
                canvas.setStyle { $0.width = width }
                let reopened = EditorCanvas(image)
                reopened.choose(tool)
                precondition(reopened.style.width == width)
                let points = tool == .text ? [CGPoint(x: 48, y: 104)] : [CGPoint(x: 52, y: 48), CGPoint(x: 190, y: 110)]
                document.marks.append(EditorMark(tool: tool, style: reopened.style, points: points, label: "Test"))
            }
            try Project.write(canvas.source, document, to: url)
            let (_, restored) = try Project.read(url)
            precondition(restored.marks.map(\.style.width) == widths)

            let maximum = widths.last!
            canvas.setStyle { $0.width = maximum + 1 }
            precondition(canvas.style.width == maximum)
            document.marks[0].style.width = maximum + 1
            try Project.write(canvas.source, document, to: url)
            do {
                _ = try Project.read(url)
                preconditionFailure("Accepted an oversized \(tool) mark")
            } catch let error as CocoaError where error.code == .fileReadCorruptFile {}
        }
        print("PASS text and pen width preferences and project round-trips")
        try checkGeometry(at: url)
        try checkStyles(canvas.source, at: url)
        try checkCounters(canvas.source, at: url)
    }

    @MainActor static func checkGeometry(at url: URL) throws {
        let bitmap = CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let image = NSImage(cgImage: bitmap.makeImage()!, size: CGSize(width: 200, height: 100))
        let source = EditorSource(image)
        var document = EditorDocument(crop: source.bounds)
        let ends = [CGPoint(x: 25, y: 50), CGPoint(x: 175, y: 50)]
        var widths: [Int] = []
        for width in EditorTool.line.sizes {
            var style = EditorStyle(.line)
            style.width = width
            document.marks = [EditorMark(tool: .line, style: style, points: ends)]
            let rep = source.render(document)!.representations.first as! NSBitmapImageRep
            widths.append((0..<rep.pixelsHigh).filter { rep.colorAt(x: 200, y: $0)!.alphaComponent > 0.5 }.count)
        }
        precondition(widths == [2, 6, 14, 20, 30, 50], "Unexpected 2x output widths \(widths)")
        var arrow = EditorMark(tool: .arrow, style: EditorStyle(.arrow), points: ends)
        precondition(arrow.handles.count == 3)
        let bend = CGPoint(x: 100, y: 82)
        arrow.resize(2, to: bend)
        precondition(arrow.hit(bend, margin: 1))
        var highlight = EditorMark(tool: .highlighter, style: EditorStyle(.highlighter), points: [CGPoint(x: 88, y: 32)])
        let word = CGRect(x: 78, y: 23, width: 40, height: 20)
        EditorHighlight.snap(&highlight, to: [word])
        precondition(highlight.style.filled && highlight.bounds.contains(word) && highlight.handles.isEmpty)
        document.marks = [arrow, highlight]
        try Project.write(source, document, to: url)
        let (_, reopened) = try Project.read(url)
        precondition(reopened.marks[0].handles == arrow.handles && reopened.marks[0].hit(bend, margin: 1))
        precondition(reopened.marks[1].bounds == highlight.bounds)
        print("PASS 2x line widths \(widths), arrow bend and word highlight")
    }

    @MainActor static func checkStyles(_ source: EditorSource, at url: URL) throws {
        var document = EditorDocument(crop: source.bounds)
        func add(_ tool: EditorTool, configure: (inout EditorStyle) -> Void) {
            var style = EditorStyle(tool)
            configure(&style)
            let points = tool == .text ? [CGPoint(x: 60, y: 96)] : [CGPoint(x: 32, y: 40), CGPoint(x: 224, y: 120)]
            document.marks.append(EditorMark(tool: tool, style: style, points: points, label: tool == .text ? "Review" : ""))
        }

        precondition(EditorTextBackground.choices.count == 7)
        for background in EditorTextBackground.choices { add(.text) { $0.textBackground = background } }
        for arrow in EditorArrow.allCases { add(.arrow) { $0.arrow = arrow } }
        for redaction in EditorRedaction.allCases { add(redaction.tool) { $0.redaction = redaction } }
        for shape in EditorSpotlight.allCases { add(.spotlight) { $0.spotlight = shape } }

        try Project.write(source, document, to: url)
        let (image, restored) = try Project.read(url)
        precondition(restored.marks.count == document.marks.count)
        let reopened = EditorSource(image)
        func pixels(_ marks: [EditorMark]) -> Data {
            var sample = restored
            sample.marks = marks
            guard let bitmap = reopened.render(sample)?.representations.first as? NSBitmapImageRep,
                  let data = bitmap.bitmapData else { preconditionFailure("Could not render \(marks)") }
            return withExtendedLifetime(bitmap) { Data(bytes: data, count: bitmap.bytesPerRow * bitmap.pixelsHigh) }
        }
        var renders: Set<Data> = [pixels([])]
        for (expected, actual) in zip(document.marks, restored.marks) {
            precondition(actual.tool == expected.tool && actual.style == expected.style, "Changed style for \(expected)")
            precondition(actual.points == expected.points && actual.label == expected.label)
            precondition(renders.insert(pixels([actual])).inserted, "Missing or duplicate rendering for \(actual)")
        }
        print("PASS text, arrow, redaction and spotlight styles round-trip and render distinctly")
    }

    @MainActor static func checkCounters(_ source: EditorSource, at url: URL) throws {
        let ordinals = [1, 2, 5]
        let cases: [(EditorCounter.Sequence, Int, [String])] = [
            (.decimal, 9999, ["9999", "10000", "10003"]),
            (.uppercase, 26, ["Z", "AA", "AD"]),
            (.lowercase, 26, ["z", "aa", "ad"]),
            (.roman, 8, ["VIII", "IX", "XII"])
        ]
        for (sequence, start, labels) in cases {
            let counter = EditorCounter(sequence: sequence, startingNumber: start)
            var document = EditorDocument(crop: source.bounds, counter: counter)
            document.marks = ordinals.map { ordinal in
                let point = CGPoint(x: ordinal * 40, y: 80)
                var mark = EditorMark(tool: .number, style: EditorStyle(.number), points: [point])
                mark.setNumber(ordinal, using: counter)
                return mark
            }
            try Project.write(source, document, to: url)
            let (_, restored) = try Project.read(url)
            precondition(restored.counter == counter)
            precondition(restored.marks.map(\.label) == labels, "Changed \(sequence) labels")
            precondition(restored.marks.compactMap(\.numberIndex) == ordinals, "Changed \(sequence) ordinals")
        }

        let data = try Data(contentsOf: url)
        guard var archive = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              archive.removeValue(forKey: "counter") != nil else { preconditionFailure("Missing project counter") }
        let legacy = try PropertyListSerialization.data(fromPropertyList: archive, format: .binary, options: 0)
        try legacy.write(to: url, options: .atomic)
        let (_, restored) = try Project.read(url)
        precondition(restored.counter == EditorCounter(sequence: .decimal, startingNumber: 1))
        precondition(restored.marks.map(\.label) == ["1", "2", "5"])
        precondition(restored.marks.compactMap(\.numberIndex) == ordinals)
        print("PASS custom counter starts, sequence labels, ordinals and legacy projects")
    }
}
