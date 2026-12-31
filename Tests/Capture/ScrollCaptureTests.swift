import AppKit

@main
enum ScrollCaptureTests {
    static func bitmap(_ w: Int, _ h: Int) -> CGContext {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    static func document(_ width: Int, _ height: Int) -> CGImage {
        let context = bitmap(width, height)
        let data = context.data!.assumingMemoryBound(to: UInt32.self)
        var state: UInt32 = 42
        for n in 0..<(width * height) {
            state = state &* 1664525 &+ 1013904223
            data[n] = 0xff000000 | (state >> 8)
        }
        return context.makeImage()!
    }

    static func bytes(_ image: CGImage) -> Data {
        let context = bitmap(image.width, image.height)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Data(bytes: context.data!, count: image.width * image.height * 4)
    }

    static func check(_ direction: ScrollAxis) {
        let vertical = direction == .vertical
        let w = 173
        let h = 212
        let original = document(w + (vertical ? 0 : 197), h + (vertical ? 197 : 0))
        func frame(_ offset: Int) -> CGImage {
            original.cropping(to: CGRect(x: vertical ? 0 : offset, y: vertical ? offset : 0, width: w, height: h))!
        }
        let stitcher = ScrollStitcher(frame(0))
        precondition(stitcher.add(frame(0)) == .unchanged)
        precondition(stitcher.add(frame(1)) == .added)
        precondition(stitcher.axis == direction)
        precondition(stitcher.add(frame(0)) == .noMatch)
        for offset in [48, 169, 197] {
            precondition(stitcher.add(frame(offset)) == .added)
            precondition(stitcher.add(frame(offset)) == .unchanged)
        }
        let output = stitcher.render()!
        precondition(output.width == original.width && output.height == original.height)
        precondition(bytes(output) == bytes(original))
    }

    static func checkFixedBars() {
        let w = 720
        let h = 480
        let context = bitmap(w, 1600)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: w, height: 1600))
        context.setFillColor(gray: 0.1, alpha: 1)
        for line in 0..<58 {
            for word in 0...((line * 3) % 8) {
                context.fill(CGRect(x: 37 + word * 80, y: 18 + line * 27, width: 20 + (line * 17 + word * 11) % 50, height: 10))
            }
        }
        let content = context.makeImage()!
        func frame(_ offset: Int, height: Int = h) -> CGImage {
            let output = bitmap(w, height)
            output.draw(content, in: CGRect(x: 0, y: height - 1600 + offset, width: w, height: 1600))
            output.setFillColor(gray: 0.6, alpha: 1)
            output.fill(CGRect(x: 0, y: height - 37, width: w, height: 37))
            output.fill(CGRect(x: 0, y: 0, width: w, height: 24))
            return output.makeImage()!
        }
        let stitcher = ScrollStitcher(frame(0))
        precondition(stitcher.add(frame(750)) == .noMatch)
        for offset in [10, 91, 214, 363, 365, 391] {
            precondition(stitcher.add(frame(offset)) == .added)
            precondition(stitcher.height == h + offset)
        }
        precondition(bytes(stitcher.render()!) == bytes(frame(0, height: h + 391)))
    }

    static func main() {
        check(.vertical)
        check(.horizontal)
        checkFixedBars()
        print("Scrolling capture tests passed")
    }
}
