import AppKit

enum EditorOptions {
    static func line(_ width: CGFloat, in rect: NSRect, color: NSColor, half: CGFloat = 5.5) {
        let path = NSBezierPath()
        path.move(to: CGPoint(x: rect.midX - half, y: rect.midY + half))
        path.line(to: CGPoint(x: rect.midX + half, y: rect.midY - half))
        path.lineWidth = width
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
    }

    static func sample(_ title: String, size: CGSize, chosen: Bool, draw: @escaping (NSRect, NSColor) -> Void, action: @escaping () -> Void) -> EditorItem {
        let item = EditorItem(title, command: action)
        let image = NSImage(size: size, flipped: true) { rect in
            draw(rect, NSColor.black.withAlphaComponent(chosen ? 1 : 0.30))
            return true
        }
        image.isTemplate = true
        item.image = image
        item.showMenuImage()
        return item
    }

    static func level(_ width: CGFloat, for tool: EditorTool) -> Int {
        let levels = tool.sizes
        return levels.indices.min { abs(levels[$0] - width) < abs(levels[$1] - width) } ?? 2
    }

    private static let textRowHeights: [CGFloat] = [19, 20, 22, 24, 28, 28, 32, 32, 36, 36, 40, 42, 34]

    static func sizes(_ canvas: EditorCanvas) -> NSMenu {
        let menu = NSMenu()
        let tool = canvas.contextTool
        let selected = level(canvas.style.width, for: tool)
        let isText = tool == .text
        for (i, width) in tool.sizes.enumerated() {
            let title = "\(Int(width)) pt"
            let dimensions = isText ? CGSize(width: 40, height: textRowHeights[i]) : CGSize(width: 23, height: 30)
            let row = sample(isText ? title : "", size: dimensions, chosen: selected == i) { rect, color in
                if isText {
                    EditorSamples.drawTextSize(width, in: CGRect(x: rect.minX, y: rect.midY - (i == 12 ? 11 : 15), width: 34, height: 30), color: color)
                } else {
                    line(CGFloat(i + 1), in: rect.offsetBy(dx: 3, dy: 1.5), color: color)
                }
            } action: { [weak canvas] in
                canvas?.setStyle { $0.width = width }
            }
            row.setAccessibilityLabel(title + (selected == i ? ", selected" : ""))
            menu.addItem(row)
        }
        return menu
    }

    static func styles(_ canvas: EditorCanvas) -> NSMenu {
        let menu = NSMenu()
        let style = canvas.style
        switch canvas.contextTool {
        case .arrow:
            for arrow in EditorArrow.choices {
                menu.addItem(sample(arrow.label, size: CGSize(width: 55, height: 36), chosen: style.arrow == arrow) { rect, color in
                    EditorSamples.drawArrow(arrow, in: CGRect(x: 4, y: rect.midY - 10, width: 42, height: 20), color: color)
                } action: { [weak canvas] in
                    canvas?.setStyle { $0.arrow = arrow }
                })
            }
        case .text:
            for fill in EditorTextBackground.choices {
                menu.addItem(sample(fill.label, size: CGSize(width: 68, height: 36), chosen: style.textBackground == fill) { rect, color in
                    EditorSamples.drawTextStyle(fill, in: CGRect(x: 4.5, y: rect.midY - 13, width: 52, height: 26), color: color)
                } action: { [weak canvas] in
                    canvas?.setStyle { $0.textBackground = fill }
                })
            }
        case .number:
            return EditorCounter.menu(canvas: canvas)
        case .pixelate, .blur:
            for type in EditorRedaction.allCases {
                let chosen = style.redaction == type
                let item = sample(type.label, size: CGSize(width: 20, height: 30), chosen: chosen) { rect, color in
                    redaction(type, in: rect, color: color, size: 14)
                } action: { [weak canvas] in
                    canvas?.changeRedaction(type)
                }
                item.setAccessibilityLabel(type.label + (chosen ? ", selected" : ""))
                menu.addItem(item)
            }
        case .spotlight:
            for shape in EditorSpotlight.allCases {
                let chosen = style.spotlight == shape
                let item = sample("", size: CGSize(width: 20, height: 30), chosen: chosen) { rect, color in
                    spotlight(shape, in: rect.offsetBy(dx: 0.5, dy: 2), color: color, size: CGSize(width: 17, height: 14))
                } action: { [weak canvas] in
                    canvas?.setStyle { $0.spotlight = shape }
                }
                item.setAccessibilityLabel(shape.label + (chosen ? ", selected" : ""))
                menu.addItem(item)
            }
        default: break
        }
        return menu
    }

