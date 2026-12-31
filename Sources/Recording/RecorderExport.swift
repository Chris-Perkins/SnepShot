import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

struct RecorderError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum RecorderExport {
    static func temporaryURL(_ suffix: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("SnepShot-\(UUID().uuidString).\(suffix)")
    }

    static func finish(_ clips: [URL], gif: Bool, progress: @escaping @MainActor (Double) -> Void) async throws -> URL {
        guard let first = clips.first else { throw RecorderError("The recording contains no video.") }
        if clips.count == 1 && !gif { return first }
        let movie: URL
        if clips.count > 1 {
            let timeline = AVMutableComposition()
            for url in clips {
                try Task.checkCancellation()
                let asset = AVURLAsset(offline: url)
                let duration = try await asset.load(.duration)
                try await timeline.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: asset, at: timeline.duration)
            }
            guard let export = AVAssetExportSession(asset: timeline, presetName: AVAssetExportPresetPassthrough) else {
                throw RecorderError("Couldn’t combine the recording after pausing.")
            }
            movie = temporaryURL("mp4")
            do {
                try await export.export(to: movie, as: .mp4)
            } catch {
                try? FileManager.default.removeItem(at: movie)
                throw error
            }
        } else {
            movie = first
        }
        if !gif { return movie }
        defer {
            if movie != first { try? FileManager.default.removeItem(at: movie) }
        }
        let url = temporaryURL("gif")
        do {
            try await encodeGIF(movie, to: url, progress: progress)
            return url
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    private static func encodeGIF(_ movie: URL, to url: URL, progress: @MainActor (Double) -> Void) async throws {
        let asset = AVURLAsset(offline: movie)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw RecorderError("No video frames were captured.")
        }
        let duration = try await asset.load(.duration).seconds
        func openReader() throws -> (AVAssetReader, AVAssetReaderTrackOutput) {
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            ])
            output.alwaysCopiesSampleData = false
            reader.add(output)
            guard reader.startReading() else { throw reader.error ?? RecorderError("Couldn’t read the recording.") }
            return (reader, output)
        }
        let (index, packets) = try openReader()
        var times: [Double] = []
        while let time = autoreleasepool(invoking: { packets.copyNextSampleBuffer()?.presentationTimeStamp.seconds }) {
            try Task.checkCancellation()
            times.append(time)
        }
        guard index.status == .completed, !times.isEmpty else {
            throw index.error ?? RecorderError("No video frames were captured.")
        }
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, times.count, nil) else {
            throw RecorderError("Couldn’t create a GIF.")
        }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ] as CFDictionary)
        let (reader, frames) = try openReader()
        let context = CIContext(options: [.cacheIntermediates: false])
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        var elapsed = 0.0
        for i in times.indices {
            try Task.checkCancellation()
            try autoreleasepool {
                guard let sample = frames.copyNextSampleBuffer(), let buffer = sample.imageBuffer else {
                    throw reader.error ?? RecorderError("Couldn’t decode a frame of the recording.")
                }
                let input = CIImage(cvPixelBuffer: buffer)
                guard let image = context.createCGImage(input, from: input.extent, format: .RGBA8, colorSpace: colorSpace) else {
                    throw RecorderError("Couldn’t convert a frame to GIF.")
                }
                let next = i + 1 == times.count ? duration : times[i + 1]
                let delay = max(0.02, ((next - elapsed) * 100).rounded() / 100)
                elapsed += delay
                CGImageDestinationAddImage(destination, image, [
                    kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]
                ] as CFDictionary)
            }
            if i % 3 == 0 { await progress(Double(i + 1) / Double(times.count)) }
        }
        guard CGImageDestinationFinalize(destination) else { throw RecorderError("Couldn’t save the GIF.") }
    }
}
