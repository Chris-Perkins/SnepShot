import AppKit
import CoreImage

enum EditorTool: CaseIterable {
    case select, crop, image, pen, highlighter, rectangle, ellipse, line, arrow, text, number, spotlight, pixelate, blur

    var descriptor: (String, String, String) {
        switch self {
        case .select: return ("Select and move", "cursorarrow", "v")
        case .crop: return ("Crop & Resize", "crop", "k")
        case .image: return ("Add Screenshot", "photo.badge.plus", "i")
        case .pen: return ("Pen", "pencil", "p")
        case .highlighter: return ("Highlighter", "highlighter", "h")
        case .rectangle: return ("Rectangle", "square", "r")
        case .ellipse: return ("Ellipse", "circle", "o")
        case .line: return ("Line", "line.diagonal", "l")
        case .arrow: return ("Arrow", "arrow.down.left", "a")
        case .text: return ("Text", "character", "t")
        case .number: return ("Number", "1.circle.fill", "n")
        case .spotlight: return ("Spotlight", "rectangle.inset.filled", "s")
        case .pixelate: return ("Pixelate", "square.grid.3x3.fill", "m")
        case .blur: return ("Blur", "drop.halffull", "u")
        }
    }

    var canFill: Bool { self == .ellipse || self == .rectangle }
    var isFilter: Bool { self == .blur || self == .pixelate }
    var hasEndpoints: Bool { self == .line || self == .arrow }
    var hasColor: Bool { !isFilter && ![.spotlight, .select, .image, .crop].contains(self) }
    var sizes: [CGFloat] {
        switch self {
        case .text: return [10, 13, 16, 20, 24, 30, 36, 48, 72, 96, 144, 216, 288]
        case .number: return EditorCounter.sizes
        case .highlighter: return [6, 10, 16, 20, 28, 36]
        case .arrow: return [1, 3, 6, 9, 14, 22]
        default: return [1, 3, 7, 10, 15, 25]
        }
    }
}

enum EditorArrow: String, CaseIterable, Codable {
    case straight, tapered, open, doubleEnded

    static let choices = allCases

    var label: String {
        switch self {
        case .straight: return "Standard"
        case .tapered: return "Fancy"
        case .open: return "Curved"
        case .doubleEnded: return "Double"
        }
    }

    func outline(from start: CGPoint, to end: CGPoint, width: CGFloat, through middle: CGPoint? = nil) -> NSBezierPath {
        let length = hypot(end.x - start.x, end.y - start.y)
        guard length > 0, width > 0 else { return NSBezierPath() }
        let arrow = CGMutablePath()
        let x = (end.x - start.x) / length, y = (end.y - start.y) / length
        func local(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
            CGPoint(x: end.x - along * x - across * y, y: end.y - along * y + across * x)
        }
        if self == .open || self == .doubleEnded {
            let control = middle.map { CGPoint(x: 2 * $0.x - (start.x + end.x) / 2, y: 2 * $0.y - (start.y + end.y) / 2) }
            arrow.move(to: start)
            if let control {
                arrow.addQuadCurve(to: end, control: control)
            } else {
                arrow.addLine(to: end)
            }
            func head(at tip: CGPoint, toward other: CGPoint) {
                let angle = atan2(other.y - tip.y, other.x - tip.x)
                let reach = min(length * (self == .doubleEnded ? 0.4 : 0.55), width * 2.5)
                for offset in [-CGFloat.pi / 4, CGFloat.pi / 4] {
                    arrow.move(to: tip)
                    arrow.addLine(to: CGPoint(x: tip.x + reach * cos(angle + offset), y: tip.y + reach * sin(angle + offset)))
                }
            }
            head(at: end, toward: control ?? start)
            if self == .doubleEnded { head(at: start, toward: control ?? end) }
            return NSBezierPath(cgPath: arrow.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1))
        }
        let head = min(length * 0.62, width * 6.25)
        let neck = self == .tapered ? head * 0.8 : head
        let shaft = head * (self == .tapered ? 0.22 : 0.17)
        let tail = head * (self == .tapered ? 0.025 : 0.055)
        let wing = head * 0.5
        func corner(_ point: CGPoint, toward next: CGPoint) {
            if self == .straight {
                arrow.addArc(tangent1End: point, tangent2End: next, radius: head * 0.06)
            } else {
                arrow.addLine(to: point)
            }
        }
        arrow.move(to: local(length - tail, -tail))
        arrow.addLine(to: local(neck, -shaft))
        corner(local(head, -wing), toward: end)
        corner(end, toward: local(head, wing))
        corner(local(head, wing), toward: local(neck, shaft))
        arrow.addLine(to: local(neck, shaft))
        arrow.addLine(to: local(length - tail, tail))
        arrow.addCurve(to: local(length - tail, -tail), control1: local(length, tail), control2: local(length, -tail))
        arrow.closeSubpath()
        return NSBezierPath(cgPath: arrow)
    }
}

enum EditorTextBackground: String, CaseIterable, Codable {
    case none, rounded, outlined, mono, solid, monoBox, roundedBox, light, dark

