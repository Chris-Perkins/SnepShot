import AppKit

enum EditorAddMenu {
    static func make(capture: @escaping () -> Void, paste: @escaping () -> Void, choose: @escaping () -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.minimumWidth = 218
        let screenshot = EditorItem("Take Screenshot", command: capture)
        screenshot.keyEquivalent = "i"
        screenshot.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(screenshot)
        menu.addItem(EditorItem("Paste From Clipboard", command: paste))
        menu.addItem(.separator())
        let file = EditorItem("Choose From File...", command: choose)
        file.keyEquivalent = "i"
        file.keyEquivalentModifierMask = .command
        menu.addItem(file)
        return menu
    }
}