    static func redaction(_ type: EditorRedaction, in rect: NSRect, color: NSColor, size: CGFloat = 12) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.midX, y: rect.midY)
        if type == .pixelate {
            context.scaleBy(x: size / 12, y: size / 12)
            EditorGlyphs.draw(7, in: .zero, color: color)
            return
        }
        context.scaleBy(x: size / 28, y: size / 28)
        context.translateBy(x: -14, y: -14)
        context.setFillColor(color.cgColor)
        let path = CGMutablePath()
        if type == .blackOut {
            path.move(to: CGPoint(x: 10, y: 0))
            path.addCurve(to: CGPoint(x: 0, y: 14), control1: CGPoint(x: 4, y: 1), control2: CGPoint(x: 0, y: 7))
            path.addCurve(to: CGPoint(x: 14, y: 28), control1: CGPoint(x: 0, y: 22), control2: CGPoint(x: 6, y: 28))
            path.addCurve(to: CGPoint(x: 28, y: 19), control1: CGPoint(x: 20, y: 28), control2: CGPoint(x: 26, y: 25))
            path.addQuadCurve(to: CGPoint(x: 27, y: 18), control: CGPoint(x: 28.5, y: 17.5))
            path.addCurve(to: CGPoint(x: 11, y: 1), control1: CGPoint(x: 14, y: 22), control2: CGPoint(x: 6, y: 13))
            path.addQuadCurve(to: CGPoint(x: 10, y: 0), control: CGPoint(x: 11.5, y: -0.5))
        } else {
            path.move(to: CGPoint(x: 14, y: 28))
            path.addCurve(to: CGPoint(x: 4, y: 18), control1: CGPoint(x: 8, y: 28), control2: CGPoint(x: 4, y: 24))
            path.addCurve(to: CGPoint(x: 12, y: 1.3), control1: CGPoint(x: 4, y: 13), control2: CGPoint(x: 9, y: 5))
            path.addQuadCurve(to: CGPoint(x: 16, y: 1.3), control: CGPoint(x: 14, y: -1.3))
            if type == .secureBlur {
                path.addQuadCurve(to: CGPoint(x: 22.5, y: 12), control: CGPoint(x: 20, y: 6))
                path.addQuadCurve(to: CGPoint(x: 15, y: 19), control: CGPoint(x: 15, y: 11))
                path.addQuadCurve(to: CGPoint(x: 14, y: 22), control: CGPoint(x: 14, y: 20))
                path.closeSubpath()
                path.addRoundedRect(in: CGRect(x: 16, y: 20, width: 12, height: 10), cornerWidth: 2, cornerHeight: 2)
                path.move(to: CGPoint(x: 17.5, y: 20))
                path.addLine(to: CGPoint(x: 17.5, y: 18.5))
                path.addArc(center: CGPoint(x: 22, y: 18.5), radius: 4.5, startAngle: .pi, endAngle: 0, clockwise: false)
                path.addLine(to: CGPoint(x: 26.5, y: 20))
                path.addLine(to: CGPoint(x: 24, y: 20))
                path.addLine(to: CGPoint(x: 24, y: 18.5))
                path.addArc(center: CGPoint(x: 22, y: 18.5), radius: 2, startAngle: 0, endAngle: -.pi, clockwise: true)
                path.addLine(to: CGPoint(x: 20, y: 20))
            } else {
                path.addCurve(to: CGPoint(x: 24, y: 18), control1: CGPoint(x: 19, y: 5), control2: CGPoint(x: 24, y: 13))
                path.addCurve(to: CGPoint(x: 14, y: 28), control1: CGPoint(x: 24, y: 24), control2: CGPoint(x: 20, y: 28))
            }
        }
        path.closeSubpath()
        context.addPath(path)
        context.fillPath()
    }

    static func spotlight(_ shape: EditorSpotlight, in rect: NSRect, color: NSColor, size: CGSize = CGSize(width: 14, height: 10)) {
        let frame = CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
        let path = NSBezierPath(cgPath: shape.path(in: frame, radius: 3))
        path.lineWidth = 2
        color.setStroke()
        path.stroke()
    }

    static func letter(in rect: NSRect, color: NSColor) {
        let a = "A" as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont(name: "Georgia-Italic", size: 19) ?? .boldSystemFont(ofSize: 18), .foregroundColor: color]
        let size = a.size(withAttributes: attributes)
        a.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2 - 0.5), withAttributes: attributes)
    }
}