    static let choices: [EditorTextBackground] = [.none, .rounded, .outlined, .mono, .solid, .monoBox, .roundedBox]

    var label: String {
        switch self {
        case .none: return "Standard"
        case .solid: return "Box"
        case .monoBox: return "Mono Box"
        case .roundedBox: return "Rounded Box"
        default: return rawValue.capitalized
        }
    }
}

enum EditorRedaction: String, CaseIterable, Codable {
    case pixelate, secureBlur, smoothBlur, blackOut

    var tool: EditorTool { self == .pixelate ? .pixelate : .blur }

    var label: String {
        switch self {
        case .pixelate: return "Pixelate"
        case .secureBlur: return "Blur (secure)"
        case .smoothBlur: return "Blur (smooth)"
        case .blackOut: return "Black Out"
        }
    }
}

enum EditorSpotlight: String, CaseIterable, Codable {
    case rectangle, rounded, ellipse

    var label: String {
        switch self {
        case .rectangle: return "Rectangle"
        case .rounded: return "Rounded Rectangle"
        case .ellipse: return "Ellipse"
        }
    }

    func path(in rect: CGRect, radius: CGFloat = 5) -> CGPath {
        switch self {
        case .rectangle: return CGPath(rect: rect, transform: nil)
        case .rounded: return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        case .ellipse: return CGPath(ellipseIn: rect, transform: nil)
        }
    }
}

struct EditorStyle: Equatable {
    var color: NSColor
    var width: CGFloat
    var filled = false
    var shadow = false
    var arrow = EditorArrow.open
    var textBackground = EditorTextBackground.none
    var redaction = EditorRedaction.pixelate
    var spotlight = EditorSpotlight.rounded

    init(_ tool: EditorTool) {
        color = NSColor(srgbRed: 246.0/255, green: 54.0/255, blue: 66.0/255, alpha: 1)
        switch tool {
        case .text:
            width = 24
            textBackground = .roundedBox
        case .number: width = 20
        case .highlighter: width = 16
        case .arrow: width = 6
        case .blur, .pixelate:
            width = 17
            redaction = tool == .blur ? .smoothBlur : .pixelate
        case .spotlight: width = 45
        default: width = 7
        }
        shadow = tool == .text
    }

    var font: NSFont { .systemFont(ofSize: width, weight: .semibold) }

    var textFont: NSFont {
        switch textBackground {
        case .mono, .monoBox:
            return .monospacedSystemFont(ofSize: width, weight: .semibold)
        case .rounded, .roundedBox:
            let base = NSFont.systemFont(ofSize: width, weight: .heavy)
            guard let rounded = base.fontDescriptor.withDesign(.rounded) else { return base }
            return NSFont(descriptor: rounded, size: width) ?? base
        case .light, .dark:
            return font
        case .none, .solid, .outlined:
            return .systemFont(ofSize: width, weight: .heavy)
        }
    }

    var textFill: NSColor? {
        switch textBackground {
        case .none, .rounded, .outlined, .mono: return nil
        case .solid, .monoBox, .roundedBox: return color
        case .light: return .white
        case .dark: return .black
        }
    }

    var contrastingInk: NSColor {
        let rgb = color.usingColorSpace(.sRGB) ?? .black
        let lightness = rgb.redComponent * 0.3 + rgb.greenComponent * 0.6 + rgb.blueComponent * 0.1
        return lightness > 0.7 ? .black : .white
    }

    var textInk: NSColor {
        switch textBackground {
        case .outlined, .solid, .monoBox, .roundedBox: return contrastingInk
        default: return color
        }
    }

    var textPadding: CGSize {
        switch textBackground {
        case .none, .rounded, .mono: return .zero
        case .outlined: return CGSize(width: width * 0.14, height: width * 0.14)
        case .monoBox: return CGSize(width: width * 0.18, height: 0)
        case .roundedBox: return CGSize(width: width * 0.75, height: width * 0.32)
        case .solid, .light, .dark: return CGSize(width: width * 0.35, height: width * 0.15)
        }
    }

    func textCornerRadius(for rect: CGRect) -> CGFloat {
        switch textBackground {
        case .roundedBox: return min(width, rect.width / 2, rect.height / 2)
        case .solid, .light, .dark: return width * 0.23
        default: return 0
        }
    }

    var textAttributes: [NSAttributedString.Key: Any] {
        [.font: textFont, .foregroundColor: textInk]
    }

    private static let textOptions: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    func textSize(_ label: String) -> CGSize {
        let limit = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        let size = (label as NSString).boundingRect(with: limit, options: Self.textOptions, attributes: textAttributes, context: nil).size
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }

    func drawText(_ label: String, in rect: CGRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let context = NSGraphicsContext.current?.cgContext
        let content = rect.insetBy(dx: textPadding.width, dy: textPadding.height)
        let attributes = textAttributes
        if let fill = textFill {
            fill.setFill()
            let radius = textCornerRadius(for: rect)
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            context?.setShadow(offset: .zero, blur: 0, color: nil)
        } else if textBackground == .outlined {
            var outline = attributes
            outline[.strokeColor] = color
            outline[.strokeWidth] = 28
            context?.setLineJoin(.round)
            (label as NSString).draw(with: content, options: Self.textOptions, attributes: outline, context: nil)
            context?.setShadow(offset: .zero, blur: 0, color: nil)
        }
        (label as NSString).draw(with: content, options: Self.textOptions, attributes: attributes, context: nil)
    }
}

func editorRect(_ a: CGPoint, _ b: CGPoint) -> CGRect {
    CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
}

extension CGRect {
    var editorCorners: [CGPoint] {
        [CGPoint(x: minX, y: minY), CGPoint(x: maxX, y: minY), CGPoint(x: maxX, y: maxY), CGPoint(x: minX, y: maxY)]
    }
}

struct EditorMark: Equatable {
    var tool: EditorTool
    var style: EditorStyle
    var points: [CGPoint]
    var label = ""
    var image: NSImage?
    private(set) var counterIndex: Int?

    var isBlackout: Bool { tool.isFilter && style.redaction == .blackOut }

    var numberIndex: Int? {
        tool == .number ? counterIndex ?? Int(label) : nil
    }

    mutating func setNumber(_ index: Int, using counter: EditorCounter) {
        counterIndex = index
        label = counter.label(for: index)
    }

    var start: CGPoint { points[0] }
    var end: CGPoint { points[points.count - 1] }
    var bendable: Bool { tool == .arrow && (style.arrow == .open || style.arrow == .doubleEnded) }
    var arrowPath: NSBezierPath {
        style.arrow.outline(from: start, to: end, width: style.width, through: points.count == 3 ? points[1] : nil)
    }

    var bounds: CGRect {
        switch tool {
        case .text:
            let size = style.textSize(label)
            let rect = CGRect(x: start.x, y: start.y - size.height, width: size.width, height: size.height)
            return rect.insetBy(dx: -style.textPadding.width, dy: -style.textPadding.height)
        case .number:
            let radius = max(style.width * 0.7, (label as NSString).size(withAttributes: [.font: style.font]).width / 2 + style.width * 0.25)
            return CGRect(x: start.x - radius, y: start.y - radius, width: radius * 2, height: radius * 2)
        case .highlighter where style.filled:
            return editorRect(start, end).insetBy(dx: -style.width * 0.24, dy: -style.width * 0.32)
        case .pen, .highlighter:
            return points.reduce(CGRect(origin: start, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
        default:
            return editorRect(start, end)
        }
    }

    var handles: [CGPoint] {
        if bendable {
            let middle = points.count == 3 ? points[1] : CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
            return [start, end, middle]
        }
        if tool.hasEndpoints { return [start, end] }
        if [.number, .text, .pen, .highlighter].contains(tool) { return [] }
        return bounds.editorCorners
    }

    func hit(_ point: CGPoint, margin: CGFloat) -> Bool {
        if tool == .arrow {
            let shape = arrowPath.cgPath
            return shape.contains(point) || shape.copy(strokingWithWidth: 2 * margin, lineCap: .round, lineJoin: .round, miterLimit: 1).contains(point)
        }
        if tool == .text || (tool == .highlighter && style.filled) { return bounds.insetBy(dx: -margin, dy: -margin).contains(point) }
        let rect = bounds
        if tool == .spotlight { return style.spotlight.path(in: rect).contains(point) }
        if tool == .number { return CGPath(ellipseIn: rect.insetBy(dx: -margin, dy: -margin), transform: nil).contains(point) }
        let reach = margin + (tool.hasColor ? style.width * 0.5 : 0)
        guard rect.insetBy(dx: -reach, dy: -reach).contains(point) else { return false }
        if tool.canFill {
            let shape = tool == .ellipse ? CGPath(ellipseIn: rect, transform: nil) : CGPath(rect: rect, transform: nil)
            if style.filled { return shape.contains(point) }
            return shape.copy(strokingWithWidth: 2 * reach, lineCap: .round, lineJoin: .round, miterLimit: 1).contains(point)
        }
        if tool.hasEndpoints || tool == .pen || tool == .highlighter {
            return path.cgPath.copy(strokingWithWidth: 2 * reach, lineCap: .round, lineJoin: .round, miterLimit: 1).contains(point)
        }
        return true
    }

    mutating func move(_ dx: CGFloat, _ dy: CGFloat) {
        points = points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
    }

    mutating func resize(_ handle: Int, to point: CGPoint) {
        if tool.hasEndpoints {
            if handle == 2 && bendable {
                points = [start, point, end]
            } else {
                let index = handle == 0 ? 0 : points.count - 1
                if points.count == 3 {
                    points[1] = CGPoint(x: points[1].x + (point.x - points[index].x) / 2, y: points[1].y + (point.y - points[index].y) / 2)
                }
                points[index] = point
            }
            return
        }
        let anchor = handles[(handle + 2) % 4]
        let from = handles[handle]
        let scaleX = from.x == anchor.x ? 1 : (point.x - anchor.x) / (from.x - anchor.x)
        let scaleY = from.y == anchor.y ? 1 : (point.y - anchor.y) / (from.y - anchor.y)
        points = points.map { CGPoint(x: anchor.x + ($0.x - anchor.x) * scaleX, y: anchor.y + ($0.y - anchor.y) * scaleY) }
    }

    var path: NSBezierPath {
        let result = NSBezierPath()
        result.lineWidth = style.width
        result.lineCapStyle = .round
        result.lineJoinStyle = .round
        result.move(to: start)
        if points.count == 1 {
            result.relativeLine(to: CGPoint(x: 0.01, y: 0))
        } else if points.count == 2 {
            result.line(to: end)
        } else {
            for i in 1..<(points.count - 1) {
                let p = points[i], q = points[i + 1]
                result.curve(to: CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2), controlPoint1: p, controlPoint2: p)
            }
            result.line(to: end)
        }
        return result
    }

    func draw(on source: EditorSource) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let rect = bounds, color = style.color, width = style.width
        if style.shadow && tool.hasColor && tool != .highlighter {
            let shadow = NSShadow()
            shadow.shadowBlurRadius = 3
            shadow.shadowOffset = CGSize(width: 0, height: -1)
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.4)
            shadow.set()
        }
        color.set()
        switch tool {
        case .rectangle, .ellipse:
            let outline = tool == .ellipse ? NSBezierPath(ovalIn: rect) : NSBezierPath(rect: rect)
            outline.lineWidth = width
            outline.lineJoinStyle = .round
            style.filled ? outline.fill() : outline.stroke()
        case .line, .pen:
            path.stroke()
        case .highlighter:
            color.withAlphaComponent(0.30).set()
            if style.filled {
                let radius = min(rect.width / 2, rect.height / 4)
                NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            } else {
                path.stroke()
            }
        case .text:
            style.drawText(label, in: rect)
        case .number:
            NSBezierPath(ovalIn: rect).fill()
            let textSize = (label as NSString).size(withAttributes: [.font: style.font])
            (label as NSString).draw(at: CGPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2), withAttributes: [.font: style.font, .foregroundColor: style.contrastingInk])
        case .arrow:
            arrowPath.fill()
        case .image:
            image?.draw(in: rect)
        case .blur, .pixelate:
            source.drawFilter(style.redaction, in: rect, strength: width)
        default: break
        }
    }
}

