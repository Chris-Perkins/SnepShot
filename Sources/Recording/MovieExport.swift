import AVFoundation
import ImageIO
import UniformTypeIdentifiers

extension CMTime {
    init(movieSeconds: Double) { self.init(seconds: movieSeconds, preferredTimescale: 60_000) }
}

struct MovieExport {
    let url: URL
    let start: Double
    let end: Double
    let speed: Double
    let muted: Bool
    let gif: Bool

    func write(to target: URL, progress: @escaping @MainActor (Double) -> Void) async throws {
        let manager = FileManager.default
        let directory = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
        defer { try? manager.removeItem(at: directory) }
        let output = directory.appendingPathComponent(target.lastPathComponent)
        if gif, url.pathExtension.lowercased() == "gif" {
            try await trimGIF(to: output, progress: progress)
        } else if gif {
            try await writeGIF(AVURLAsset(offline: url), to: output, progress: progress)
        } else {
            try await writeMovie(AVURLAsset(offline: url), to: output, progress: progress)
        }
        try Task.checkCancellation()
        if manager.fileExists(atPath: target.path) {
            _ = try manager.replaceItemAt(target, withItemAt: output)
        } else {
            try manager.moveItem(at: output, to: target)
        }
    }

    private func writeMovie(_ asset: AVAsset, to output: URL, progress: @escaping @MainActor (Double) -> Void) async throws {
        let composition = AVMutableComposition()
        let duration = try await asset.load(.duration)
        let range = CMTimeRange(start: CMTime(movieSeconds: start), end: min(duration, CMTime(movieSeconds: end)))
        try await composition.insertTimeRange(range, of: asset, at: .zero)
        if muted {
            for track in composition.tracks(withMediaType: .audio) { composition.removeTrack(track) }
        }
        if let source = try await asset.loadTracks(withMediaType: .video).first {
            composition.tracks(withMediaType: .video).first?.preferredTransform = try await source.load(.preferredTransform)
        }
        if speed != 1 {
            composition.scaleTimeRange(CMTimeRange(start: .zero, duration: range.duration), toDuration: CMTime(movieSeconds: (end - start) / speed))
        }
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw RecorderError("This video could not be exported as MP4.")
        }
        session.audioTimePitchAlgorithm = .timeDomain
        let observer = Task {
            for await state in session.states(updateInterval: 0.2) {
                if case .exporting(let value) = state { await progress(value.fractionCompleted) }
            }
        }
        defer { observer.cancel() }
        try await session.export(to: output, as: .mp4)
    }

    private func gifDestination(_ output: URL, count: Int) throws -> CGImageDestination {
        guard let gif = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString, count, nil) else {
            throw RecorderError("Could not create a GIF at this location.")
        }
        CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        return gif
    }

    private static func gifDelay(_ source: CGImageSource, _ i: Int) -> Double {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let delay = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? gif?[kCGImagePropertyGIFDelayTime] as? Double ?? 0.1
        return delay > 0 ? delay : 0.1
    }

    private func trimGIF(to output: URL, progress: @MainActor (Double) -> Void) async throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw RecorderError("Could not read the original GIF.") }
        var time = 0.0
        var selected: [(index: Int, until: Double)] = []
        for i in 0..<CGImageSourceGetCount(source) {
            try Task.checkCancellation()
            let next = time + Self.gifDelay(source, i)
            if next > start + 0.0001, time < end - 0.0001 {
                let until = (min(next, end) - start) / speed
                let previousStart = selected.count > 1 ? selected[selected.count - 2].until : 0
                if let last = selected.last, last.until - previousStart < 0.01999 || (next >= end && until - last.until < 0.01999) {
                    selected[selected.count - 1].until = until
                } else {
                    selected.append((i, until))
                }
            }
            time = next
            if time >= end { break }
        }
        guard !selected.isEmpty else { throw RecorderError("The selected interval has no GIF frames.") }
        let gif = try gifDestination(output, count: selected.count)
        var elapsed = 0.0
        for (offset, frame) in selected.enumerated() {
            try Task.checkCancellation()
            try autoreleasepool {
                guard let image = CGImageSourceCreateImageAtIndex(source, frame.index, nil) else { throw RecorderError("Could not decode the GIF.") }
                let delay = max(0.02, ((frame.until - elapsed) * 100).rounded() / 100)
                elapsed += delay
                CGImageDestinationAddImage(gif, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
            }
            if offset % 3 == 0 { await progress(Double(offset + 1) / Double(selected.count)) }
        }
        guard CGImageDestinationFinalize(gif) else { throw RecorderError("Could not finish the GIF.") }
    }

    private func writeGIF(_ asset: AVAsset, to output: URL, progress: @MainActor (Double) -> Void) async throws {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1440, height: 1440)
        generator.requestedTimeToleranceAfter = .zero
        generator.requestedTimeToleranceBefore = CMTime(movieSeconds: 1.0 / 30)
        let length = (end - start) / speed
        let count = max(1, Int((length * 15).rounded()))
        let gif = try gifDestination(output, count: count)
        var elapsed = 0.0
        for i in 0..<count {
            try Task.checkCancellation()
            let time = start + (end - start) * Double(i) / Double(count)
            let (image, _) = try await generator.image(at: CMTime(movieSeconds: time))
            let delay = max(0.02, ((length * Double(i + 1) / Double(count) - elapsed) * 100).rounded() / 100)
            elapsed += delay
            autoreleasepool {
                CGImageDestinationAddImage(gif, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
            }
            if i % 3 == 0 { await progress(Double(i + 1) / Double(count)) }
        }
        guard CGImageDestinationFinalize(gif) else { throw RecorderError("Could not finish the animated GIF.") }
    }

    static func prepareGIF(_ url: URL, to preview: URL, progress: @MainActor (Double) -> Void) async throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let first = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw RecorderError("Could not open this GIF.") }
        let width = first.width + first.width % 2
        let height = first.height + first.height % 2
        let writer = try AVAssetWriter(outputURL: preview, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
        let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ])
        guard writer.canAdd(input) else { throw RecorderError("This GIF has an unsupported size.") }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? RecorderError("Could not prepare this GIF.") }
        defer { if writer.status == .writing { writer.cancelWriting() } }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adapter.pixelBufferPool else { throw RecorderError("Could not allocate a video buffer.") }
        let count = CGImageSourceGetCount(source)
        var time = 0.0
        for i in 0..<count {
            try Task.checkCancellation()
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? RecorderError("Could not read the GIF.") }
                try await Task.sleep(for: .milliseconds(5))
            }
            try autoreleasepool {
                guard let frame = CGImageSourceCreateImageAtIndex(source, i, nil) else { throw RecorderError("Could not decode a GIF frame.") }
                let buffer = try pixelBuffer(frame, pool: pool)
                guard adapter.append(buffer, withPresentationTime: CMTime(movieSeconds: time)) else {
                    throw writer.error ?? RecorderError("Could not prepare a GIF frame.")
                }
                time += gifDelay(source, i)
            }
            if i % 5 == 0 { await progress(Double(i + 1) / Double(count)) }
        }
        writer.endSession(atSourceTime: CMTime(movieSeconds: time))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? RecorderError("Could not finish the GIF preview.") }
    }

    private static func pixelBuffer(_ image: CGImage, pool: CVPixelBufferPool) throws -> CVPixelBuffer {
        var value: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &value) == kCVReturnSuccess,
              let buffer = value else { throw RecorderError("Could not allocate a GIF frame.") }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        else { throw RecorderError("Could not draw a GIF frame.") }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(rect)
        context.draw(image, in: rect)
        return buffer
    }
}
