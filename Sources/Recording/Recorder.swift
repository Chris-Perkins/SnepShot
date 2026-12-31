import AppKit
import AVFoundation
import ScreenCaptureKit

struct RecorderOptions {
    let gif: Bool
    let microphone: Bool
    let audio: Bool
    let cursor: Bool
    let clicks: Bool
    let shortcuts: Bool
    let hideIcons: Bool
    let countdown: Int
    let fpsKey: String
    let fps: Int
    let microphoneID: String?
    let size: CGSize

    init(gif: Bool, rect: CGRect, backingScale: CGFloat, defaults: UserDefaults = .standard) {
        self.gif = gif
        defaults.register(defaults: [
            "showCursorOnRecordings": true, "recorder.countdown": 3,
            "recorder.fps": 30, "recorder.gifFPS": 15
        ])
        microphone = !gif && defaults.bool(forKey: "recorder.microphone")
        audio = !gif && defaults.bool(forKey: "recorder.systemAudio")
        cursor = defaults.bool(forKey: "showCursorOnRecordings")
        clicks = defaults.bool(forKey: "highlightClicks")
        shortcuts = defaults.bool(forKey: "showKeystrokes")
        hideIcons = defaults.bool(forKey: "hideIcons")
        countdown = min(10, max(0, defaults.integer(forKey: "recorder.countdown")))
        fpsKey = gif ? "recorder.gifFPS" : "recorder.fps"
        fps = min(gif ? 30 : 60, max(1, defaults.integer(forKey: fpsKey)))
        microphoneID = defaults.string(forKey: "recorder.microphoneID")
        let scale = min(defaults.bool(forKey: "recorder.standardResolution") ? 1 : backingScale,
                        (gif ? 1440 : 4096) / max(rect.width, rect.height),
                        (gif ? 1440 : 2304) / min(rect.width, rect.height))
        func even(_ value: CGFloat) -> CGFloat { max(2, (value * scale / 2).rounded() * 2) }
        size = CGSize(width: even(rect.width), height: even(rect.height))
    }
}

final class Recorder: NSObject, SCStreamDelegate, SCRecordingOutputDelegate {
    static let shared = Recorder()

    enum Phase {
        case idle, setup, authorizing, countdown, starting, recording, pausing, paused, stopping, exporting
    }

    var updateStatus: ((String) -> Void)?
    private var phase: Phase = .idle {
        didSet {
            controls?.render(phase, elapsed: elapsed)
            refreshStatus()
        }
    }
    private var controls: RecorderControls?
    private var stream: SCStream?
    private var output: SCRecordingOutput?
    private var pendingClip: URL?
    private var clips: [URL] = []
    private var task: Task<Void, Never>?
    private var timer: Timer?
    private var segmentStart: TimeInterval?
    private var total: TimeInterval = 0
    private var discarding = false
    private var interrupted: String?
    private var elapsed: TimeInterval {
        total + (segmentStart.map { ProcessInfo.processInfo.systemUptime - $0 } ?? 0)
    }

    var isRecording: Bool { phase != .idle }

    private func refreshStatus() {
        let time = Int(elapsed)
        switch phase {
        case .recording: updateStatus?(String(format: " %02d:%02d", time / 60, time % 60))
        case .paused, .pausing: updateStatus?(" Paused")
        case .exporting: updateStatus?(" Exporting…")
        default: updateStatus?("")
        }
    }

    func prepare(rect: CGRect, screen: NSScreen, gif: Bool) {
        guard !isRecording else {
            controls?.bar.orderFrontRegardless()
            return
        }
        let selection = rect.standardized.intersection(screen.frame)
        guard !selection.isNull, selection.width >= 8, selection.height >= 8 else {
            Actions.error("Select a larger recording area.")
            return
        }
        controls = RecorderControls(rect: selection, screen: screen, gif: gif)
        phase = .setup
    }

    func start() {
        guard let controls, phase == .setup || phase == .paused else { return }
        let resuming = phase == .paused
        if !resuming { controls.refreshOptions() }
        let options = controls.options
        phase = .authorizing
        task = Task { @MainActor in
            do {
                if options.microphone {
                    guard await AVCaptureDevice.requestAccess(for: .audio) else {
                        throw RecorderError("Allow microphone access for SnepShot in System Settings → Privacy & Security → Microphone, or turn off the microphone.")
                    }
                }
                try Task.checkCancellation()
                try await controls.prepareOverlays()
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                try Task.checkCancellation()
                let screen = controls.screen
                guard let display = content.displays.first(where: { $0.displayID == screen.captureID }) else {
                    throw RecorderError("The selected display is no longer available.")
                }
                let apps = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
                let ids = controls.includedWindowIDs
                let included = content.windows.filter { ids.contains(Int($0.windowID)) }
                guard included.count == ids.count else {
                    throw RecorderError("Couldn’t add all recording overlays. Try turning off the camera or keyboard shortcuts.")
                }
                guard !apps.isEmpty else {
                    throw RecorderError("Couldn’t exclude SnepShot windows from the recording. Try again.")
                }
                let desktop = options.hideIcons ? content.windows.filter {
                    $0.owningApplication?.bundleIdentifier == "com.apple.finder" && $0.windowLayer < 0
                } : []
                let filter = SCContentFilter(display: display, excludingApplications: apps, exceptingWindows: included + desktop)
                let config = SCStreamConfiguration()
                config.streamName = "SnepShot"
                let rect = controls.rect
                config.sourceRect = screen.captureRect(rect)
                let size = options.size
                config.width = Int(size.width)
                config.height = Int(size.height)
                config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(options.fps))
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.showsCursor = options.cursor
                config.showMouseClicks = options.clicks
                config.scalesToFit = true
                config.capturesAudio = options.audio
                config.excludesCurrentProcessAudio = true
                config.captureMicrophone = options.microphone
                if options.microphone { config.microphoneCaptureDeviceID = options.microphoneID }
                if !resuming && options.countdown > 0 {
                    phase = .countdown
                    for remaining in (1...options.countdown).reversed() {
                        controls.countdown(remaining)
                        try await Task.sleep(nanoseconds: 1_000_000_000)
                    }
                }
                try Task.checkCancellation()
                phase = .starting
                let stream = SCStream(filter: filter, configuration: config, delegate: self)
                let recording = SCRecordingOutputConfiguration()
                recording.outputURL = RecorderExport.temporaryURL("mp4")
                recording.outputFileType = .mp4
                recording.videoCodecType = .h264
                let output = SCRecordingOutput(configuration: recording, delegate: self)
                try stream.addRecordingOutput(output)
                self.output = output
                self.stream = stream
                pendingClip = recording.outputURL
                do {
                    try await stream.startCapture()
                    if Task.isCancelled { try? await stream.stopCapture() }
                } catch {
                    guard self.stream === stream else { return }
                    self.rejectSegment(error)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.phase = resuming ? .paused : .setup
                Actions.error(error.localizedDescription)
            }
        }
    }

