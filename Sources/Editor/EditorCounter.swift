import AppKit

struct EditorCounter: Codable, Equatable {
    static let sizes: [CGFloat] = [11, 14, 20, 24, 31, 45]
    static let starts = 1...9999

    enum Sequence: String, Codable, CaseIterable {
        case decimal, uppercase, roman, lowercase

        var caption: String {
            switch self {
            case .decimal: return "123.."
            case .uppercase: return "ABC.."
            case .roman: return "I II III"
            case .lowercase: return "abc.."
            }
        }

        func format(_ number: Int) -> String {
            switch self {
            case .decimal: return String(number)
            case .roman: return romanNumeral(number)
            case .uppercase, .lowercase:
                var value = number
                var letters = ""
                while value > 0 {
                    value -= 1
                    letters.insert(Character(UnicodeScalar(65 + value % 26)!), at: letters.startIndex)
                    value /= 26
                }
                return self == .lowercase ? letters.lowercased() : letters
            }
        }

        private func romanNumeral(_ number: Int) -> String {
            if number >= 4000 {
                let thousands = romanNumeral(number / 1000).map { "\($0)\u{305}" }.joined()
                return thousands + romanNumeral(number % 1000)
            }
            var value = number
            var label = ""
            let symbols = [(1000, "M"), (900, "CM"), (500, "D"), (400, "CD"), (100, "C"), (90, "XC"), (50, "L"),
                           (40, "XL"), (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")]
            for (amount, symbol) in symbols {
                while value >= amount {
                    label += symbol
                    value -= amount
                }
            }
            return label
        }
    }

    var sequence = Sequence.decimal
    var startingNumber = 1

    func label(for index: Int) -> String {
        sequence.format(startingNumber + index - 1)
    }

    static func menu(canvas: EditorCanvas) -> NSMenu {
        let menu = NSMenu()
        menu.minimumWidth = 225
        for sequence in Sequence.allCases {
            let title = (1...4).map(sequence.format).joined(separator: ", ") + " ..."
            let item = EditorOptions.sample("", size: CGSize(width: 92, height: 30), chosen: true) { rect, ink in
                let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.menuFont(ofSize: 13), .foregroundColor: ink]
                let height = (title as NSString).size(withAttributes: attributes).height
                (title as NSString).draw(at: CGPoint(x: 8, y: rect.midY - height / 2), withAttributes: attributes)
            } action: { [weak canvas] in
                canvas?.setCounter { $0.sequence = sequence }
            }
            item.state = canvas.counter.sequence == sequence ? .on : .off
            item.setAccessibilityLabel(title)
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let start = NSMenuItem()
        start.view = CounterStart(canvas: canvas)
        menu.addItem(start)
        menu.addItem(.separator())
        let size = menu.addItem(withTitle: "Size:", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for (index, width) in sizes.enumerated() {
            let item = EditorOptions.sample("\(Int(width)) pt", size: CGSize(width: 28, height: 28), chosen: canvas.style.width == width) { rect, ink in
                let radius = CGFloat(index + 3) * 1.5
                ink.setFill()
                NSBezierPath(ovalIn: CGRect(origin: CGPoint(x: rect.midX, y: rect.midY), size: .zero).insetBy(dx: -radius, dy: -radius)).fill()
            } action: { [weak canvas] in
                canvas?.setStyle { $0.width = width }
            }
            item.state = canvas.style.width == width ? .on : .off
            submenu.addItem(item)
        }
        size.submenu = submenu
        return menu
    }
}

private final class CounterStart: NSView, NSTextFieldDelegate {
    private weak var canvas: EditorCanvas?
    private let field = NSTextField()
    private let stepper = NSStepper()
    private var editingStart = false

    init(canvas: EditorCanvas) {
        self.canvas = canvas
        super.init(frame: CGRect(x: 0, y: 0, width: 205, height: 30))
        let label = NSTextField(labelWithString: "Starting number:")
        label.frame = CGRect(x: 23, y: 6, width: 118, height: 18)
        label.font = .menuFont(ofSize: 13)
        addSubview(label)
        field.frame = CGRect(x: 148, y: 3, width: 46, height: 24)
        field.alignment = .center
        field.bezelStyle = .roundedBezel
        field.focusRingType = .none
        field.integerValue = canvas.counter.startingNumber
        field.delegate = self
        field.target = self
        field.action = #selector(submitted)
        field.setAccessibilityLabel("Starting number")
        addSubview(field)
        stepper.frame = CGRect(x: 194, y: 2, width: 21, height: 26)
        stepper.minValue = Double(EditorCounter.starts.lowerBound)
        stepper.maxValue = Double(EditorCounter.starts.upperBound)
        stepper.valueWraps = false
        stepper.integerValue = field.integerValue
        stepper.target = self
        stepper.action = #selector(stepped)
        stepper.setAccessibilityLabel("Starting number")
        addSubview(stepper)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        editingStart = false
        if window != nil { field.selectText(nil) }
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let number = Int(field.stringValue), EditorCounter.starts.contains(number) else { return }
        stepper.integerValue = number
        updateStart(number)
    }

    private func updateStart(_ number: Int) {
        guard let canvas, number != canvas.counter.startingNumber else { return }
        canvas.setCounter(continuing: editingStart) { $0.startingNumber = number }
        editingStart = true
    }

    @objc private func submitted() {
        field.integerValue = stepper.integerValue
        enclosingMenuItem?.menu?.cancelTracking()
    }

    @objc private func stepped() {
        field.integerValue = stepper.integerValue
        updateStart(stepper.integerValue)
    }
}
