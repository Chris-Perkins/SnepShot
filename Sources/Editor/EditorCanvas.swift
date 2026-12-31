import AppKit

extension EditorTool {
    var persistedWidthRange: ClosedRange<CGFloat> { 1...(self == .text ? 288 : 96) }
}

private extension EditorTool {
    var styleKey: String { "editorStyle.\(self)" }

    static func validColor(_ color: NSColor) -> Bool {
        guard let rgb = color.usingColorSpace(.sRGB) else { return false }
        return [rgb.redComponent, rgb.greenComponent, rgb.blueComponent, rgb.alphaComponent].allSatisfy { (0...1).contains($0) }
    }

    var preferredStyle: EditorStyle {
        var style = EditorStyle(self)
        guard let saved = prefs.dictionary(forKey: styleKey) else { return style }
        if let width = saved["width"] as? Double, persistedWidthRange.contains(CGFloat(width)) { style.width = CGFloat(width) }
        if let data = saved["color"] as? Data,
           let color = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: data),
           Self.validColor(color) {
            style.color = color
        }
        if let filled = saved["filled"] as? Bool { style.filled = filled }
        if let shadow = saved["shadow"] as? Bool { style.shadow = shadow }
        if let value = saved["arrow"] as? String, let arrow = EditorArrow(rawValue: value) { style.arrow = arrow }
        if let value = saved["textBackground"] as? String, let background = EditorTextBackground(rawValue: value) {
            style.textBackground = background
        }
        if let value = saved["redaction"] as? String, let redaction = EditorRedaction(rawValue: value), redaction.tool == self {
            style.redaction = redaction
        }
        if self == .spotlight {
            style.spotlight = (saved["spotlight"] as? String).flatMap(EditorSpotlight.init(rawValue:)) ?? (style.filled ? .ellipse : .rounded)
        }
        return style
    }

    func rememberStyleChanges(from old: EditorStyle, to new: EditorStyle) -> Bool {
        var changes: [String: Any] = [:]
        if new.width != old.width {
            guard persistedWidthRange.contains(new.width) else { return false }
            changes["width"] = Double(new.width)
        }
        if new.color != old.color {
            guard Self.validColor(new.color),
                  let data = try? NSKeyedArchiver.archivedData(withRootObject: new.color, requiringSecureCoding: true) else { return false }
            changes["color"] = data
        }
        if new.filled != old.filled { changes["filled"] = new.filled }
        if new.shadow != old.shadow { changes["shadow"] = new.shadow }
        if new.arrow != old.arrow { changes["arrow"] = new.arrow.rawValue }
        if new.textBackground != old.textBackground { changes["textBackground"] = new.textBackground.rawValue }
        if new.redaction != old.redaction { changes["redaction"] = new.redaction.rawValue }
        if new.spotlight != old.spotlight { changes["spotlight"] = new.spotlight.rawValue }
        guard !changes.isEmpty else { return false }
        let saved = prefs.dictionary(forKey: styleKey) ?? [:]
        prefs.set(saved.merging(changes) { _, latest in latest }, forKey: styleKey)
        return true
    }
}

private final class EditorTextInput: NSTextView {
    var onFinish: ((Bool) -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onFinish?(false)
        } else if [36, 76].contains(event.keyCode), !event.modifierFlags.contains(.shift) {
            onFinish?(true)
        } else if event.modifierFlags.contains(.shift), event.keyCode == 36 {
            insertNewlineIgnoringFieldEditor(self)
        } else {
            super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a": selectAll(self)
            case "c": copy(self)
            case "v": pasteAsPlainText(self)
            case "x": cut(self)
            case "z":
                if event.modifierFlags.contains(.shift) { undoManager?.redo() } else { undoManager?.undo() }
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

final class EditorCanvas: NSView, NSTextViewDelegate {
    private enum Drag {
        case new, move(started: Bool), resize(Int, offset: CGPoint), crop, resizeCrop(Int), moveCrop, pan
        case drawOrSelect(Int?)
    }

    private let original: EditorSource
    var source: EditorSource { document.transformedSource ?? original }
    private(set) var document: EditorDocument
    private var past: [EditorDocument] = []
    private var future: [EditorDocument] = []
    private var prior: EditorDocument?
    private var cropBefore: CGRect?
    var cropSession: EditorCrop? { didSet { needsDisplay = true } }
    private var drag: Drag?
    private var origin = CGPoint.zero
    private var input: EditorTextInput?
    private var textDraft: EditorMark?
    var drawingLocked: Bool {
        get { !prefs.bool(forKey: "unlockDrawing") }
        set { prefs.set(!newValue, forKey: "unlockDrawing") }
    }
    private var draggingStrength = false
    private var draggingSlider = false
    private(set) var selected: Int?
    private(set) var cropSelection: CGRect?
    private(set) var tool: EditorTool = .rectangle
    private(set) var zoom: CGFloat = 1
    private(set) var autoFit = true
    var onChange: (() -> Void)?
    var onChooseImage: (() -> Void)?
    var onShortcut: ((NSEvent) -> Bool)?
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }
    var typing: Bool { input != nil }
    var isManipulating: Bool { drag != nil }
    var contextTool: EditorTool { selected.map { document.marks[$0].tool } ?? tool }
    private(set) var preferredRedaction: EditorTool {
        get { prefs.bool(forKey: "editorRedactionBlur") ? .blur : .pixelate }
        set { prefs.set(newValue == .blur, forKey: "editorRedactionBlur") }
    }
    var style: EditorStyle { textDraft?.style ?? selected.map { document.marks[$0].style } ?? tool.preferredStyle }
    var counter: EditorCounter { document.counter }
    override var acceptsFirstResponder: Bool { true }

    private var imageOrigin: CGPoint {
        let rect = prior?.frame ?? document.frame
        return CGPoint(x: bounds.midX - rect.midX * zoom, y: bounds.midY - rect.midY * zoom)
    }

    private func position(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * zoom + imageOrigin.x, y: point.y * zoom + imageOrigin.y)
    }