struct EditorBackdrop: Equatable {
    static let presets: [(name: String, stops: [Int])] = [
        ("Hibiscus", [0xd84773, 0x9e3677, 0x74357a, 0x211852, 0xff6477, 0xf0557f, 0xc94a91, 0x5c438c, 0xce477a, 0xb74383, 0xb561ad, 0x936eb3, 0xd959a4, 0xb16bb3, 0xea90be, 0xf297ba]),
        ("Twilight", [0x002583, 0x152c91, 0x2e359c, 0x4242a6, 0x4247aa, 0x554cb5, 0x685bc2, 0x7862c5, 0x796bcc, 0x8c6ad3, 0xa273d9, 0xb779d8, 0xa481db, 0xbe7ed2, 0xd47bc9, 0xe97bbb]),
        ("Deep Sea", [0x081250, 0x000747, 0x021969, 0x00378a, 0x364f8a, 0x1c3478, 0x042772, 0x09438d, 0x285897, 0x154489, 0x14559d, 0x296eaa, 0x2584ae, 0x2277a9, 0x3391b9, 0x28a7bb]),
        ("Sea Glass", [0x1b7779, 0x73b39d, 0x9cd3ae, 0xccf4ba, 0x66baaa, 0x79c5ad, 0x8fccb0, 0x9ad9b7, 0x5cc1c5, 0x66bdb4, 0x73c5b2, 0x66bfac, 0x6be6e9, 0x57cacf, 0x4eb6b9, 0x219ba1]),
        ("Coral", [0xff766c, 0xf56f79, 0xf07ba0, 0xf278ab, 0xff8f69, 0xfd736b, 0xf96c72, 0xee5370, 0xff9f5a, 0xff805c, 0xf65e59, 0xf04f65, 0xffae57, 0xff8c4b, 0xfe6a44, 0xf15652]),
        ("Prism", [0xac71c4, 0xbd6acf, 0x943ac2, 0x670ba9, 0xf9bb9e, 0xf9c2e3, 0xb462e2, 0x8304d5, 0x1eb7df, 0x4775de, 0xac43df, 0x830bdb, 0x00bbe8, 0x00bced, 0x1b8fce, 0x1f00aa]),
        ("Pearl", [0xcccacc, 0xc9cbca, 0xcccece, 0xd0d6d8, 0xe0d1d5, 0xdecfd1, 0xd1d4d5, 0xdbdfdf, 0xf2cdd0, 0xefc2c6, 0xd5d7d7, 0xe9eceb, 0xe7bfc4, 0xb7b9bd, 0xc2cbce, 0xe0eaea]),
        ("Sandstone", [0xb5c5ca, 0xb5bec5, 0xbab6bd, 0xc6b9bd, 0xbcc9cd, 0xc0c5c6, 0xd3c1ba, 0xdcc6b8, 0xcedcd9, 0xc7c8c4, 0xedbca2, 0xebbfa8, 0xb4dedf, 0x9cbac9, 0xb9aba5, 0xe6b197]),
        ("Glacier", [0x3193ec, 0x6faefa, 0xb3d0fb, 0xb5e7fc, 0x1867cc, 0x679ff8, 0xa3d4fc, 0x91d9fb, 0x674ef5, 0x825ff8, 0x8b9bf3, 0x73d8fd, 0x8269f7, 0x916afc, 0x82bcf9, 0x6bddff]),
        ("Eclipse", [0x07021f, 0x080320, 0x0f043b, 0x190a63, 0x110638, 0x070324, 0x130952, 0x292794, 0x2e106d, 0x151043, 0x34398e, 0x5f82dd, 0x5d2b8d, 0x443279, 0x6d79bd, 0xb3c5f9]),
        ("Horizon", [0x003458, 0x054370, 0x0f5482, 0x215a8a, 0x3c668e, 0x50749f, 0x597da7, 0x6184ab, 0x8397b2, 0x8c9bb5, 0x8a9fb9, 0x98a5b7, 0xeec69f, 0xe8c195, 0xeab579, 0xe4ab61]),
        ("Daybreak", [0x4986b5, 0x739ecc, 0x86a7d2, 0x759cce, 0x839dcb, 0x99a9d6, 0xadb6dc, 0xadb2d8, 0xa79dc8, 0xbfb2d2, 0xd9bbd8, 0xd4b7cf, 0xc08eae, 0xdfa6bc, 0xe9adb9, 0xf0abad]),
        ("Opal", [0xb8e5fe, 0xc6b8f7, 0x8063c1, 0x9c5fd0, 0xbc90d9, 0xe8b3db, 0xbc93ca, 0x7654a6, 0x927ac7, 0x8c7dcc, 0xe58fcf, 0x9290bf, 0x664bb1, 0x9b9ee0, 0x85c8ef, 0x6bcbf7]),
        ("Burgundy", [0x211831, 0x69253e, 0x75273a, 0x562436, 0x3f213b, 0x69233a, 0x8d2e38, 0xad3038, 0x48203a, 0x502137, 0x9d303b, 0xe63a39, 0x552039, 0x7a273c, 0x902d3b, 0xc53539]),
        ("Nebula", [0x050f47, 0x0a1b4e, 0x16458f, 0x0896ba, 0x130b30, 0x11103c, 0x202983, 0x424ab7, 0x490a1b, 0x1a0c34, 0x421776, 0x9a30b7, 0xd71d1a, 0x300e39, 0x20147f, 0x7732bb]),
        ("Cotton Candy", [0x8283f0, 0x8583f0, 0x8d74ed, 0xb950e1, 0x898af1, 0xa895e4, 0xb194cf, 0xca4fc1, 0xc1b1ed, 0xab93dc, 0xd6b9d4, 0xfa85af, 0xf86fba, 0xf459a7, 0xfca4d2, 0xfea7d6]),
        ("Flare", [0xff690f, 0xf40a43, 0xf50f21, 0xf97459, 0xf94427, 0xf90040, 0xfc4631, 0xd5a4a0, 0xff4951, 0xf82631, 0xff9a2f, 0xe9c9d0, 0xff90aa, 0xfba680, 0xffde97, 0xf4dcd5]),
        ("Mirage", [0x164bba, 0x0677c8, 0x0c92b3, 0x067db8, 0xf6b678, 0x5c709c, 0x087fb4, 0xad70ac, 0xffdb81, 0xff7d20, 0xff9623, 0xedeba9, 0xf893a0, 0xe89a9f, 0xe9bbb6, 0xfdd1a6]),
        ("Embers", [0x94346e, 0x9b70dc, 0xe6dcd3, 0x946b73, 0xf32e29, 0xff6260, 0xeaa1ca, 0xa17c86, 0xf54b1f, 0xf3543b, 0x6e0b24, 0x230015, 0xb9331d, 0x23064a, 0xe70f36, 0xb10b25]),
        ("Bloom", [0xe267b6, 0xde516c, 0xee5469, 0xf770c0, 0x7788d9, 0xb46ea2, 0xe96e86, 0xf88ca9, 0x8383e6, 0xd66ea4, 0xfd9273, 0xffb778, 0xc476e7, 0xef7fc5, 0xfcaa85, 0xfeba73])
    ]

