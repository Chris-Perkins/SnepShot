import AppKit
@preconcurrency import AVFoundation
import ScreenCaptureKit

final class Clip: NSObject, SCRecordingOutputDelegate {
    private var result: Result<Void, Error>?
    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        DispatchQueue.main.async { self.result = .success(()) }
    }
    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        DispatchQueue.main.async { self.result = .failure(error) }
    }

    @MainActor func record(_ filter: SCContentFilter, rect: CGRect, screen: NSScreen, to file: URL) async throws {
        let settings = UserDefaults(suiteName: UUID().uuidString)!
        settings.register(defaults: ["recorder.systemAudio": true])
        let options = RecorderOptions(gif: false, rect: rect, backingScale: screen.backingScaleFactor, defaults: settings)
        precondition(options.audio && !options.microphone)
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = screen.captureRect(rect)
        configuration.width = Int(options.size.width)
        configuration.height = Int(options.size.height)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(options.fps))
        configuration.capturesAudio = options.audio
        configuration.excludesCurrentProcessAudio = true
        configuration.showsCursor = false
        let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
        let recording = SCRecordingOutputConfiguration()
        recording.outputURL = file
        recording.outputFileType = .mp4
        recording.videoCodecType = .h264
        let output = SCRecordingOutput(configuration: recording, delegate: self)
        try stream.addRecordingOutput(output)
        try await stream.startCapture()
        try await Task.sleep(for: .seconds(1.6))
        try await stream.stopCapture()
        for _ in 0..<100 {
            if let result { return try result.get() }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw RecorderError("Timed out waiting for the test recording.")
    }
}

@main
struct RecordingComparison {
    @MainActor static func main() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let screen = NSScreen.screens[0]
        let rect = CGRect(x: floor(screen.frame.midX) - 160, y: floor(screen.frame.midY) - 100, width: 320, height: 200)
        if CommandLine.arguments.contains("--signal") {
            try runSignal(rect)
            return
        }
        guard CGPreflightScreenCaptureAccess() else {
            checkFormats(rect, on: screen)
            print("SKIP test runner lacks screen recording permission")
            return
        }
        let fixture = Process()
        fixture.executableURL = URL(fileURLWithPath: ".build/Signal.app/Contents/MacOS/Signal")
        fixture.arguments = ["--signal"]
        try fixture.run()
        defer { if fixture.isRunning { fixture.terminate() } }
        try await Task.sleep(for: .milliseconds(650))
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first(where: { $0.displayID == screen.captureID }),
              let signal = content.applications.first(where: { $0.processID == fixture.processIdentifier && $0.bundleIdentifier == "local.snepshot.signal" }) else {
            throw RecorderError("Missing isolated test signal.")
        }
        let filter = SCContentFilter(display: display, including: [signal], exceptingWindows: [])
        let clips = [RecorderExport.temporaryURL("mp4"), RecorderExport.temporaryURL("mp4")]
        defer { for clip in clips { try? FileManager.default.removeItem(at: clip) } }
        for file in clips { try await Clip().record(filter, rect: rect, screen: screen, to: file) }
        let movie = try await RecorderExport.finish(clips, gif: false) { _ in }
        defer { try? FileManager.default.removeItem(at: movie) }
        let asset = AVURLAsset(offline: movie)
        let duration = try await asset.load(.duration).seconds
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let video = try await asset.loadTracks(withMediaType: .video)
        precondition(duration > 2.5 && video.count == 1 && audio.count == 1)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: audio[0], outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false
        ])
        reader.add(output)
        precondition(reader.startReading())
        var peaks = [0, 0]
        while let sample = output.copyNextSampleBuffer(), let block = sample.dataBuffer {
            let bytes = CMBlockBufferGetDataLength(block)
            var values = [Int16](repeating: 0, count: bytes / 2)
            let status = values.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes, destination: $0.baseAddress!) }
            precondition(status == 0)
            let half = sample.presentationTimeStamp.seconds < duration / 2 ? 0 : 1
            for value in values { peaks[half] = max(peaks[half], abs(Int(value))) }
        }
        precondition(reader.status == .completed && peaks.allSatisfy { $0 > 50 })
        print("PASS audio in both segments, peak levels \(peaks), movie duration \(duration) seconds")
        let gif = try await RecorderExport.finish([movie], gif: true) { _ in }
        defer { try? FileManager.default.removeItem(at: gif) }
        let images = CGImageSourceCreateWithURL(gif as CFURL, nil)!
        let count = CGImageSourceGetCount(images)
        precondition(count > 10)
        print("PASS animated GIF with \(count) frames")
        checkFormats(rect, on: screen)
    }

    @MainActor static func checkFormats(_ rect: CGRect, on screen: NSScreen) {
        let controls = RecorderControls(rect: rect, screen: screen, gif: false)
        defer { controls.dismiss() }
        controls.render(.setup, elapsed: 0)
        for format in ["GIF", "Video"] {
            let buttons = controls.bar.contentView!.subviews.compactMap { $0 as? NSButton }
            let button = buttons.first { $0.title == format }!
            button.performClick(nil)
            precondition(controls.options.gif == (format == "GIF"))
        }
        print("PASS Record Screen switches between GIF and Video")
    }

    @MainActor static func runSignal(_ rect: CGRect) throws {
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.backgroundColor = .systemBlue
        let label = NSTextField(labelWithString: "")
        label.frame = CGRect(x: 35, y: 55, width: 275, height: 82)
        label.font = .systemFont(ofSize: 26)
        window.contentView?.addSubview(label)
        window.orderFrontRegardless()
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 9600)!
        buffer.frameLength = buffer.frameCapacity
        for i in 0..<9600 {
            let envelope = sin(Double(i) * .pi / 9600)
            buffer.floatChannelData![0][i] = Float(sin(Double(i) * 2 * .pi * 720 / 48000) * envelope * 0.012)
        }
        let file = RecorderExport.temporaryURL("caf")
        defer { try? FileManager.default.removeItem(at: file) }
        try AVAudioFile(forWriting: file, settings: format.settings).write(from: buffer)
        let player = try AVAudioPlayer(contentsOf: file)
        try FileManager.default.removeItem(at: file)
        let start = Date()
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { timer in
            let elapsed = -start.timeIntervalSinceNow
            label.stringValue = "SnepShot test \(Int(elapsed * 10))"
            if (1...5).contains(elapsed), elapsed.truncatingRemainder(dividingBy: 0.8) < 0.1 {
                player.currentTime = 0
                player.play()
            }
            if elapsed > 12 { NSApp.terminate(nil) }
        }
        NSApp.run()
    }
}