    private func inside(_ event: NSEvent, clamped: Bool = true, offset: CGPoint = .zero) -> CGPoint {
        let local = convert(event.locationInWindow, from: nil)
        let x = (local.x - imageOrigin.x) / zoom + offset.x, y = (local.y - imageOrigin.y) / zoom + offset.y
        let frame = document.canvasBounds
        return clamped ? CGPoint(x: min(frame.maxX, max(frame.minX, x)), y: min(frame.maxY, max(frame.minY, y))) : CGPoint(x: x, y: y)
    }

    init(_ image: NSImage) {
        original = EditorSource(image)
        document = EditorDocument(crop: original.bounds, originalSource: original)
        super.init(frame: CGRect(origin: .zero, size: image.size))
        registerForDraggedTypes(LocalFiles.imagePasteboardTypes)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .cursorUpdate, .mouseMoved], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    func cursor(at point: CGPoint) -> NSCursor {
        if let input, input.frame.contains(position(point)) { return .iBeam }
        guard document.canvasBounds.contains(point) else { return .arrow }
        if tool == .crop { return .crosshair }
        if let selected, handle(document.marks[selected].handles, at: point) != nil { return .arrow }
        if let index = hit(point) {
            if document.marks[index].tool == .text { return .iBeam }
            if !drawsOverMark(at: index) { return .arrow }
        }
        if tool == .text { return .iBeam }
        return tool == .select ? .arrow : .crosshair
    }

    override func cursorUpdate(with event: NSEvent) {
        guard drag == nil else { return }
        cursor(at: inside(event, clamped: false)).set()
    }

    override func mouseMoved(with event: NSEvent) {
        cursorUpdate(with: event)
    }

