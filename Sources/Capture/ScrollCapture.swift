import AppKit

private actor ScrollProcessor {
    let stitcher: ScrollStitcher

    init(_ image: CGImage) { stitcher = ScrollStitcher(image) }

    func add(_ image: CGImage) -> (ScrollStitcher.Progress, String, String) {
        let result = stitcher.add(image)
        let hint: String
        switch stitcher.axis {
        case .vertical: hint = stitcher.reversed ? "Keep scrolling up" : "Keep scrolling down"
        case .horizontal: hint = stitcher.reversed ? "Keep scrolling left" : "Keep scrolling right"
        case nil: hint = "Scroll in one direction"
        }
        return (result, hint, "\(stitcher.width) × \(stitcher.height) px")
    }

    func render() -> CGImage? { stitcher.render() }
}

final class ScrollCapture: NSObject {
    private static var active: ScrollCapture?
    private var task: Task<Void, Never>?
    private var finishing = false
    private let outline: HoverPanel
    private let bar: HoverPanel
    private let heading = NSTextField(labelWithString: "Scroll in one direction")
    private let detail = NSTextField(labelWithString: "")
    private let finishButton = NSButton(title: "Finish", target: nil, action: nil)

    static func cancelActive() { active?.cancel() }

    static func start(_ rect: CGRect, screen: NSScreen, initial: NSImage, completion: @escaping CaptureResult) {
        cancelActive()
        guard let first = initial.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            Actions.error("Couldn’t read the selected region.")
            return
        }
        let session = ScrollCapture(rect, screen: screen)
        active = session
        session.detail.stringValue = "\(first.width) × \(first.height) px"
        session.task = Task { @MainActor in
            let processor = ScrollProcessor(first)
            do {
                let source = try await CaptureSource()
                var failures = 0
                var deadline = ContinuousClock.now
                while true {
                    // Include capture and matching time in the interval to avoid
                    // losing overlap during fast scrolls on large displays.
                    try await Task.sleep(until: deadline, clock: .continuous)
                    deadline = .now + .milliseconds(80)
                    let finalFrame = session.finishing
                    let snapshot = try await source.snapshot(in: rect)
                    try Task.checkCancellation()
                    guard let frame = snapshot.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    let (status, hint, size) = await processor.add(frame)
                    try Task.checkCancellation()
                    if session.detail.stringValue != size { session.detail.stringValue = size }
                    if status == .limit {
                        session.heading.stringValue = "Image size limit reached"
                        while !session.finishing { try await Task.sleep(for: .milliseconds(100)) }
                        break
                    }
                    if finalFrame { break }
                    if session.finishing { continue }
                    if status == .noMatch {
                        failures += 1
                        guard failures >= 3 else { continue }
                        session.heading.stringValue = "Scroll back to reconnect"
                        session.finishButton.toolTip = "Finish with the last matching frame"
                        session.detail.textColor = .systemOrange
                    } else {
                        failures = 0
                        if session.heading.stringValue != hint {
                            session.heading.stringValue = hint
                            session.finishButton.toolTip = nil
                            session.detail.textColor = .white.withAlphaComponent(0.76)
                        }
                    }
                }
                session.heading.stringValue = "Finishing capture…"
                let output = await processor.render()
                try Task.checkCancellation()
                session.close()
                guard let output else {
                    Actions.error("Couldn’t combine the images. Try a shorter selection.")
                    return
                }
                let size = CGSize(width: initial.size.width * CGFloat(output.width) / CGFloat(first.width),
                                  height: initial.size.height * CGFloat(output.height) / CGFloat(first.height))
                completion(NSImage(cgImage: output, size: size), rect, screen)
            } catch {
                guard !Task.isCancelled else { return }
                session.close()
                Actions.error(error.localizedDescription)
            }
        }
    }

    private init(_ rect: CGRect, screen: NSScreen) {
        outline = HoverPanel(rect.insetBy(dx: -2, dy: -2))
        let visible = screen.visibleFrame.insetBy(dx: 10, dy: 10)
        let width: CGFloat = 396
        let height: CGFloat = 62
        let x = min(visible.maxX - width, max(visible.minX, rect.midX - width / 2))
        let below = rect.minY - height - 12
        let y = below >= visible.minY ? below : rect.maxY + height + 12 <= visible.maxY ? rect.maxY + 12 : visible.minY
        bar = HoverPanel(NSRect(x: x, y: y, width: width, height: height))
        super.init()
        outline.level = .statusBar
        outline.ignoresMouseEvents = true
        outline.hasShadow = false
        outline.contentView?.wantsLayer = true
        outline.contentView?.layer?.borderColor = NSColor.controlAccentColor.cgColor
        outline.contentView?.layer?.borderWidth = 2
        outline.orderFrontRegardless()

        bar.level = .statusBar
        bar.isMovableByWindowBackground = true
        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: bar.frame.size))
        background.material = .hudWindow
        background.appearance = NSAppearance(named: .vibrantDark)
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 15
        background.layer?.masksToBounds = true
        let icon = NSImageView(image: symbol("rectangle.expand.vertical", 19))
        icon.frame = NSRect(x: 14, y: 17, width: 25, height: 28)
        icon.contentTintColor = .white
        background.addSubview(icon)
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        heading.frame = NSRect(x: 49, y: 31, width: 192, height: 19)
        heading.textColor = .white
        background.addSubview(heading)
        detail.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        detail.textColor = .white.withAlphaComponent(0.76)
        detail.frame = NSRect(x: 49, y: 13, width: 192, height: 17)
        background.addSubview(detail)
        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancelButton.frame = NSRect(x: 235, y: 14, width: 76, height: 34)
        background.addSubview(cancelButton)
        finishButton.frame = NSRect(x: 310, y: 14, width: 76, height: 34)
        finishButton.target = self
        finishButton.action = #selector(finish)
        finishButton.bezelColor = .controlAccentColor
        background.addSubview(finishButton)
        bar.contentView = background
        bar.orderFrontRegardless()
    }

    @objc private func finish() {
        finishing = true
        finishButton.isEnabled = false
        heading.stringValue = "Finishing capture…"
    }

    @objc private func cancel() {
        task?.cancel()
        close()
    }

    private func close() {
        task = nil
        outline.orderOut(nil)
        bar.orderOut(nil)
        if Self.active === self { Self.active = nil }
    }
}