    func togglePause() {
        switch phase {
        case .recording: endSegment(pausing: true)
        case .paused: start()
        default: break
        }
    }

    func stop() {
        switch phase {
        case .recording, .starting: endSegment(pausing: false)
        case .paused: export()
        case .pausing: phase = .stopping
        case .setup, .countdown, .authorizing:
            if clips.isEmpty { cancel() }
            else {
                task?.cancel()
                export()
            }
        default: break
        }
    }

    func cancel() {
        discarding = true
        switch phase {
        case .recording, .starting: endSegment(pausing: false)
        case .pausing: phase = .stopping
        case .stopping: break
        case .exporting: task?.cancel()
        default: reset()
        }
    }

    private func endSegment(pausing: Bool) {
        guard let stream else { return }
        freeze()
        phase = pausing ? .pausing : .stopping
        stream.stopCapture { error in
            DispatchQueue.main.async {
                if let error, self.stream === stream { self.rejectSegment(error) }
            }
        }
    }

    private func freeze() {
        total = elapsed
        segmentStart = nil
        timer?.invalidate()
        timer = nil
    }

    func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        DispatchQueue.main.async { [self] in
            guard self.output === recordingOutput, self.phase == .starting else { return }
            self.segmentStart = ProcessInfo.processInfo.systemUptime
            self.phase = .recording
            let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.controls?.updateTime(self.elapsed)
                self.refreshStatus()
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        DispatchQueue.main.async {
            guard self.output === recordingOutput else { return }
            self.freeze()
            if let pending = self.pendingClip {
                self.clips.append(pending)
                self.pendingClip = nil
            }
            self.stream = nil
            self.output = nil
            if self.discarding { self.reset() }
            else if self.phase == .pausing { self.phase = .paused }
            else { self.export() }
        }
    }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        DispatchQueue.main.async {
            guard self.output === recordingOutput else { return }
            self.rejectSegment(error)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async {
            guard self.stream === stream else { return }
            self.freeze()
            self.phase = .stopping
            if (error as NSError).code != SCStreamError.Code.userStopped.rawValue {
                self.interrupted = error.localizedDescription
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                guard self.stream === stream else { return }
                self.rejectSegment(RecorderError(self.interrupted ?? "Timed out while finishing the last clip."))
            }
        }
    }

    private func rejectSegment(_ error: Error) {
        stream?.stopCapture(completionHandler: nil)
        stream = nil
        output = nil
        freeze()
        var message = error.localizedDescription
        if let url = pendingClip {
            pendingClip = nil
            if discarding { try? FileManager.default.removeItem(at: url) }
            else { message += "\n\nThe last clip couldn’t be verified. It may be recoverable at\n\(url.path)" }
        }
        if discarding || clips.isEmpty {
            let report = !discarding
            reset()
            if report { Actions.error(message) }
        } else {
            interrupted = message
            export()
        }
    }

    private func export() {
        guard let controls else { return }
        phase = .exporting
        let sources = clips
        task = Task { @MainActor in
            do {
                let url = try await RecorderExport.finish(sources, gif: controls.options.gif) { progress in
                    controls.progress(progress)
                }
                if Task.isCancelled {
                    try? FileManager.default.removeItem(at: url)
                    reset()
                    return
                }
                let message = interrupted
                reset(keeping: [url])
                Actions.recorded(url)
                if let message { Actions.error("Recording was interrupted. \(message)") }
            } catch {
                if Task.isCancelled { reset() }
                else {
                    let recovery = sources.map(\.path).joined(separator: "\n")
                    let reason = [interrupted, error.localizedDescription].compactMap { $0 }.joined(separator: "\n\n")
                    reset(keeping: sources)
                    Actions.error("\(reason)\n\nOriginal video clips are available at\n\(recovery)")
                }
            }
        }
    }

    private func reset(keeping saved: [URL] = []) {
        freeze()
        task?.cancel()
        task = nil
        controls?.dismiss()
        controls = nil
        for url in clips where !saved.contains(url) { try? FileManager.default.removeItem(at: url) }
        clips.removeAll()
        discarding = false
        interrupted = nil
        total = 0
        phase = .idle
    }
}