    func layoutImage(zoom value: CGFloat? = nil, fit: Bool? = nil, anchor: CGPoint? = nil) {
        guard let container = enclosingScrollView else { return }
        let rect = document.frame
        let viewport = container.contentSize
        guard viewport.width > 0 && viewport.height > 0 else { return }
        let center = anchor ?? CGPoint(x: visibleRect.midX, y: visibleRect.midY)
        let fraction = CGPoint(x: (center.x - imageOrigin.x) / zoom, y: (center.y - imageOrigin.y) / zoom)
        let offset = CGPoint(x: center.x - visibleRect.minX, y: center.y - visibleRect.minY)
        if let fit { autoFit = fit }
        if autoFit {
            zoom = max(0.001, min(1, (viewport.width - 150) / rect.width, (viewport.height - 100) / rect.height))
        } else if let value {
            zoom = min(8, max(0.001, value))
        }
        let contentWidth = rect.width * zoom, contentHeight = rect.height * zoom
        frame.size = CGSize(width: contentWidth <= viewport.width + 0.01 ? viewport.width : ceil(contentWidth + 150),
                            height: contentHeight <= viewport.height + 0.01 ? viewport.height : ceil(contentHeight + 100))
        let after = position(fraction)
        if !autoFit {
            scroll(CGPoint(x: after.x - offset.x, y: after.y - offset.y))
        }
        layoutTextInput()
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    func changeZoom(_ value: CGFloat? = nil, anchor: CGPoint? = nil) {
        layoutImage(zoom: value, fit: value == nil, anchor: anchor)
        onChange?()
    }

    override func magnify(with event: NSEvent) {
        changeZoom(zoom * (1 + event.magnification), anchor: convert(event.locationInWindow, from: nil))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        let frame = document.frame
        cg.saveGState()
        cg.translateBy(x: imageOrigin.x, y: imageOrigin.y)
        cg.scaleBy(x: zoom, y: zoom)
        cg.saveGState()
        cg.setShadow(offset: CGSize(width: 0, height: -2), blur: 6, color: NSColor.black.withAlphaComponent(0.33).cgColor)
        cg.setFillColor(NSColor(white: 0.24, alpha: 1).cgColor)
        cg.fill(frame)
        cg.restoreGState()
        cg.interpolationQuality = zoom >= 2 ? .none : .high
        document.draw(on: source, excluding: typing ? selected : nil)
        textDraft?.draw(on: source)
        if let crop = cropSelection, let cropSession {
            let extended = CGRect(x: -imageOrigin.x / zoom, y: -imageOrigin.y / zoom, width: bounds.width / zoom, height: bounds.height / zoom)
            let background = NSBezierPath(rect: extended)
            background.appendRect(document.canvasBounds)
            background.windingRule = .evenOdd
            cropSession.color.setFill()
            background.fill()
            cropSession.draw(crop, zoom: zoom, canvas: extended)
        } else if let selected, !typing, drag == nil {
            if document.marks[selected].tool == .image { cg.clip(to: document.canvasBounds) }
            document.marks[selected].drawSelection(zoom: zoom)
        }
        cg.restoreGState()
        if let crop = cropSelection, drag != nil {
            let width = Int((crop.width * source.scale).rounded())
            let height = Int((crop.height * source.scale).rounded())
            let text = "\(width) × \(height) px" as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white]
            let size = text.size(withAttributes: attributes)
            let edge = position(CGPoint(x: crop.midX, y: crop.minY))
            let x = max(visibleRect.minX + 12, min(visibleRect.maxX - size.width - 12, edge.x - size.width / 2))
            let y = max(visibleRect.minY + 12, edge.y - size.height - 16)
            let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
            NSColor.black.withAlphaComponent(0.78).setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: -8, dy: -4), xRadius: 7, yRadius: 7).fill()
            text.draw(at: rect.origin, withAttributes: attributes)
        }
    }

    private func update(layout: Bool = false) {
        if layout { layoutImage() }
        needsDisplay = true
        onChange?()
    }

    private func record(_ snapshot: EditorDocument) {
        past.append(snapshot)
        if past.count > 100 { past.removeFirst() }
        future.removeAll()
    }

    private func clearGesture() {
        drag = nil
        prior = nil
        cropBefore = nil
    }

    func undoChange(_ redo: Bool = false) {
        draggingSlider = false
        finishText(true)
        if drag != nil { cancel(); return }
        if cropSelection != nil { cancel(); return }
        if redo {
            guard let next = future.popLast() else { return }
            past.append(document)
            document = next
        } else {
            guard let last = past.popLast() else { return }
            future.append(document)
            document = last
        }
        selected = nil
        relayoutImages()
    }

    func transformImage(_ transform: EditorTransform) {
        finishText(true)
        let isCropping = cropSession != nil
        if !isCropping { choose(.select) }
        let mapping = transform.mapping(source.bounds.size)
        guard let result = transform.render(source.image) else { return }
        if !isCropping { record(document) }
        if isCropping {
            cropSelection = cropSelection?.applying(mapping).standardized
            if let ratio = cropSession?.ratio, transform == .right || transform == .left { cropSession?.ratio = 1 / ratio }
        }
        document.transformedSource = EditorSource(result)
        document.crop = document.crop.applying(mapping).standardized
        document.marks = document.marks.map { item in
            var mark = item
            mark.points = item.points.map { $0.applying(mapping) }
            if let image = item.image { mark.image = transform.render(image) ?? image }
            if item.tool == .text {
                let center = CGPoint(x: item.bounds.midX, y: item.bounds.midY).applying(mapping)
                mark.move(center.x-mark.bounds.midX, center.y-mark.bounds.midY)
            }
            return mark
        }
        update(layout: true)
    }

    func restore(_ project: EditorDocument) {
        document = project
        document.originalSource = original
        choose(.select)
        update(layout: true)
    }

    func choose(_ newTool: EditorTool) {
        finishText(true)
        if drag != nil { cancel() }
        if newTool == .image { onChooseImage?(); return }
        if let session = cropSession {
            document = session.original
            cropSession = nil
        }
        if newTool == .crop {
            cropSession = EditorCrop(original: document, tool: tool, color: EditorCrop.color(of: source.image))
            cropSelection = document.canvasBounds
        } else {
            cropSelection = nil
        }
        selected = nil
        tool = newTool
        if newTool == .highlighter { source.highlight.prepare(source.image) }
        if newTool.isFilter { preferredRedaction = newTool }
        window?.makeFirstResponder(self)
        window?.invalidateCursorRects(for: self)
        update()
    }

    func cancel() {
        if typing { finishText(false); return }
        if drag != nil {
            if let prior {
                document = prior
                cropSelection = cropBefore
                selected = nil
            }
            clearGesture()
            update()
        } else if let session = cropSession {
            choose(session.tool)
            changeZoom()
        } else {
            choose(.select)
        }
    }

    func changeRedaction(_ redaction: EditorRedaction) {
        let type = redaction.tool
        let current = type.preferredStyle
        var next = current
        next.redaction = redaction
        _ = type.rememberStyleChanges(from: current, to: next)
        guard let selected, document.marks[selected].tool.isFilter else {
            choose(type)
            return
        }
        preferredRedaction = type
        if tool.isFilter { tool = type }
        if document.marks[selected].style.redaction != redaction {
            record(document)
            document.marks[selected].tool = type
            document.marks[selected].style.redaction = redaction
        }
        update()
    }

    func setStyle(_ change: (inout EditorStyle) -> Void) {
        let current = style
        var next = current
        change(&next)
        guard contextTool.rememberStyleChanges(from: current, to: next) else { return }
        if typing {
            textDraft?.style = next
            layoutTextInput()
        } else if let selected {
            record(document)
            document.marks[selected].style = next
        }
        update()
    }

    func setStrength(_ value: CGFloat) {
        let type = contextTool
        guard type == .spotlight || type.isFilter else { return }
        let current = style
        var next = current
        next.width = value
        let tracking = NSApp.currentEvent?.type == .leftMouseDragged
        defer { draggingStrength = tracking }
        guard type.rememberStyleChanges(from: current, to: next) else { return }
        if let selected {
            if !draggingStrength || NSApp.currentEvent?.type == .leftMouseDown { record(document) }
            if type == .spotlight {
                for i in document.marks.indices where document.marks[i].tool == type {
                    document.marks[i].style.width = value
                }
            } else {
                document.marks[selected].style = next
            }
        }
        update()
    }

    func setCounter(continuing: Bool = false, _ change: (inout EditorCounter) -> Void) {
        var next = counter
        change(&next)
        guard next != counter, EditorCounter.starts.contains(next.startingNumber) else { return }
        if !continuing { record(document) }
        document.counter = next
        for index in document.marks.indices {
            if let ordinal = document.marks[index].numberIndex {
                document.marks[index].setNumber(ordinal, using: next)
            }
        }
        update()
    }

    func setBackdrop(continuing: Bool = false, _ change: (inout EditorBackdrop) -> Void) {
        finishText(true)
        if !draggingSlider { record(document) }
        change(&document.backdrop)
        draggingSlider = continuing
        update(layout: true)
    }

    func resizeImage(width: CGFloat, height: CGFloat?, flatten: Bool) -> Bool {
        finishText(true)
        let region = cropSelection ?? document.canvasBounds
        guard region.width > 0 && region.height > 0 else { return false }
        let height = height ?? max(1, (width * region.height / region.width).rounded())
        guard width.isFinite, height.isFinite, (1...65536).contains(width), (1...65536).contains(height),
              width * height <= 150_000_000, let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width), pixelsHigh: Int(height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return false }
        let size = CGSize(width: width / source.scale, height: height / source.scale)
        let x = size.width / region.width, y = size.height / region.height
        let mapping = CGAffineTransform(a: x, b: 0, c: 0, d: y, tx: -x * region.minX, ty: -y * region.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        context.cgContext.scaleBy(x: source.scale, y: source.scale)
        context.cgContext.concatenate(mapping)
        if !document.crop.contains(region) {
            if let cropSession {
                cropSession.color.setFill()
                region.fill()
            } else {
                source.drawMargin(in: region)
            }
        }
        var content = document
        content.backdrop = EditorBackdrop()
        if !flatten { content.marks.removeAll() }
        content.draw(on: source)
        NSGraphicsContext.restoreGraphicsState()
        bitmap.size = size
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        if cropSession == nil { record(document) }
        document.transformedSource = EditorSource(image)
        document.crop = CGRect(origin: .zero, size: size)
        document.outputWidth = nil
        if flatten {
            document.marks.removeAll()
        } else {
            document.marks = document.marks.compactMap { $0.croppedImage(to: region) }.map { item in
                var next = item
                next.points = item.points.map { $0.applying(mapping) }
                if item.tool.hasColor {
                    let range = item.tool.persistedWidthRange
                    next.style.width = min(range.upperBound, max(range.lowerBound, item.style.width * min(x, y)))
                }
                return next
            }
        }
        selected = nil
        if cropSession != nil {
            cropSelection = document.canvasBounds
            cropSession?.ratio = nil
        }
        changeZoom()
        return true
    }

    func setCropRatio(_ ratio: CGFloat?, preservingSelection: Bool = false) {
        guard cropSession != nil else { return }
        if let ratio, (!ratio.isFinite || ratio <= 0) { return }
        cropSession?.ratio = ratio
        let current = preservingSelection ? cropSelection ?? document.canvasBounds : document.canvasBounds
        if let ratio {
            var selection = EditorCrop.fit(ratio, in: document.canvasBounds)
            selection.origin.x = max(document.canvasBounds.minX, min(document.canvasBounds.maxX - selection.width, current.midX - selection.width / 2))
            selection.origin.y = max(document.canvasBounds.minY, min(document.canvasBounds.maxY - selection.height, current.midY - selection.height / 2))
            if preservingSelection && abs(current.width - current.height * ratio) * source.scale < 1 {
                cropSelection = current
            } else {
                cropSelection = selection
            }
        } else {
            cropSelection = current
        }
        update()
    }

    func applyCrop() {
        guard let cropSelection, let session = cropSession else { return }
        let scale = source.scale
        let rect = cropSelection.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
            .applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
        guard rect.width > 0 && rect.height > 0 else { cancel(); return }
        if rect == document.canvasBounds {
            record(session.original)
            clearGesture()
            cropSession = nil
            self.cropSelection = nil
            choose(session.tool)
            changeZoom()
            return
        }
        let visible = document.marks.compactMap { $0.croppedImage(to: rect) }
        if document.crop.contains(rect) {
            document.crop = rect
            document.marks = visible
        } else {
            guard let expanded = session.expanded(rect, from: source, crop: document.crop) else { NSSound.beep(); return }
            document.transformedSource = expanded
            document.crop = expanded.bounds
            document.marks = visible
            for i in document.marks.indices { document.marks[i].move(-rect.minX, -rect.minY) }
        }
        record(session.original)
        clearGesture()
        cropSession = nil
        self.cropSelection = nil
        choose(session.tool)
        changeZoom()
    }

    func export() -> NSImage? {
        finishText(true)
        if cropSelection != nil { applyCrop(); if cropSession != nil { return nil } }
        return source.render(document)
    }

    private func hit(_ point: CGPoint) -> Int? {
        let marks = document.marks
        let indices = marks.indices.reversed()
        let margin = 4 / zoom
        if let black = indices.first(where: { marks[$0].isBlackout && marks[$0].bounds.contains(point) }) {
            return black
        }
        var spotlight: Int?
        var image: Int?
        for index in indices {
            if typing && index == selected { continue }
            let mark = marks[index]
            guard !mark.isBlackout, mark.hit(point, margin: margin) else { continue }
            switch mark.tool {
            case .image: if image == nil { image = index }
            case .spotlight: if spotlight == nil { spotlight = index }
            default: return index
            }
        }
        return spotlight ?? image
    }

    private func handle(_ handles: [CGPoint], at point: CGPoint) -> Int? {
        var best: Int?
        var distance = 8 / zoom
        for (index, anchor) in handles.enumerated() {
            let offset = hypot(anchor.x - point.x, anchor.y - point.y)
            if offset < distance {
                best = index
                distance = offset
            }
        }
        return best
    }

    private func add(_ mark: EditorMark) {
        document.marks.append(mark)
        selected = document.marks.count - 1
    }

    private func drawsOverMark(at index: Int) -> Bool {
        if tool == .select { return false }
        if (tool == .pen || tool == .highlighter) && drawingLocked { return true }
        return document.marks[index].tool == .image && selected != index
    }

    private func beginDrag(_ event: NSEvent) {
        origin = inside(event)
        let raw = inside(event, clamped: false)
        let inBounds = document.canvasBounds.contains(raw)
        prior = document
        cropBefore = cropSelection
        if tool == .crop {
            origin = raw
            if let crop = cropSelection, let handle = handle(EditorCrop.handles(crop), at: raw) {
                drag = .resizeCrop(handle)
            } else if let crop = cropSelection, crop.contains(raw) {
                if event.clickCount > 1 { clearGesture(); applyCrop() } else { drag = .moveCrop }
            } else {
                cropSelection = nil
                drag = .crop
            }
            return
        }
        if let selected, !drawsOverMark(at: selected), let handle = handle(document.marks[selected].handles, at: raw) {
            let anchor = document.marks[selected].handles[handle]
            drag = .resize(handle, offset: CGPoint(x: anchor.x - raw.x, y: anchor.y - raw.y))
            return
        }
        let command = event.modifierFlags.contains(.command)
        if inBounds, let index = hit(raw) {
            if !command && drawsOverMark(at: index) {
                if tool == .text || tool == .number { beginMark() }
                else { drag = .drawOrSelect(index) }
                return
            }
            selected = index
            drag = .move(started: false)
            return
        }
        let deselect = selected != nil && (tool == .text || tool == .number)
        let deferStroke = selected != nil && (tool == .pen || tool == .highlighter)
        selected = nil
        guard inBounds, !command, !deselect, tool != .select else { clearGesture(); return }
        if deferStroke { drag = .drawOrSelect(nil) }
        else { beginMark() }
    }

    private func beginMark() {
        selected = nil
        var mark = EditorMark(tool: tool, style: style, points: [origin])
        switch tool {
        case .text:
            clearGesture()
            beginText(mark)
        case .number:
            let last = document.marks.lazy.compactMap(\.numberIndex).max() ?? 0
            guard last < Int(Int32.max) else { clearGesture(); return }
            mark.setNumber(last + 1, using: counter)
            add(mark)
            drag = .new
        default:
            if tool != .pen && tool != .highlighter { mark.points.append(origin) }
            add(mark)
            drag = .new
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard drag == nil else { return }
        finishText(true)
        window?.makeFirstResponder(self)
        beginDrag(event)
        update()
    }

    override func otherMouseDown(with event: NSEvent) {
        guard drag == nil else { return }
        origin = event.locationInWindow
        drag = .pan
    }

    override func otherMouseDragged(with event: NSEvent) {
        guard case .pan = drag, let container = enclosingScrollView else { return }
        let here = event.locationInWindow
        let current = container.contentView.bounds.origin
        scroll(CGPoint(x: current.x + origin.x - here.x, y: current.y + origin.y - here.y))
        origin = here
    }

    override func otherMouseUp(with event: NSEvent) {
        guard case .pan = drag else { return }
        clearGesture()
        needsDisplay = true
    }

    private func constrained(_ target: CGPoint, from start: CGPoint, square: Bool) -> CGPoint {
        let dx = target.x - start.x, dy = target.y - start.y
        if square {
            let side = min(abs(dx), abs(dy))
            return CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
        }
        let angle = (atan2(dy, dx) * 4 / .pi).rounded() * .pi / 4
        let length = hypot(dx, dy)
        return CGPoint(x: start.x + cos(angle) * length, y: start.y + sin(angle) * length)
    }

    override func mouseDragged(with event: NSEvent) {
        if case .drawOrSelect = drag {
            let point = inside(event, clamped: false)
            guard hypot(point.x - origin.x, point.y - origin.y) * zoom >= 2 else { return }
            beginMark()
        }
        guard let drag, let prior else { return }
        autoscroll(with: event)
        let imageDrag = selected.map { document.marks[$0].tool == .image } ?? false
        let point = inside(event, clamped: tool != .crop && !imageDrag)
        let shift = event.modifierFlags.contains(.shift)
        switch drag {
        case .crop:
            cropSelection = cropSession?.dragged(point, anchor: origin, before: nil, handle: nil, bounds: document.canvasBounds, zoom: zoom, flags: event.modifierFlags)
        case .resizeCrop(let handle):
            guard let cropBefore else { return }
            let anchor = cropBefore.editorCorners[(handle + 2) % 4]
            cropSelection = cropSession?.dragged(point, anchor: anchor, before: cropBefore, handle: handle, bounds: document.canvasBounds, zoom: zoom, flags: event.modifierFlags)
        case .moveCrop:
            guard let base = cropBefore else { return }
            var moved = base.offsetBy(dx: point.x - origin.x, dy: point.y - origin.y)
            if let session = cropSession, session.snap != event.modifierFlags.contains(.command) {
                let limit = 8 / zoom
                if abs(moved.minX - document.canvasBounds.minX) < limit { moved.origin.x = document.canvasBounds.minX }
                else if abs(moved.maxX - document.canvasBounds.maxX) < limit { moved.origin.x = document.canvasBounds.maxX - moved.width }
                if abs(moved.minY - document.canvasBounds.minY) < limit { moved.origin.y = document.canvasBounds.minY }
                else if abs(moved.maxY - document.canvasBounds.maxY) < limit { moved.origin.y = document.canvasBounds.maxY - moved.height }
            }
            cropSelection = moved
        case .move(let started):
            guard var index = selected else { return }
            if !started {
                guard hypot(point.x - origin.x, point.y - origin.y) * zoom >= 2 else { return }
                self.drag = .move(started: true)
                if shift {
                    add(document.marks[index])
                    index = document.marks.count - 1
                }
            }
            document.marks[index].move(point.x - origin.x, point.y - origin.y)
            origin = point
        case .resize(let handle, let offset):
            guard let selected, prior.marks.indices.contains(selected) else { return }
            var mark = prior.marks[selected]
            var target = inside(event, clamped: mark.tool != .image, offset: offset)
            if mark.tool == .image {
                let rect = mark.resizedImageRect(handle: handle, toward: target, proportional: !shift)
                mark.points = [rect.origin, rect.editorCorners[2]]
                document.marks[selected] = mark
                needsDisplay = true
                return
            }
            if shift && mark.tool.hasEndpoints && handle < 2 {
                target = constrained(target, from: mark.handles[1 - handle], square: false)
            } else if shift && mark.tool.canFill {
                target = constrained(target, from: mark.handles[(handle + 2) % 4], square: true)
            }
            mark.resize(handle, to: target)
            document.marks[selected] = mark
        case .new:
            guard let selected else { return }
            if tool == .pen || tool == .highlighter {
                if shift {
                    document.marks[selected].points = [origin, constrained(point, from: origin, square: false)]
                } else {
                    document.marks[selected].points.append(point)
                }
            } else if tool == .number {
                document.marks[selected].points = [point]
            } else {
                document.marks[selected].points[1] = shift ? constrained(point, from: origin, square: !tool.hasEndpoints) : point
            }
        case .pan, .drawOrSelect: break
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let prior, let drag else { return }
        defer {
            clearGesture()
            if prior.frame != document.frame { relayoutImages() }
            else { update() }
        }
        if tool == .crop {
            if (cropSelection?.width ?? 0) * zoom < 2 || (cropSelection?.height ?? 0) * zoom < 2 { cropSelection = cropBefore ?? document.canvasBounds }
            return
        }
        if case .drawOrSelect(let index) = drag {
            selected = index
            if let index { editTextIfNeeded(at: index, event: event) }
            return
        }
        guard let selected else { return }
        if case .new = drag, tool == .highlighter {
            var stroke = document.marks[selected]
            source.highlight.snap(&stroke)
            if !document.marks.contains(where: { $0.tool == .image && $0.bounds.intersects(stroke.bounds) }) {
                document.marks[selected] = stroke
            }
        }
        let mark = document.marks[selected]
        switch drag {
        case .new:
            if ![.pen, .highlighter, .number].contains(mark.tool),
               (mark.tool.hasEndpoints ? hypot(mark.bounds.width, mark.bounds.height) < 1 : min(mark.bounds.width, mark.bounds.height) < 1) {
                document = prior
                self.selected = nil
                return
            }
        case .move, .resize:
            if prior.marks.indices.contains(selected) && prior.marks[selected].points == mark.points {
                if case .move(false) = drag { editTextIfNeeded(at: selected, event: event) }
                return
            }
        default: return
        }
        if mark.tool == .image && !canRender(document.canvasBounds) {
            document = prior
            self.selected = nil
            NSSound.beep()
            return
        }
        if case .new = drag {
            self.selected = nil
        }
        record(prior)
    }

    private func editTextIfNeeded(at index: Int, event: NSEvent) {
        let mark = document.marks[index]
        guard mark.tool == .text, event.modifierFlags.intersection([.shift, .command]).isEmpty else { return }
        beginText(mark)
        guard let field = input, event.clickCount == 1 else { return }
        let point = field.convert(event.locationInWindow, from: nil)
        let insertion = field.characterIndexForInsertion(at: point)
        field.setSelectedRange(NSRange(location: insertion, length: 0))
    }

    private func beginText(_ mark: EditorMark) {
        textDraft = mark
        let field = EditorTextInput()
        field.delegate = self
        field.string = mark.label
        field.isRichText = false
        field.isAutomaticQuoteSubstitutionEnabled = false
        field.isAutomaticDashSubstitutionEnabled = false
        field.isAutomaticSpellingCorrectionEnabled = false
        field.drawsBackground = false
        field.allowsUndo = true
        field.isHorizontallyResizable = false
        field.isVerticallyResizable = false
        field.textContainer?.lineFragmentPadding = 0
        field.textContainer?.widthTracksTextView = false
        field.textColor = .clear
        field.selectedTextAttributes = [.foregroundColor: NSColor.clear, .backgroundColor: NSColor.selectedTextBackgroundColor.withAlphaComponent(0.45)]
        field.wantsLayer = true
        field.layer?.borderColor = NSColor.controlAccentColor.cgColor
        field.onFinish = { [weak self] commit in self?.finishText(commit) }
        input = field
        addSubview(field)
        layoutTextInput()
        window?.makeFirstResponder(field)
        field.selectAll(nil)
    }

    private func layoutTextInput() {
        guard let field = input, let mark = textDraft else { return }
        let style = mark.style
        let pt = position(mark.start)
        let inset = CGSize(width: max(3 / zoom, style.textPadding.width), height: max(3 / zoom, style.textPadding.height))
        let string = field.string
        let label = string.isEmpty || string.last?.isNewline == true ? string + " " : string
        textDraft?.label = label
        let size = style.textSize(label)
        let w = size.width + 2 * inset.width
        let h = size.height + 2 * inset.height
        if field.font != style.textFont { field.font = style.textFont }
        field.insertionPointColor = style.textBackground == .outlined ? style.color : style.textInk
        field.textContainerInset = inset
        field.frame = CGRect(x: pt.x - inset.width * zoom, y: pt.y - (h - inset.height) * zoom, width: w * zoom, height: h * zoom)
        field.bounds.size = CGSize(width: w, height: h)
        field.textContainer?.containerSize = size
        field.layer?.cornerRadius = style.textCornerRadius(for: field.bounds)
        field.layer?.borderWidth = 1 / zoom
    }

    func textDidChange(_ notification: Notification) {
        layoutTextInput()
        needsDisplay = true
    }

    func textDidEndEditing(_ notification: Notification) {
        finishText(true)
    }

    func finishText(_ commit: Bool) {
        guard let field = input, var mark = textDraft else { return }
        input = nil
        textDraft = nil
        field.delegate = nil
        mark.label = field.string
        field.removeFromSuperview()
        if commit, !mark.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let selected {
                if document.marks[selected].label != mark.label || document.marks[selected].style != mark.style {
                    record(document)
                    document.marks[selected] = mark
                }
            } else {
                record(document)
                add(mark)
            }
        }
        window?.makeFirstResponder(self)
        update()
    }

    private func canRender(_ area: CGRect) -> Bool {
        let width = area.width * source.scale, height = area.height * source.scale
        return (0...65536).contains(width) && (0...65536).contains(height) && width * height <= 150_000_000
    }

    private func relayoutImages() {
        if let viewport = enclosingScrollView {
            let size = viewport.contentSize
            let frame = document.frame
            let fitted = min(zoom, size.width / frame.width, size.height / frame.height)
            layoutImage(zoom: fitted, fit: false)
            if frame.width * zoom <= size.width + 1 && frame.height * zoom <= size.height + 1 {
                scroll(CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
            }
        }
        window?.invalidateCursorRects(for: self)
        update()
    }

    func insert(_ image: NSImage, center: CGPoint? = nil) {
        _ = insertImages([image], center: center)
    }

    @discardableResult func insertImages(_ images: [NSImage], center: CGPoint? = nil) -> Bool {
        guard !images.isEmpty, drag == nil else { return false }
        let scale = source.scale
        var area = cropSelection ?? document.canvasBounds
        if cropSession != nil {
            guard !area.isEmpty else { return false }
            area = area.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
                .applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
            if !document.crop.contains(area) && area != document.canvasBounds { area.origin = .zero }
        }
        var additions: [EditorMark] = []
        var bottom: CGFloat?
        for image in images {
            let size = image.size
            guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return false }
            let x = (center?.x ?? area.midX) - size.width / 2
            let y = (bottom ?? center.map { $0.y + size.height / 2 } ?? area.minY) - size.height
            let origin = CGPoint(x: (x * scale).rounded() / scale, y: (y * scale).rounded() / scale)
            let rect = CGRect(origin: origin, size: size)
            area = area.union(rect)
            guard canRender(area) else { return false }
            additions.append(EditorMark(tool: .image, style: EditorStyle(.image), points: [origin, rect.editorCorners[2]], image: image))
            bottom = rect.minY
        }
        finishText(true)
        if cropSession != nil {
            applyCrop()
            guard cropSession == nil else { return false }
        } else {
            record(document)
        }
        for mark in additions { add(mark) }
        window?.makeFirstResponder(self)
        relayoutImages()
        return true
    }

    @discardableResult func copySelectedImage(to board: NSPasteboard, cut: Bool) -> Bool {
        guard !typing, drag == nil, let selected, let image = document.marks[selected].image,
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
        let pixels = NSBitmapImageRep(cgImage: cg)
        pixels.size = image.size
        guard let data = pixels.representation(using: .png, properties: [:]) else { return false }
        let item = NSPasteboardItem()
        item.setData(data, forType: .png)
        if let tiff = pixels.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        board.prepareForNewContents(with: [.currentHostOnly])
        guard board.writeObjects([item]) else { return false }
        if cut { deleteSelected() }
        return true
    }

    @objc func copy(_ sender: Any?) {
        if !copySelectedImage(to: .general, cut: false) { NSSound.beep() }
    }

    @objc func cut(_ sender: Any?) {
        if !copySelectedImage(to: .general, cut: true) { NSSound.beep() }
    }

    @discardableResult func pasteImages(from board: NSPasteboard) -> Bool {
        insertImages(LocalFiles.images(from: board))
    }

    @objc func paste(_ sender: Any?) {
        if !pasteImages(from: .general) { NSSound.beep() }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.availableType(from: LocalFiles.imagePasteboardTypes) != nil ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let point = convert(sender.draggingLocation, from: nil)
        let target = CGPoint(x: (point.x - imageOrigin.x) / zoom, y: (point.y - imageOrigin.y) / zoom)
        return insertImages(LocalFiles.images(from: sender.draggingPasteboard), center: target)
    }

    @objc func deleteSelected() {
        guard drag == nil, let selected else { return }
        record(document)
        let item = document.marks.remove(at: selected)
        self.selected = nil
        if item.tool == .image { relayoutImages() } else { update() }
    }

    @objc func duplicateSelected() {
        guard drag == nil, let selected else { return }
        var mark = document.marks[selected]
        mark.move(14, -14)
        guard mark.tool != .image || canRender(document.canvasBounds.union(mark.bounds)) else { NSSound.beep(); return }
        record(document)
        add(mark)
        if mark.tool == .image { relayoutImages() } else { update() }
    }

    @objc private func reorder(_ sender: NSMenuItem) {
        guard drag == nil, let selected else { return }
        record(document)
        let mark = document.marks.remove(at: selected)
        if sender.tag == 1 { add(mark) } else {
            document.marks.insert(mark, at: 0)
            self.selected = 0
        }
        update()
    }

    func nudge(_ dx: CGFloat, _ dy: CGFloat) {
        guard drag == nil, let selected else { return }
        var next = document
        next.marks[selected].move(dx, dy)
        guard next.marks[selected].tool != .image || canRender(next.canvasBounds) else { NSSound.beep(); return }
        record(document)
        document = next
        if document.marks[selected].tool == .image { relayoutImages() } else { update() }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard drag == nil else { return }
        finishText(true)
        guard tool != .crop, let index = hit(inside(event, clamped: false)) else { return }
        selected = index
        update()
        let menu = NSMenu()
        let entries: [(String, Selector)] = [("Duplicate", #selector(duplicateSelected)), ("Bring to Front", #selector(reorder(_:))), ("Send to Back", #selector(reorder(_:))), ("Delete", #selector(deleteSelected))]
        for (tag, entry) in entries.enumerated() {
            if tag == 3 { menu.addItem(.separator()) }
            let item = menu.addItem(withTitle: entry.0, action: entry.1, keyEquivalent: "")
            item.target = self
            item.tag = tag
        }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    override func keyDown(with event: NSEvent) {
        if !(onShortcut?(event) ?? false) { super.keyDown(with: event) }
    }
}