    private static let legacyPresets: [(name: String, stops: [Int])] = [
        ("Aurora", [0x74e3df, 0x4288ed, 0x7450dc]),
        ("Sunset", [0xffdb8e, 0xff7571, 0xc34589]),
        ("Iris", [0xffbbe7, 0x9b82fa, 0x5448d5]),
        ("Meadow", [0xc3fcb5, 0x45cb9d, 0x157d91]),
        ("Daybreak", [0xfbca86, 0xff85aa, 0x9588ff]),
        ("Ocean", [0x71bbe6, 0x3357ab, 0x11203a]),
        ("Slate", [0x424851, 0x17191c]),
        ("Silver", [0xffffff, 0xd0d5db]),
        ("White", [0xffffff, 0xffffff]),
        ("Black", [0x000000, 0x000000]),
        ("Lagoon", [0x154767, 0x11bcac, 0xc3f9dc]),
        ("Dusk", [0x30357d, 0x804fc6, 0xf69eaa]),
        ("Flame", [0xffc13d, 0xff5b3f, 0xe63672]),
        ("Glacier", [0xf5feff, 0x8ac0ff, 0x3e70df]),
        ("Linen", [0xfff4de, 0xe6cbb3, 0xce998a]),
        ("Blush", [0xffcccf, 0xffe5e4, 0xeecfff]),
        ("Fern", [0xe5ff99, 0x6cd990, 0x037a72]),
        ("Cobalt", [0x63d2ff, 0x1772ff, 0x1320ac]),
        ("Magenta", [0x5c2ef6, 0xe54bec, 0xff7cb4]),
        ("Midnight", [0x06101c, 0x2d4157, 0x141228])
    ]

