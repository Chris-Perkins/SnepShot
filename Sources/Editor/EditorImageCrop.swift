import AppKit

extension EditorMark {
    func croppedImage(to rect: CGRect) -> EditorMark? {
        guard tool == .image else { return self }
        let frame = bounds
        let visible = frame.intersection(rect)
        guard !visible.isEmpty, let image else { return nil }
        if visible == frame { return self }

        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let scaleX = CGFloat(source.width) / frame.width
        let scaleY = CGFloat(source.height) / frame.height
        let pixels = CGRect(x: (visible.minX - frame.minX) * scaleX, y: (frame.maxY - visible.maxY) * scaleY,
                            width: visible.width * scaleX, height: visible.height * scaleY).integral
        guard let cropped = source.cropping(to: pixels) else { return nil }

        var mark = self
        mark.points = [visible.origin, visible.editorCorners[2]]
        let size = CGSize(width: max(0.5, image.size.width * CGFloat(cropped.width) / CGFloat(source.width)),
                          height: max(0.5, image.size.height * CGFloat(cropped.height) / CGFloat(source.height)))
        mark.image = NSImage(cgImage: cropped, size: size)
        return mark
    }
}
