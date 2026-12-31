import AppKit
import ScreenCaptureKit

private final class CapturePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

struct CaptureHandle {
    let x: Int
    let y: Int
    let position: NSCursor.FrameResizePosition

    static let all = [
        Self(x: -1, y: 1, position: .topLeft), Self(x: 0, y: 1, position: .top), Self(x: 1, y: 1, position: .topRight),
        Self(x: -1, y: 0, position: .left), Self(x: 1, y: 0, position: .right),
        Self(x: -1, y: -1, position: .bottomLeft), Self(x: 0, y: -1, position: .bottom), Self(x: 1, y: -1, position: .bottomRight)
    ]

    func point(in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.midX + CGFloat(x) * rect.width / 2, y: rect.midY + CGFloat(y) * rect.height / 2)
    }

    func resize(_ rect: CGRect, by delta: CGPoint) -> CGRect {
        let left = rect.minX + (x < 0 ? delta.x : 0)
        let right = rect.maxX + (x > 0 ? delta.x : 0)
        let top = rect.maxY + (y > 0 ? delta.y : 0)
        let bottom = rect.minY + (y < 0 ? delta.y : 0)
        return CGRect(x: left, y: bottom, width: right - left, height: top - bottom).standardized
    }
}

final class CaptureSelection {
    private(set) var source: CaptureSource
    var frames: [CGDirectDisplayID: CGImage]
    var windowMode: Bool
    var pointer = NSEvent.mouseLocation
    var selection = CGRect.null
    var editing = false
    var target: SCWindow?
    var onCancel: (() -> Void)?
    var onSelect: ((CGRect, NSScreen, SCWindow?, Bool) -> Void)?
    private var panels: [CapturePanel] = []
    private var monitor: Any?
    private var displayMonitor: NSObjectProtocol?
    private var preview: Task<Void, Never>?
    private var confirmation: Task<Void, Never>?
    private let live: Bool
    private var pressingWindow = false
    private var origin = CGPoint.zero
    private var originalRect = CGRect.null
    private var resizing: CaptureHandle?
    private var dragging = false
    private var moving = false
    private var space = false
    private var flags = NSEvent.ModifierFlags()
    var adjustAfterDrag = false
    var centered = false
    private var invertShadow = false

    var screen: NSScreen {
        source.screens.first { $0.frame.contains(pointer) } ?? source.screens[0]
    }

    var shadow: Bool { UserDefaults.standard.bool(forKey: "shadow") != invertShadow }
    var showLens: Bool { !windowMode && !editing && !space && UserDefaults.standard.bool(forKey: "magnifier") }

    var controls: CGRect {
        guard editing, !dragging else { return .null }
        let frame = source.screens.max { a, b in
            selection.intersection(a.frame).width * selection.intersection(a.frame).height <
                selection.intersection(b.frame).width * selection.intersection(b.frame).height
        }!.frame.insetBy(dx: 12, dy: 12)
        let x = min(max(selection.maxX - 164, frame.minX), frame.maxX - 164)
        let y = selection.minY - 54 >= frame.minY ? selection.minY - 54 : min(frame.maxY - 40, selection.maxY + 14)
        return CGRect(x: x, y: y, width: 164, height: 40)
    }

    init(source: CaptureSource, frames: [CGDirectDisplayID: CGImage], window: Bool) {
        self.source = source
        self.frames = frames
        live = frames.isEmpty
        windowMode = window
    }