    var preset: Int? = nil {
        didSet { legacyGradient = false }
    }
    var padding: CGFloat = 48
    var corners: CGFloat = 12
    var shadow: CGFloat = 24
    var fill: NSColor?
    var photo: NSImage?
    var ratio: CGFloat?
    var inset: CGFloat = 0
    var autoBalance = false
    var alignment = 4
    var legacyGradient = false
    var enabled: Bool { preset != nil || fill != nil || photo != nil }

    static func gradient(_ preset: Int) -> NSGradient? {
        NSGradient(colors: legacyPresets[preset].stops.map { value in
            NSColor(srgbRed: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }

    private static let gradients: [CGImage?] = {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CIContext(options: [.workingColorSpace: space, .cacheIntermediates: false])
        let scale: CGFloat = 40
        let bounds = CGRect(x: 0, y: 0, width: 4 * scale, height: 4 * scale).insetBy(dx: 8, dy: 8)
        return presets.map { preset in
            let pixels = preset.stops.map { UInt32($0 << 8 | 255).bigEndian }
            let grid = CIImage(bitmapData: pixels.withUnsafeBytes { Data($0) }, bytesPerRow: 16,
                               size: CGSize(width: 4, height: 4), format: .RGBA8, colorSpace: space)
            let gradient = grid.clampedToExtent().applyingFilter("CIBicubicScaleTransform", parameters: [
                kCIInputScaleKey: scale, "inputB": 0, "inputC": 0.5
            ])
            return context.createCGImage(gradient, from: bounds, format: .RGBA8, colorSpace: space)
        }
    }()

    static func drawGradient(_ preset: Int, in frame: CGRect) {
        guard gradients.indices.contains(preset), let image = gradients[preset], let graphics = NSGraphicsContext.current else { return }
        let cg = graphics.cgContext
        cg.saveGState()
        if graphics.isFlipped {
            cg.translateBy(x: 0, y: frame.minY + frame.maxY)
            cg.scaleBy(x: 1, y: -1)
        }
        cg.interpolationQuality = .high
        cg.draw(image, in: frame)
        cg.restoreGState()
    }

    func layout(around crop: CGRect, on source: EditorSource?) -> (panel: CGRect, frame: CGRect) {
        guard enabled else { return (crop, crop) }
        let balanced = autoBalance ? source?.backdropSample(for: crop).balancedCrop ?? crop : crop
        let panel = balanced.insetBy(dx: -inset, dy: -inset)
        let padded = panel.insetBy(dx: -padding, dy: -padding)
        guard let ratio, ratio > 0 else { return (panel, padded) }
        let width = max(padded.width, padded.height * ratio)
        let height = max(padded.height, padded.width / ratio)
        let x = padded.minX - (width - padded.width) * CGFloat(alignment % 3) / 2
        let y = padded.minY - (height - padded.height) * CGFloat(2 - alignment / 3) / 2
        return (panel, CGRect(x: x, y: y, width: width, height: height))
    }

    func draw(around crop: CGRect, on source: EditorSource) {
        let (panel, frame) = layout(around: crop, on: source)
        if let photo {
            let scale = max(frame.width / photo.size.width, frame.height / photo.size.height)
            let w = photo.size.width * scale, h = photo.size.height * scale
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: frame).addClip()
            photo.draw(in: CGRect(x: frame.midX-w/2, y: frame.midY-h/2, width: w, height: h))
            NSGraphicsContext.restoreGraphicsState()
        } else if let fill {
            fill.setFill()
            frame.fill()
        } else if let preset {
            if legacyGradient {
                Self.gradient(preset)?.draw(in: frame, angle: -45)
            } else {
                Self.drawGradient(preset, in: frame)
            }
        }
        let radius = min(corners, min(panel.width, panel.height) / 2)
        let outline = NSBezierPath(roundedRect: panel, xRadius: radius, yRadius: radius)
        if shadow > 0 {
            NSGraphicsContext.saveGraphicsState()
            let outside = NSBezierPath(rect: frame)
            outside.append(outline)
            outside.windingRule = .evenOdd
            outside.addClip()
            let shade = NSShadow()
            shade.shadowColor = NSColor.black.withAlphaComponent(0.48)
            let scale = NSGraphicsContext.current?.cgContext.ctm.a ?? 1
            shade.shadowBlurRadius = shadow * scale
            shade.shadowOffset = CGSize(width: 0, height: -shadow * 0.28 * scale)
            shade.set()
            NSColor.black.setFill()
            outline.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        outline.addClip()
        if panel != crop {
            source.backdropSample(for: crop).color.setFill()
            let margin = NSBezierPath(rect: panel)
            margin.appendRect(crop)
            margin.windingRule = .evenOdd
            margin.fill()
        }
    }
}

struct EditorDocument: Equatable {
    var crop: CGRect
    var marks: [EditorMark] = []
    var counter = EditorCounter()
    var backdrop = EditorBackdrop()
    var outputWidth: CGFloat?
    var outputHeight: CGFloat? { outputWidth.map { ($0 * frame.height / frame.width).rounded() } }
    var transformedSource: EditorSource?
    var originalSource: EditorSource?
    var canvasBounds: CGRect {
        marks.reduce(crop) { area, mark in
            mark.tool == .image ? area.union(mark.bounds) : area
        }
    }

    var frame: CGRect {
        backdrop.layout(around: canvasBounds, on: transformedSource ?? originalSource).frame
    }

    func draw(on source: EditorSource, excluding: Int? = nil) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let area = canvasBounds
        if backdrop.enabled { backdrop.draw(around: area, on: source) }
        NSBezierPath(rect: area).addClip()
        if area != crop {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.shouldAntialias = false
            let extra = NSBezierPath(rect: area)
            extra.appendRect(crop)
            extra.windingRule = .evenOdd
            extra.addClip()
            source.drawMargin(in: area)
            NSGraphicsContext.restoreGraphicsState()
        }
        NSGraphicsContext.saveGraphicsState()
        if area != crop { NSGraphicsContext.current?.shouldAntialias = false }
        NSBezierPath(rect: crop).addClip()
        source.image.draw(in: source.bounds)
        NSGraphicsContext.restoreGraphicsState()
        let images = marks.filter { $0.tool == .image }
        for image in images { image.draw(on: source) }
        let spots = marks.filter { $0.tool == .spotlight }
        if !spots.isEmpty, let cg = NSGraphicsContext.current?.cgContext {
            cg.saveGState()
            for spot in spots {
                cg.addRect(area)
                cg.addPath(spot.style.spotlight.path(in: spot.bounds))
                cg.clip(using: .evenOdd)
            }
            let opacity = (spots.last?.style.width ?? 45) / 100
            cg.setFillColor(NSColor.black.withAlphaComponent(opacity).cgColor)
            cg.fill(area)
            cg.restoreGState()
        }
        for (index, mark) in marks.enumerated() where index != excluding && mark.tool != .image {
            if mark.isBlackout { continue }
            if mark.tool.isFilter && (!crop.contains(mark.bounds) || images.contains(where: { $0.bounds.intersects(mark.bounds) })) {
                let region = area.intersection(mark.bounds)
                guard !region.isEmpty else { continue }
                if let composite = compositeSource(on: source, in: region) {
                    composite.drawCompositeFilter(mark.style.redaction, in: region, area: region, strength: mark.style.width)
                } else {
                    NSColor.black.setFill()
                    region.fill()
                }
            } else {
                mark.draw(on: source)
            }
        }
        for mark in marks where mark.isBlackout {
            NSColor.black.setFill()
            mark.bounds.fill()
        }
    }
}

final class EditorSource: Equatable {
    static func == (lhs: EditorSource, rhs: EditorSource) -> Bool { lhs === rhs }

    let highlight = EditorHighlight()
    private lazy var edgeSample: NSImage? = {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let pixel = cg.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1)) else { return nil }
        return NSImage(cgImage: pixel, size: CGSize(width: 1, height: 1))
    }()

