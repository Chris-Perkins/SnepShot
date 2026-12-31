import AppKit

@main
@MainActor
struct PasteTests {
    static func main() throws {
        setbuf(stdout, nil)
        _ = NSApplication.shared
        PasteActions.run()
        try ClipboardTests.run()
        try ImageProjectTests.run()
        ImageResizeTests.run()
        ImageFilterTests.run()
        try PasteGeometry.run()
        PasteGestures.run()
        PasteTransforms.run()
        PasteCrop.run()
        PasteLimits.run()
        PasteRoundTrip.run()
        PasteProvider.run()
        PasteDensity.run()
    }
}
