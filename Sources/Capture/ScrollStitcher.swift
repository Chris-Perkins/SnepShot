import AppKit

enum ScrollAxis {
    case vertical, horizontal

    func length(_ image: CGImage) -> Int {
        self == .vertical ? image.height : image.width
    }
}

private struct ScrollSamples {
    let length: Int
    let pixels: [UInt8]
    static let samples = 48

    init?(_ image: CGImage, axis: ScrollAxis) {
        length = axis.length(image)
        let count = Self.samples
        guard let context = CGContext(data: nil, width: count, height: length, bitsPerComponent: 8, bytesPerRow: count,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = context.data else { return nil }
        context.interpolationQuality = .low
        if axis == .horizontal {
            context.translateBy(x: 0, y: CGFloat(length))
            context.rotate(by: -.pi / 2)
            context.draw(image, in: CGRect(x: 0, y: 0, width: length, height: count))
        } else {
            context.draw(image, in: CGRect(x: 0, y: 0, width: count, height: length))
        }
        pixels = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: count * length))
    }

    func isStationary(comparedTo next: ScrollSamples) -> Bool {
        var changed = 0
        for index in pixels.indices where abs(Int(pixels[index]) - Int(next.pixels[index])) > 8 {
            changed += 1
            if changed > max(4, length / 40) { return false }
        }
        return true
    }

    func offset(to next: ScrollSamples) -> Int? {
        let width = Self.samples
        let minimum = max(12, length / 4)
        guard length > minimum else { return nil }
        var best = 0
        var result: Int?
        for shift in 1...(length - minimum) {
            let overlap = length - shift
            let inset = overlap / 6
            let span = overlap - 2 * inset
            let count = min(span, 96)
            var forward = 0
            var backward = 0
            var missed = 0
            var rows = 0
            for index in 0..<count {
                let row = inset + index * span / count
                let base = row * width
                let moved = (row + shift) * width
                let before = forward
                for x in 2..<(width - 2) {
                    let value = Int(next.pixels[base + x])
                    let error = abs(value - Int(pixels[moved + x]))
                    if error > 8 {
                        missed += 1
                    } else {
                        if abs(value - Int(pixels[base + x])) > 10 { forward += 1 }
                        if abs(value - Int(next.pixels[moved + x])) > 10 { backward += 1 }
                    }
                }
                if before < forward { rows += 1 }
            }
            let score = min(forward, backward) - 5 * missed
            if rows >= 3, score > max(8, best) {
                best = score
                result = shift
            }
        }
        return result
    }
}

final class ScrollStitcher {
    enum Progress {
        case added, unchanged, noMatch, limit
    }

    private var previous: CGImage
    private var samples: [ScrollAxis: ScrollSamples] = [:]
    private var strips: [CGImage] = []
    private var start = 0
    private(set) var axis: ScrollAxis?
    private(set) var width: Int
    private(set) var height: Int

    init(_ image: CGImage) {
        previous = image
        width = image.width
        height = image.height
    }

    private func context(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private func strip(to end: Int, along direction: ScrollAxis) -> CGImage? {
        let vertical = direction == .vertical
        let w = vertical ? previous.width : end - start
        let h = vertical ? end - start : previous.height
        guard let output = context(width: w, height: h) else { return nil }
        output.draw(previous, in: CGRect(x: vertical ? 0 : -start, y: vertical ? end - previous.height : 0,
                                         width: previous.width, height: previous.height))
        return output.makeImage()
    }

    func add(_ image: CGImage) -> Progress {
        guard previous.width == image.width, previous.height == image.height else { return .noMatch }
        for direction in axis.map({ [$0] }) ?? [.vertical, .horizontal] {
            if samples[direction] == nil { samples[direction] = ScrollSamples(previous, axis: direction) }
            guard let current = samples[direction], let next = ScrollSamples(image, axis: direction) else { return .limit }
            if current.isStationary(comparedTo: next) { return .unchanged }
            guard let shift = current.offset(to: next) else { continue }
            let w = width + (direction == .horizontal ? shift : 0)
            let h = height + (direction == .vertical ? shift : 0)
            let seam = (current.length + shift) / 2
            guard w * h <= 80_000_000, max(w, h) <= 65_535, let piece = strip(to: seam, along: direction) else { return .limit }
            strips.append(piece)
            start = seam - shift
            previous = image
            axis = direction
            samples = [direction: next]
            width = w
            height = h
            return .added
        }
        return .noMatch
    }

    func render() -> CGImage? {
        guard let axis else { return previous }
        guard let output = context(width: width, height: height),
              let last = strip(to: axis.length(previous), along: axis) else { return nil }
        var position = 0
        for piece in strips + [last] {
            output.draw(piece, in: CGRect(x: axis == .vertical ? 0 : position, y: axis == .vertical ? height - position - piece.height : 0,
                                          width: piece.width, height: piece.height))
            position += axis.length(piece)
        }
        return output.makeImage()
    }
}
