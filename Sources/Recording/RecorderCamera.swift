import AppKit
@preconcurrency import AVFoundation

final class RecorderCamera: NSView {
    private let region: CGRect
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "SnepShot.Camera")
    private let preview = AVCaptureVideoPreviewLayer()
    private var dragOffset = CGPoint.zero

    init(frame: CGRect, region: CGRect) {
        self.region = region
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = frame.width / 2
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.94).cgColor
        layer?.borderColor = NSColor.white.withAlphaComponent(0.85).cgColor
        layer?.borderWidth = 2
        preview.frame = bounds
        preview.videoGravity = .resizeAspectFill
        preview.isHidden = true
        preview.session = session
        layer?.addSublayer(preview)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let symbol = NSImage(systemSymbolName: "video.fill", accessibilityDescription: "Camera position")
        let icon = symbol?.withSymbolConfiguration(.init(paletteColors: [.white]))
        icon?.draw(in: bounds.insetBy(dx: bounds.width * 0.3, dy: bounds.height * 0.36))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) { dragOffset = event.locationInWindow }
    override func mouseDragged(with event: NSEvent) {
        let pointer = NSEvent.mouseLocation
        let x = min(max(region.minX, pointer.x - dragOffset.x), region.maxX - frame.width)
        let y = min(max(region.minY, pointer.y - dragOffset.y), region.maxY - frame.height)
        window?.setFrameOrigin(CGPoint(x: x, y: y))
    }

    @MainActor func start() async throws {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            throw RecorderError("Allow camera access for SnepShot in System Settings → Privacy & Security → Camera, or turn off the camera.")
        }
        try Task.checkCancellation()
        let session = self.session
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    if session.inputs.isEmpty {
                        guard let device = AVCaptureDevice.default(for: .video) else {
                            throw RecorderError("Connect a camera or turn off the camera before recording.")
                        }
                        let input = try AVCaptureDeviceInput(device: device)
                        guard session.canAddInput(input) else { throw RecorderError("Couldn’t connect to the camera.") }
                        if session.canSetSessionPreset(.medium) { session.sessionPreset = .medium }
                        session.addInput(input)
                    }
                    session.startRunning()
                    guard session.isRunning else { throw RecorderError("Couldn’t start the camera.") }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
        try Task.checkCancellation()
        if let connection = preview.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        preview.isHidden = false
    }

    func stop() {
        preview.isHidden = true
        let session = self.session
        queue.async { if session.isRunning { session.stopRunning() } }
    }
}
