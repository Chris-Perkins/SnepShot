import AVKit
import SwiftUI

@MainActor
final class MovieEditor: NSObject, ObservableObject, NSWindowDelegate {
    private static var active: [MovieEditor] = []
    private static var cascade = NSPoint.zero
    private let window: NSWindow
    private let media: Media
    private let source: URL
    private var observer: Any?
    private var loader: Task<Void, Never>?
    private var exporter: Task<Void, Never>?
    private var closed = false
    let player = AVPlayer()
    @Published var duration = 0.0
    @Published var start = 0.0
    @Published var end = 0.0
    @Published var position = 0.0
    @Published var playing = false
    @Published var hasAudio = false
    @Published var muted = false { didSet { updateAudio() } }
    @Published var gif = false { didSet { updateAudio() } }
    @Published var speed = 1.0 { didSet { if playing { player.rate = Float(speed) } } }
    @Published var progress = 0.0
    @Published var exporting = false
    @Published var frames: [NSImage] = []
    static let frameCount = 16

    nonisolated static func open(_ url: URL) {
        Task { @MainActor in
            let editor = MovieEditor(url)
            active.append(editor)
            editor.show()
        }
    }

    private init(_ url: URL) {
        let item = Media(url: url)
        media = item
        source = item.animated ? RecorderExport.temporaryURL("mp4") : url
        let area = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1024, height: 768)
        let rect = CGRect(x: 0, y: 0, width: min(960, area.width - 48), height: min(696, area.height - 64))
        window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init()
        gif = item.animated
        window.title = item.name
        window.representedURL = url
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = NSSize(width: 680, height: 410)
        window.contentView = NSHostingView(rootView: MovieView(editor: self))
    }

    private func show() {
        window.center()
        if Self.active.count == 1 {
            Self.cascade = CGPoint(x: window.frame.minX, y: window.frame.maxY)
        }
        Self.cascade = window.cascadeTopLeft(from: Self.cascade)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        loader = Task { [self] in
            do {
                if media.animated {
                    defer { if closed { try? FileManager.default.removeItem(at: source) } }
                    try await MovieExport.prepareGIF(media.url, to: source) { self.progress = $0 }
                }
                try Task.checkCancellation()
                let asset = AVURLAsset(offline: source)
                let length = try await asset.load(.duration).seconds
                guard length.isFinite, length > 0, try await asset.load(.isPlayable),
                      try await !asset.loadTracks(withMediaType: .video).isEmpty else {
                    throw RecorderError("This file contains no playable video.")
                }
                hasAudio = try await !asset.loadTracks(withMediaType: .audio).isEmpty
                try Task.checkCancellation()
                let item = AVPlayerItem(asset: asset)
                item.audioTimePitchAlgorithm = .timeDomain
                player.replaceCurrentItem(with: item)
                updateAudio()
                end = length
                duration = length
                observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
                    MainActor.assumeIsolated { self?.tick(time.seconds) }
                }
                let generator = AVAssetImageGenerator(asset: asset)
                generator.appliesPreferredTrackTransform = true
                generator.requestedTimeToleranceBefore = .zero
                generator.requestedTimeToleranceAfter = .zero
                generator.maximumSize = CGSize(width: 200, height: 200)
                for i in 0..<Self.frameCount {
                    try Task.checkCancellation()
                    let time = CMTime(movieSeconds: length * Double(i) / Double(Self.frameCount))
                    let value = try? await generator.image(at: time)
                    frames.append(value.map { NSImage(cgImage: $0.image, size: .zero) } ?? NSImage())
                }
            } catch {
                if !closed { window.close(); Actions.error(error.localizedDescription) }
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        closed = true
        loader?.cancel()
        exporter?.cancel()
        player.pause()
        if let observer { player.removeTimeObserver(observer) }
        player.replaceCurrentItem(with: nil)
        window.contentView = nil
        if media.animated { try? FileManager.default.removeItem(at: source) }
        Self.active.removeAll { $0 === self }
    }

    private func updateAudio() { player.isMuted = muted || gif }

    private func tick(_ seconds: Double) {
        guard playing, seconds.isFinite else { return }
        position = min(end, max(start, seconds))
        if seconds >= end - 0.001 || player.currentItem?.status == .failed {
            pause()
            if let error = player.currentItem?.error { Actions.error(error.localizedDescription) }
        }
    }

    private func pause() {
        player.pause()
        playing = false
    }

    func toggle() {
        if playing { pause(); return }
        if position >= end - 0.001 { seek(start) }
        player.currentItem?.forwardPlaybackEndTime = CMTime(movieSeconds: end)
        playing = true
        player.playImmediately(atRate: Float(speed))
    }

    func seek(_ seconds: Double) {
        pause()
        player.currentItem?.forwardPlaybackEndTime = .invalid
        position = min(end, max(start, seconds))
        player.seek(to: CMTime(movieSeconds: min(position, max(0, duration - 0.001))), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func reset() {
        start = 0
        end = duration
        muted = false
        speed = 1
        gif = media.animated
        seek(0)
    }

    func cancel() { exporter?.cancel() }

    func export() {
        pause()
        let panel = NSSavePanel()
        panel.allowedContentTypes = gif ? [.gif] : [.mpeg4Movie]
        panel.directoryURL = Media.destination
        panel.nameFieldStringValue = media.url.deletingPathExtension().lastPathComponent + (gif ? " Edited.gif" : " Edited.mp4")
        panel.prompt = "Export"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let target = panel.url, Media.canExport(to: target) else { return }
            guard target.standardizedFileURL != self.media.url.standardizedFileURL else {
                Actions.error("Choose a different filename to keep the original recording.")
                return
            }
            self.startExport(to: target)
        }
    }

    private func startExport(to target: URL) {
        let input = gif && media.animated ? media.url : source
        let edit = MovieExport(url: input, start: start, end: end, speed: speed, muted: muted, gif: gif)
        exporting = true
        progress = 0
        exporter = Task {
            defer { exporting = false }
            do {
                try await edit.write(to: target) { self.progress = $0 }
                if !closed { Toast.show("Exported \(target.lastPathComponent)", symbol: "checkmark.circle") }
            } catch {
                if !closed && !Task.isCancelled { Actions.error(error.localizedDescription) }
            }
        }
    }
}
