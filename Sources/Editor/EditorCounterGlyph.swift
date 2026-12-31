import AppKit
import CoreText

enum EditorCounterGlyph {
    static func draw(_ caption: String, in rect: NSRect, color: NSColor) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let base = NSFont.systemFont(ofSize: 11.5, weight: .black)
        let descriptor = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
        let grouped = caption.contains(" ")
        let tokens = grouped ? caption.components(separatedBy: " ") : caption.map(String.init)
        let sizes: [CGFloat] = [11.5, 9.5, 7.75]
        let label = NSMutableAttributedString(string: "")
        for (index, token) in tokens.enumerated() {
            let size = sizes[min(index, sizes.count - 1)]
            let font = NSFont(descriptor: descriptor, size: size) ?? base
            let text = grouped && index > 0 ? " " + token : token
            label.append(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]))
        }
        let line = CTLineCreateWithAttributedString(label as CFAttributedString)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        guard !bounds.isEmpty else { return }
        context.saveGState()
        let matrix = context.textMatrix
        context.translateBy(x: rect.midX, y: rect.midY)
        context.scaleBy(x: 20.75 / bounds.width, y: -1)
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
        CTLineDraw(line, context)
        context.textMatrix = matrix
        context.restoreGState()
    }
}
