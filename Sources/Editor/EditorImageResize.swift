import AppKit

extension EditorMark {
    func resizedImageRect(handle: Int, toward point: CGPoint, proportional: Bool) -> CGRect {
        let rect = bounds
        let corners = rect.editorCorners
        guard corners.indices.contains(handle) else { return rect }
        let anchor = corners[(handle + 2) % 4]
        let left = handle == 0 || handle == 3
        let bottom = handle < 2
        let dx = left ? anchor.x - point.x : point.x - anchor.x
        let width: CGFloat
        let height: CGFloat
        if proportional && !rect.isEmpty {
            let minimumScale = min(1, 0.5 / min(rect.width, rect.height))
            let scale = max(minimumScale, dx / rect.width)
            width = rect.width * scale
            height = rect.height * scale
        } else {
            width = max(0.5, dx)
            height = max(0.5, bottom ? anchor.y - point.y : point.y - anchor.y)
        }
        return CGRect(x: left ? anchor.x - width : anchor.x, y: bottom ? anchor.y - height : anchor.y,
                      width: width, height: height)
    }
}
