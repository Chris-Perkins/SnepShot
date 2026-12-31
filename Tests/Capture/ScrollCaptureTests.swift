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

        let reverse = ScrollStitcher(frame(197))
        for offset in [180, 22, 0] {
            precondition(reverse.add(frame(offset)) == .added)
            precondition(reverse.axis == direction && reverse.reversed)
        }
        precondition(bytes(reverse.render()!) == bytes(original))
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

    static func checkChat() {
        let w = 1120
        let h = 640
        let context = bitmap(w, 2400)
        context.setFillColor(gray: 0.15, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: w, height: 2400))
        // Short messages within a wide, mostly empty dark pane.
        var state: UInt32 = 128
        for line in 0..<40 {
            let y = 2400 - 60 * line - 36
            context.setFillColor(gray: 0.45, alpha: 1)
            context.fillEllipse(in: CGRect(x: 304, y: y, width: 24, height: 24))
            context.setFillColor(gray: 0.88, alpha: 1)
            for letter in 0..<(7 + line % 11) {
                state = state &* 1664525 &+ 1013904223
                context.fill(CGRect(x: 340 + letter * 9, y: y, width: 5, height: 5 + Int(state >> 28)))
            }
        }
        let content = context.makeImage()!
        let sidebar = document(270, h)
        func frame(_ offset: Int, hover: Int = 0, height h: Int = 640) -> CGImage {
            let output = bitmap(w, h)
            output.draw(content, in: CGRect(x: 0, y: h - 2400 + offset, width: w, height: 2400))
            output.draw(sidebar, in: CGRect(x: 0, y: 0, width: 270, height: h))
            output.setFillColor(gray: 0.22, alpha: 1)
            output.fill(CGRect(x: 270, y: h - 32, width: w - 270, height: 32))
            output.fill(CGRect(x: 270, y: 0, width: w - 270, height: 96))
            if hover > 0 {
                output.setFillColor(gray: 0.2, alpha: 1)
                output.fill(CGRect(x: 270, y: hover, width: w - 270, height: 49))
                output.setFillColor(gray: 0.85, alpha: 1)
                output.fill(CGRect(x: 865, y: hover + 20, width: 86, height: 20))
            }
            return output.makeImage()!
        }
        // Moving controls alone and unrelated messages with the same avatars
        // must not start a capture or replace the last good frame.
        let idle = ScrollStitcher(frame(900, hover: 320))
        precondition(idle.add(frame(900, hover: 125)) != .added)
        precondition(idle.add(frame(56, hover: 125)) == .noMatch)
        precondition(idle.axis == nil && idle.height == h)

        let stitcher = ScrollStitcher(frame(900))
        precondition(stitcher.add(frame(883, hover: 312)) == .added)
        precondition(stitcher.reversed && stitcher.height == h + 17)
        precondition(stitcher.add(frame(743, hover: 125)) == .added)
        precondition(stitcher.height == h + 157)
        // Just 62 pixels of scrolling content in common, with a large fixed footer.
        precondition(stitcher.add(frame(293)) == .added)
        precondition(stitcher.height == h + 607)
        precondition(stitcher.add(frame(320)) == .noMatch)
        precondition(stitcher.add(frame(157)) == .added)
        precondition(stitcher.height == h + 743)

        let clean = ScrollStitcher(frame(743))
        precondition(clean.add(frame(293)) == .added)
        let pane = CGRect(x: 270, y: 0, width: w - 270, height: h + 450)
        let expected = frame(293, height: h + 450).cropping(to: pane)!
        precondition(bytes(clean.render()!.cropping(to: pane)!) == bytes(expected))
    }

    static func checkSingleMessage() {
        let context = bitmap(1200, 920)
        context.setFillColor(gray: 0.15, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 1200, height: 920))
        context.textPosition = CGPoint(x: 46, y: 452)
        let message = NSAttributedString(string: "See you at 7!", attributes: [
            .font: NSFont.systemFont(ofSize: 20), .foregroundColor: NSColor.white
        ])
        CTLineDraw(CTLineCreateWithAttributedString(message), context)
        let original = context.makeImage()!
        let stitcher = ScrollStitcher(original.cropping(to: CGRect(x: 0, y: 0, width: 1200, height: 480))!)
        let next = original.cropping(to: CGRect(x: 0, y: 440, width: 1200, height: 480))!
        precondition(stitcher.add(next) == .added)
        precondition(bytes(stitcher.render()!) == bytes(original))
    }

    static func main() {
        checkChat()
        checkSingleMessage()
        check(.vertical)
        check(.horizontal)
        checkFixedBars()
        print("Scrolling capture tests passed")
    }
}
