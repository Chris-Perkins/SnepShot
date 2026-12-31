import AppKit

final class EditorStrength: NSSlider {
    private var tickValue = 10.0

    override init(frame: NSRect) {
        super.init(frame: frame)
        maxValue = 32
        minValue = 1
        controlSize = .small
        isContinuous = true
        trackFillColor = .systemBlue
    }

    required init?(coder: NSCoder) { nil }

    func configure(tool: EditorTool, value: CGFloat) {
        maxValue = tool == .spotlight ? 96 : 32
        tickValue = tool == .spotlight ? 45 : 10
        doubleValue = Double(value)
        setAccessibilityLabel("\(tool.descriptor.0) strength")
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let fraction = CGFloat((tickValue - minValue) / (maxValue - minValue))
        let x = bounds.minX + (bounds.width * fraction).rounded()
        let y = bounds.midY + (isFlipped ? 10.5 : -10.5)
        NSColor.labelColor.withAlphaComponent(0.22).setFill()
        NSBezierPath(ovalIn: CGRect(x: x, y: y - 1.5, width: 3, height: 3)).fill()
    }
}
