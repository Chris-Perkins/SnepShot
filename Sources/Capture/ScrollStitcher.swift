import AppKit

enum ScrollAxis {
    case vertical, horizontal

    func length(_ image: CGImage) -> Int {
        self == .vertical ? image.height : image.width
    }
}

private struct ScrollSamples {
    let length: Int
    // Each sample is eight adjacent pixels across the direction of travel.
    private typealias Row = SIMD8<UInt8>
    private static let columns = 20
    private let pixels: [Row]

    init?(_ image: CGImage, axis: ScrollAxis) {
        length = axis.length(image)
        let count = Self.columns * Row.scalarCount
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
        pixels = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: Row.self), count: Self.columns * length))
    }

    private func difference(_ a: Row, _ b: Row) -> UInt8 {
        (pointwiseMax(a, b) &- pointwiseMin(a, b)).max()
    }

    func isStationary(comparedTo next: ScrollSamples) -> Bool {
        var changed = 0
        for i in pixels.indices where difference(pixels[i], next.pixels[i]) > 8 {
            changed += 1
            if changed > max(4, length / 40) { return false }
        }
        return true
    }

    // A patch covers nine rows, sampled every other row. Keep the scrolling
    // axis at native resolution so the final offset is accurate to one pixel.
    private func textured(at i: Int, threshold: UInt8) -> Bool {
        let step = 2 * Self.columns
        return difference(pixels[i], pixels[i - step]) > threshold ||
               difference(pixels[i], pixels[i + step]) > threshold
    }

    private func matches(at i: Int, in next: ScrollSamples, at j: Int) -> Bool {
        let step = 2 * Self.columns
        return difference(pixels[i], next.pixels[j]) <= 12 &&
               difference(pixels[i - step], next.pixels[j - step]) <= 12 &&
               difference(pixels[i + step], next.pixels[j + step]) <= 12 &&
               difference(pixels[i - 2 * step], next.pixels[j - 2 * step]) <= 12 &&
               difference(pixels[i + 2 * step], next.pixels[j + 2 * step]) <= 12
    }

    private struct Votes {
        var unique = 0
        var count = 0
        var first = Int.max
        var last = 0

        mutating func add(_ row: Int) {
            count += 1
            first = min(first, row)
            last = max(last, row)
        }

        func score(outOf possible: Int, length: Int) -> Int {
            // A short overlap needs distinct details. Repeated shapes alone
            // (avatars, list bullets) need support across a much larger span.
            guard count >= 3, last > first, last - first >= 8 || unique >= 8,
                  unique >= 2 || last - first > length / 4 else { return 0 }
            let weight = count + 3 * unique
            guard count * 3 >= possible, weight * 4 >= possible * 3 else { return 0 }
            return weight
        }
    }

    func offset(to next: ScrollSamples) -> (shift: Int, seam: Int)? {
        let width = Self.columns
        let step = 2 * width
        // Exclude unchanged leading and trailing bars from the overlap.
        guard length >= 12,
              let first = pixels.indices.first(where: { difference(pixels[$0], next.pixels[$0]) > 10 }),
              let last = pixels.indices.last(where: { difference(pixels[$0], next.pixels[$0]) > 10 }) else { return nil }
        let start = max(4, first / width - 2)
        let end = min(length - 4, last / width + 3)
        guard start < end else { return nil }
        var votes = [Votes](repeating: Votes(), count: length * 2)
        var anchors = [Int](repeating: 0, count: length + 1)

        // Only changed, textured patches get a vote. Uniform backgrounds and
        // stationary sidebars can't outvote a few lines of moving text.
        for x in 0..<width {
            let candidates = (start..<end).filter { textured(at: $0 * width + x, threshold: 12) }
            for y in stride(from: start, to: end, by: max(2, length / 320)) {
                let i = y * width + x
                guard next.textured(at: i, threshold: 16),
                      difference(pixels[i], next.pixels[i]) > 16 ||
                      difference(pixels[i - step], next.pixels[i - step]) > 16 ||
                      difference(pixels[i + step], next.pixels[i + step]) > 16 else { continue }
                anchors[y + 1] += 1
                var matchCount = 0
                var index = 0
                for old in candidates where matches(at: old * width + x, in: next, at: i) {
                    index = length + old - y
                    votes[index].add(y)
                    matchCount += 1
                }
                if matchCount == 1 { votes[index].unique += 1 }
            }
        }

        // Prefix sums give the number of anchors inside each possible overlap.
        for i in 1...length { anchors[i] += anchors[i - 1] }
        var best = 0
        var result: (Int, Int)?
        for index in votes.indices where votes[index].count > 0 {
            let shift = index - length
            let possible = anchors[min(end, end - shift)] - anchors[max(start, start - shift)]
            let vote = votes[index]
            let score = vote.score(outOf: possible, length: length)
            if score > best {
                best = score
                result = (shift, (vote.first + vote.last) / 2 + shift)
            } else if score == best {
                result = nil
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
    private var trimmed = 0
    private(set) var reversed = false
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

    private func strip(to seam: Int, along direction: ScrollAxis, reversed: Bool) -> CGImage? {
        let start = reversed ? seam : trimmed
        let end = reversed ? direction.length(previous) - trimmed : seam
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
            guard let match = current.offset(to: next) else { continue }
            let reverse = match.shift < 0
            guard axis == nil || reverse == reversed else { return .noMatch }
            let shift = abs(match.shift)
            let w = width + (direction == .horizontal ? shift : 0)
            let h = height + (direction == .vertical ? shift : 0)
            // Cut inside the matching content, even with unequal fixed bars.
            let seam = reverse ? min(match.seam, current.length - trimmed) : max(match.seam, trimmed)
            guard w * h <= 80_000_000, max(w, h) <= 65_535 else { return .limit }
            let consumed = reverse ? current.length - seam : seam
            if consumed > trimmed {
                guard let piece = strip(to: seam, along: direction, reversed: reverse) else { return .limit }
                strips.append(piece)
            }
            trimmed = consumed - shift
            reversed = reverse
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
              let last = strip(to: reversed ? 0 : axis.length(previous), along: axis, reversed: reversed) else { return nil }
        var position = 0
        let pieces = strips + [last]
        for piece in reversed ? pieces.reversed() : pieces {
            output.draw(piece, in: CGRect(x: axis == .vertical ? 0 : position, y: axis == .vertical ? height - position - piece.height : 0,
                                          width: piece.width, height: piece.height))
            position += axis.length(piece)
        }
        return output.makeImage()
    }
}