    func drawMargin(in rect: CGRect) {
        guard let edgeSample else {
            NSColor.white.setFill()
            rect.fill()
            return
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.imageInterpolation = .none
        edgeSample.draw(in: rect, from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
    }

    let image: NSImage
    let bounds: CGRect
    let scale: CGFloat
    private let input: CIImage?
    private static let context = CIContext()
    private let cache = NSCache<NSString, NSImage>()
    private var sampledCrop: (crop: CGRect, color: NSColor, balancedCrop: CGRect)?

    init(_ image: NSImage) {
        self.image = image
        bounds = CGRect(origin: .zero, size: image.size)
        let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        scale = CGFloat(cg?.width ?? Int(image.size.width)) / max(0.01, image.size.width)
        input = cg.map { CIImage(cgImage: $0) }
        cache.totalCostLimit = 32 * 1024 * 1024
    }

    fileprivate func backdropSample(for crop: CGRect) -> (color: NSColor, balancedCrop: CGRect) {
        if let sampledCrop, sampledCrop.crop == crop { return (sampledCrop.color, sampledCrop.balancedCrop) }
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return (.white, crop) }
        let w = min(192, max(1, Int(ceil(crop.width * scale))))
        let h = min(192, max(1, Int(ceil(crop.height * scale))))
        guard let thumbnail = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = thumbnail.data?.assumingMemoryBound(to: UInt8.self) else { return (.white, crop) }
        defer { withExtendedLifetime(thumbnail) {} }
        thumbnail.setFillColor(NSColor.white.cgColor)
        thumbnail.fill(CGRect(x: 0, y: 0, width: w, height: h))
        thumbnail.interpolationQuality = .none
        thumbnail.scaleBy(x: CGFloat(w) / crop.width, y: CGFloat(h) / crop.height)
        thumbnail.translateBy(x: -crop.minX, y: -crop.minY)
        thumbnail.draw(cg, in: bounds)
        let edges = [0, w / 2, w - 1, h / 2 * w, h / 2 * w + w - 1, w * (h - 1), w * (h - 1) + w / 2, w * h - 1]
        func edgeValue(_ channel: Int) -> Int {
            let values = edges.map { Int(pixels[$0 * 4 + channel]) }.sorted()
            return (values[3] + values[4]) / 2
        }
        let r = edgeValue(0), g = edgeValue(1), b = edgeValue(2)
        let color = NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        var left = w, right = w, top = h, bottom = h
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                if max(abs(Int(pixels[i]) - r), abs(Int(pixels[i + 1]) - g), abs(Int(pixels[i + 2]) - b)) > 12 {
                    left = min(left, x)
                    right = min(right, w - 1 - x)
                    top = min(top, y)
                    bottom = min(bottom, h - 1 - y)
                }
            }
        }
        let dx = (CGFloat(left - right) * crop.width / CGFloat(w) * scale).rounded() / scale
        let dy = (CGFloat(bottom - top) * crop.height / CGFloat(h) * scale).rounded() / scale
        let balanced = crop.union(crop.offsetBy(dx: dx, dy: dy))
        sampledCrop = (crop, color, balanced)
        return (color, balanced)
    }

    func drawFilter(_ redaction: EditorRedaction, in rect: CGRect, strength: CGFloat) {
        let region = bounds.intersection(rect)
        guard !region.isEmpty else { return }
        let pixels = region.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
        let target = pixels.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
        func blackOut() {
            NSColor.black.setFill()
            target.fill()
        }
        guard let input else { return blackOut() }
        let key = "\(redaction)-\(pixels)-\(strength)" as NSString
        if let result = cache.object(forKey: key) {
            result.draw(in: target, from: .zero, operation: .copy, fraction: 1)
            return
        }
        let patch = input.cropped(to: pixels).clampedToExtent()
        let result: CIImage
        switch redaction {
        case .pixelate:
            result = patch.applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: strength * scale])
        case .smoothBlur:
            result = patch.applyingGaussianBlur(sigma: strength * scale)
        case .secureBlur:
            let cell = max(16 * scale, max(pixels.width, pixels.height) / 6) + strength * scale
            let center = CIVector(x: pixels.midX, y: pixels.midY)
            result = patch.applyingGaussianBlur(sigma: cell / 3)
                .applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: cell, kCIInputCenterKey: center])
                .applyingGaussianBlur(sigma: cell / 2)
                .composited(over: CIImage(color: .black))
        case .blackOut:
            return blackOut()
        }
        guard let cg = Self.context.createCGImage(result, from: pixels) else { return blackOut() }
        let filtered = NSImage(cgImage: cg, size: target.size)
        cache.setObject(filtered, forKey: key, cost: cg.bytesPerRow * cg.height)
        filtered.draw(in: target, from: .zero, operation: .copy, fraction: 1)
    }

    func render(_ document: EditorDocument) -> NSImage? {
        let crop = document.backdrop.layout(around: document.canvasBounds, on: self).frame
        let factor = document.outputWidth.map { $0 / crop.width } ?? scale
        guard (0...65536).contains(crop.width * factor), (0...65536).contains(crop.height * factor) else { return nil }
        let w = max(1, Int((crop.width * factor).rounded()))
        let h = max(1, Int((crop.height * factor).rounded()))
        guard w <= 65536, h <= 65536, w * h <= 150_000_000 else { return nil }
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32),
              let graphics = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        let cg = graphics.cgContext
        cg.scaleBy(x: CGFloat(w) / crop.width, y: CGFloat(h) / crop.height)
        cg.translateBy(x: -crop.minX, y: -crop.minY)
        document.draw(on: self)
        NSGraphicsContext.restoreGraphicsState()
        rep.size = document.outputWidth == nil ? crop.size : CGSize(width: CGFloat(w) / scale, height: CGFloat(h) / scale)
        let output = NSImage(size: rep.size)
        output.addRepresentation(rep)
        return output
    }
}