    func show() {
        for display in source.screens {
            let panel = CapturePanel(contentRect: display.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.animationBehavior = .none
            panel.level = .init(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) + 1)
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.acceptsMouseMovedEvents = true
            panel.isReleasedWhenClosed = false
            panel.contentView = CaptureCanvas(picker: self, display: display)
            panel.setFrame(display.frame, display: false)
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        panels.first(where: { $0.frame.contains(pointer) })?.makeKey()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .mouseMoved, .rightMouseDown, .keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            self?.handle(event)
            return nil
        }
        displayMonitor = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.onCancel?()
        }
        if live {
            preview = Task { @MainActor [weak self] in
                var lensSource: CaptureSource?
                while let self, !Task.isCancelled {
                    if self.canRefreshWindows {
                        if let fresh = try? await CaptureSource(listWindows: true), self.canRefreshWindows, !Task.isCancelled {
                            self.source = fresh
                            self.update()
                        }
                    } else if self.showLens {
                        if lensSource == nil { lensSource = try? await CaptureSource() }
                        let display = self.screen
                        if let cg = try? await lensSource?.frame(on: display, in: display.frame, hideCursor: true), !Task.isCancelled {
                            self.frames[display.captureID] = cg
                            self.redraw()
                        }
                    }
                    try? await Task.sleep(for: .milliseconds(self.windowMode ? 250 : 130))
                }
            }
        }
        update()
    }

    func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let displayMonitor { NotificationCenter.default.removeObserver(displayMonitor) }
        preview?.cancel()
        confirmation?.cancel()
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        NSCursor.arrow.set()
    }

    func handle(_ event: NSEvent) {
        if confirmation != nil {
            if event.type == .rightMouseDown || (event.type == .keyDown && event.keyCode == 53) { cancel() }
            return
        }
        flags = event.modifierFlags
        let old = pointer
        switch event.type {
        case .mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown:
            pointer = event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
        default: break
        }
        pointer.x = pointer.x.rounded(.down)
        pointer.y = pointer.y.rounded(.down)
        switch event.type {
        case .rightMouseDown: return cancel()
        case .keyDown:
            guard flags.intersection([.option, .control]).isEmpty else { return }
            switch event.keyCode {
            case 0 where !windowMode && !event.isARepeat: adjustAfterDrag.toggle()
            case 8 where !windowMode && !event.isARepeat:
                centered.toggle()
                if dragging && !moving && resizing == nil { drag() }
            case 1 where windowMode && !event.isARepeat: invertShadow.toggle()
            case 53: return cancel()
            case 36, 76: return commit()
            case 49:
                guard !event.isARepeat else { return }
                if dragging {
                    space = true
                } else {
                    windowMode.toggle()
                    pressingWindow = false
                    editing = false
                    selection = .null
                }
            case 123...126:
                guard editing else { return }
                let step: CGFloat = flags.contains(.shift) ? 10 : 1
                let dx: CGFloat = event.keyCode == 123 ? -step : event.keyCode == 124 ? step : 0
                let dy: CGFloat = event.keyCode == 125 ? -step : event.keyCode == 126 ? step : 0
                if flags.contains(.command) {
                    selection.size.width = max(1, selection.width + dx)
                    selection.size.height = max(1, selection.height + dy)
                    selection = selection.intersection(source.bounds)
                } else {
                    selection = moved(selection, dx: dx, dy: dy)
                }
            default: break
            }
        case .keyUp:
            if event.keyCode == 49 { space = false }
        case .leftMouseDown:
            if windowMode {
                pressingWindow = true
                break
            }
            if controls.contains(pointer) {
                if pointer.x < controls.minX + 41 { return cancel() }
                return commit()
            }
            if editing && selection.contains(pointer) && event.clickCount > 1 { return commit() }
            origin = pointer
            originalRect = selection
            resizing = handle(at: pointer)
            moving = editing && resizing == nil && selection.contains(pointer)
            editing = moving || resizing != nil
            if !editing { selection = .null }
            dragging = true
        case .leftMouseDragged, .leftMouseUp, .flagsChanged:
            if windowMode && event.type == .leftMouseUp { return commit() }
            guard dragging else { break }
            if space && !selection.isEmpty {
                let next = moved(selection, dx: pointer.x - old.x, dy: pointer.y - old.y)
                origin.x += next.minX - selection.minX
                origin.y += next.minY - selection.minY
                selection = next
            } else {
                drag()
            }
            if event.type == .leftMouseUp {
                dragging = false
                space = false
                if selection.isEmpty {
                    selection = .null
                    editing = false
                } else if editing || adjustAfterDrag {
                    editing = true
                } else {
                    return commit()
                }
            }
        default: break
        }
        update()
    }

    private func moved(_ rect: CGRect, dx: CGFloat, dy: CGFloat) -> CGRect {
        let bounds = source.bounds
        return rect.offsetBy(dx: min(bounds.maxX - rect.maxX, max(bounds.minX - rect.minX, dx)),
                             dy: min(bounds.maxY - rect.maxY, max(bounds.minY - rect.minY, dy)))
    }

    private func drag() {
        var dx = pointer.x - origin.x
        var dy = pointer.y - origin.y
        if moving {
            selection = moved(originalRect, dx: dx, dy: dy)
        } else if let resizing {
            selection = resizing.resize(originalRect, by: CGPoint(x: dx, y: dy)).intersection(source.bounds)
        } else {
            if flags.contains(.shift) {
                let side = max(abs(dx), abs(dy))
                dx = dx < 0 ? -side : side
                dy = dy < 0 ? -side : side
            }
            let x = centered ? origin.x - dx : origin.x
            let y = centered ? origin.y - dy : origin.y
            selection = CGRect(x: x, y: y, width: origin.x + dx - x, height: origin.y + dy - y).standardized.intersection(source.bounds)
        }
    }

    private func handle(at point: CGPoint) -> CaptureHandle? {
        guard editing else { return nil }
        return CaptureHandle.all.first {
            let p = $0.point(in: selection)
            return abs(point.x - p.x) <= 7 && abs(point.y - p.y) <= 7
        }
    }

    private var canRefreshWindows: Bool { windowMode && !pressingWindow && confirmation == nil }

    private func commit() {
        guard windowMode else { return finishSelection() }
        pressingWindow = false
        update()
        guard live else { return finishSelection() }
        let expected = target?.windowID
        confirmation = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let fresh = try await CaptureSource(listWindows: true)
                try Task.checkCancellation()
                self.confirmation = nil
                self.source = fresh
                self.update()
                guard self.target?.windowID == expected else {
                    NSSound.beep()
                    return
                }
                self.finishSelection()
            } catch {
                guard !Task.isCancelled else { return }
                self.onCancel?()
                Actions.error(error.localizedDescription)
            }
        }
    }

    private func finishSelection() {
        guard !selection.isEmpty else { return }
        let display = source.screens.first { $0.frame.contains(CGPoint(x: selection.midX, y: selection.midY)) } ?? screen
        onSelect?(selection, display, target, shadow)
    }

    private func cancel() {
        if editing {
            editing = false
            dragging = false
            selection = .null
            update()
        } else {
            onCancel?()
        }
    }

    private func update() {
        if windowMode {
            target = source.window(at: pointer)
            selection = target.map { source.frame(of: $0) } ?? screen.frame
            CaptureCanvas.camera.set()
        } else {
            target = nil
            if controls.contains(pointer) {
                NSCursor.pointingHand.set()
            } else if space || (dragging && moving) {
                NSCursor.closedHand.set()
            } else if let handle = dragging ? resizing : handle(at: pointer) {
                NSCursor.frameResize(position: handle.position, directions: .all).set()
            } else if editing && selection.contains(pointer) {
                NSCursor.openHand.set()
            } else {
                NSCursor.crosshair.set()
            }
        }
        redraw()
    }

    private func redraw() {
        for panel in panels { panel.contentView?.needsDisplay = true }
    }
}
