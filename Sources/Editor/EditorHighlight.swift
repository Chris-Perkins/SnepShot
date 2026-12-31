import AppKit
import Vision

final class EditorHighlight {
    private var loading = false
    private var words: [CGRect] = []

    func prepare(_ image: NSImage) {
        let size = image.size
        guard !loading, size.width >= 80, size.height >= 16,
              let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        loading = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Self.wordBounds(in: bitmap, size: size)
            DispatchQueue.main.async { [weak self] in self?.words = result }
        }
    }

    static func wordBounds(in bitmap: CGImage, size: CGSize) -> [CGRect] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: bitmap)
        guard (try? handler.perform([request])) != nil else { return [] }
        var boxes: [CGRect] = []
        for entry in request.results ?? [] {
            guard let text = entry.topCandidates(1).first, text.confidence >= 0.4 else { continue }
            let string = text.string
            string.enumerateSubstrings(in: string.startIndex..<string.endIndex, options: .byWords) { _, range, _, _ in
                guard let box = try? text.boundingBox(for: range)?.boundingBox else { return }
                boxes.append(box.applying(CGAffineTransform(scaleX: size.width, y: size.height)))
            }
        }
        return boxes
    }

    func snap(_ mark: inout EditorMark) {
        guard !words.isEmpty else { return }
        Self.snap(&mark, to: words)
    }

    static func snap(_ mark: inout EditorMark, to words: [CGRect]) {
        let stroke = mark.bounds
        guard mark.tool == .highlighter, stroke.height <= max(3, mark.style.width / 2) else { return }
        let candidates = words.filter { word in
            abs(word.midY - stroke.midY) <= word.height * 0.6 && word.minX <= stroke.maxX && word.maxX >= stroke.minX
        }
        guard let first = candidates.min(by: { abs($0.midY - stroke.midY) < abs($1.midY - stroke.midY) }) else { return }
        let box = candidates.filter { abs($0.midY - first.midY) < first.height / 2 }.reduce(first) { $0.union($1) }
        guard stroke.minX >= box.minX - box.height, stroke.maxX <= box.maxX + box.height else { return }
        mark.points = [box.origin, box.editorCorners[2]]
        mark.style.filled = true
    }
}
