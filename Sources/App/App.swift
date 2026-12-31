import AppKit
import UniformTypeIdentifiers

final class SnepApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var status: NSStatusItem!
    private let menu = NSMenu()
    private var timer: Timer?
    private var countdown = 0
    private var pendingCapture: DispatchWorkItem?
    private var openQueue: [URL] = []
    private var finishedLaunching = false

    static func registerDefaults() {
        updateFilenamePrefix(in: prefs)
        prefs.register(defaults: [
            "freeze": true, "magnifier": true, "shadow": true, "hideIcons": true,
            "popupWidth": 210, "popupSeconds": 0, "corner": "bottomLeft", "moveOverlay": true,
            "dismissAfterDragging": true, "historyDays": 7, "delay": 5,
            "windowBackground": "gradient", "windowPadding": 20,
            "prefix": Media.defaultFilenamePrefix, "format": "png", "after": "overlay",
            "playSound": true, "showCursorOnRecordings": true,
            "recorder.countdown": 3, "recorder.fps": 30, "recorder.gifFPS": 15
        ])
    }

    static func updateFilenamePrefix(in defaults: UserDefaults) {
        guard !defaults.bool(forKey: "adoptedSnepShotPrefix") else { return }
        if defaults.string(forKey: "prefix") == "ScreenShot" {
            defaults.set(Media.defaultFilenamePrefix, forKey: "prefix")
        }
        defaults.set(true, forKey: "adoptedSnepShotPrefix")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = symbol("camera.viewfinder", 17, weight: .regular)
        status.button?.imagePosition = .imageLeading
        status.button?.toolTip = "SnepShot"
        status.button?.setAccessibilityLabel("SnepShot")
        status.menu = menu
        menu.delegate = self
        Shortcuts.shared.action = { [weak self] command in self?.run(command) }
        Shortcuts.shared.install()
        LocalFiles.restore()
        Recorder.shared.updateStatus = { [weak self] text in
            guard let self, self.timer == nil else { return }
            self.status.button?.title = text
            self.status.button?.image = symbol(text.isEmpty ? "camera.viewfinder" : "record.circle", 17, weight: .regular)
            self.status.button?.contentTintColor = text.isEmpty ? nil : .systemRed
        }
        Media.prune()
        if ProcessInfo.processInfo.arguments.contains("--restore-tray"), let item = Media.recent().first { Overlay.show(item) }
        finishedLaunching = true
        for url in openQueue { openFile(url) }
        openQueue.removeAll()
        if (!prefs.bool(forKey: "welcomed") || ProcessInfo.processInfo.arguments.contains("--settings")) && !ProcessInfo.processInfo.arguments.contains("--quiet") {
            prefs.set(true, forKey: "welcomed")
            SettingsWindow.show()
        }
        DispatchQueue.main.async { Shortcuts.shared.promptForConflicts() }
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) { Overlay.layout() }
    func applicationDidBecomeActive(_ notification: Notification) {
        if finishedLaunching { Shortcuts.shared.retryIfNeeded() }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { SettingsWindow.show() }
        return true
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        if !finishedLaunching { openQueue.append(contentsOf: urls); return }
        for url in urls { openFile(url) }
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if Recorder.shared.isRecording {
            let alert = NSAlert()
            alert.messageText = "Finish your recording before quitting"
            alert.informativeText = "Stop the recording and wait for it to finish saving."
            alert.addButton(withTitle: "Stop Recording")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn { Recorder.shared.stop() }
            return .terminateCancel
        }
        return ImageEditor.confirmTermination() ? .terminateNow : .terminateCancel
    }

    private func openFile(_ url: URL) {
        if url.scheme == "snepshot" {
            let mapping: [String:Command] = ["all-in-one":.allInOne, "capture-area":.area, "capture-window":.window,
               "record-screen":.record, "record-gif":.gif, "capture-text":.ocr, "scrolling-capture":.scrolling,
               "capture-history":.history, "settings":.preferences, "open":.open, "capture-and-pin":.capturePin]
            if let command = mapping[url.host ?? ""] { run(command) }
            return
        }
        guard LocalFiles.accept(url) else { return }
        if url.pathExtension.lowercased() == "snepshot" {
            do {
                let (image, document) = try Project.read(url)
                ImageEditor.open(image, imported: true, project: document)
            } catch { Actions.error("Couldn’t open this SnepShot project. " + error.localizedDescription) }
            return
        }
        let item = Media(url: url)
        if item.video || item.animated { item.edit() }
        else if let image = item.image { ImageEditor.open(image, imported: true) }
        else { Actions.error("Couldn’t open \(url.lastPathComponent).") }
    }
    private func installEditMenu() {
        let bar = NSMenu()
        let appMenu = NSMenu()
        let appItem = bar.addItem(withTitle: "SnepShot", action: nil, keyEquivalent: "")
        appItem.submenu = appMenu
        appMenu.addItem(CommandItem("Settings…", key: ",") { SettingsWindow.show() })
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit SnepShot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        bar.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        for (name, action, key) in [("Undo","undo:","z"),("Redo","redo:","Z"),("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            edit.addItem(withTitle: name, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        let file = NSMenu(title: "File")
        bar.addItem(withTitle: "File", action: nil, keyEquivalent: "").submenu = file
        file.addItem(CommandItem("Open…", key: "o") { [weak self] in self?.run(.open) })
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = bar
    }

    @objc func paste(_ sender: Any?) {
        guard NSApp.modalWindow == nil else { return }
        run(.pasteEdit)
    }

    static func clipboardShortcut(_ open: @escaping () -> Void) -> NSMenuItem {
        let item = CommandItem("Paste", key: "v", run: open)
        item.isHidden = true
        item.allowsKeyEquivalentWhenHidden = true
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        Shortcuts.shared.retryIfNeeded()
        menu.removeAllItems()
        menu.minimumWidth = 244
        menu.font = .menuFont(ofSize: 13)
        func add(_ commands: [Command], to target: NSMenu? = nil) {
            for command in commands {
                let combo = Shortcuts.shared.active[command]
                let key = combo?.key ?? (command == .preferences ? "," : "")
                let item = CommandItem(command == .history ? "Capture History…" : command.name,
                                       key: key, flags: combo?.flags ?? .command) { [weak self] in
                    DispatchQueue.main.asyncAfter(deadline: .now()+0.12) { self?.run(command) }
                }
                item.image = command.menuImage
                item.showMenuImage()
                (target ?? menu).addItem(item)
            }
        }
        add([.area])
        if prefs.string(forKey: "lastRect") != nil { add([.previous]) }
        add([.full])
        if NSScreen.screens.count > 1 { add([.displays]) }
        add([.window, .scrolling])
        add(Recorder.shared.isRecording ? [.stop, .pause] : [.record, .gif])
        menu.addItem(.separator())
        if !Pins.active.isEmpty {
            let pins = NSMenu()
            let pinItem = menu.addItem(withTitle: "Pinned Screenshots (\(Pins.active.count))", action: nil, keyEquivalent: "")
            pinItem.image = MenuArtwork.symbolImage("pin.fill")
            pinItem.showMenuImage()
            pinItem.submenu = pins
            pins.addItem(CommandItem(Pins.hidden ? "Show All Pins" : "Hide All Pins") { Pins.toggleVisibility() })
            add([.unlock], to: pins)
            pins.addItem(CommandItem("Close All Pins") { Pins.closeAll() })
        }
        add([.history])
        if !Overlay.panels.isEmpty {
            add([.hide])
            let close = CommandItem("Close All Overlays", "xmark.circle") { Overlay.closeAll() }
            close.image = MenuArtwork.symbolImage("xmark.circle")
            menu.addItem(close)
        }
        menu.addItem(.separator())
        add([.preferences])
        menu.addItem(.separator())
        menu.addItem(CommandItem("Quit") { NSApp.terminate(nil) })
        menu.addItem(Self.clipboardShortcut { [weak self] in
            DispatchQueue.main.async { self?.run(.pasteEdit) }
        })
    }
    func run(_ command: Command) {
        switch command {
        case .preferences: SettingsWindow.show()
        case .restore: Overlay.restore()
        case .history: HistoryWindow.show()
        case .hide: Overlay.toggle()
        case .unlock: Pins.unlock()
        case .open:
            let open = NSOpenPanel()
            open.allowedContentTypes = [.image,.movie,UTType(exportedAs: "local.snepshot.project")]
            open.allowsMultipleSelection = true
            NSApp.activate(ignoringOtherApps: true)
            if open.runModal() == .OK { for url in open.urls { openFile(url) } }
        case .pastePin,.pasteEdit:
            guard let image = LocalFiles.image(from: .general) else { Toast.show("No Image on Clipboard", symbol: "doc.on.clipboard"); return }
            if command == .pastePin { Actions.pin(image) } else { ImageEditor.open(image, imported: true) }
        case .stop: Recorder.shared.stop()
        case .pause: Recorder.shared.togglePause()
        default:
            guard Self.requestAccess() else { return }
            cancelCountdown()
            Capture.shared.cancel()
            OnePanel.cancel()
            ScrollCapture.cancelActive()
            if command == .allInOne {
                OnePanel.show { [weak self] command, rect, screen in self?.capture(command, rect: rect, on: screen) }
            } else { capture(command) }
        }
    }
    private static var showingPermission = false
    @discardableResult static func requestAccess() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        guard !showingPermission else { return false }
        showingPermission = true
        defer { showingPermission = false }
        if !prefs.bool(forKey: "requestedAccess") {
            prefs.set(true, forKey: "requestedAccess")
            return CGRequestScreenCaptureAccess()
        }
        let alert = NSAlert()
        alert.messageText = "Allow SnepShot to capture your screen"
        alert.informativeText = "Enable SnepShot under Privacy & Security → Screen & System Audio Recording. If macOS asks, quit and reopen SnepShot."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
        return false
    }
    private func capture(_ command: Command, rect: CGRect? = nil, on screen: NSScreen? = nil) {
        let finish: CaptureResult = { image, rect, display in
            if prefs.bool(forKey: "playSound") { NSSound(named: "Tink")?.play() }
            if command == .ocr { Actions.recognize(image) }
            else if command == .capturePin { Pins.show(image, at: rect.origin) }
            else { Actions.receive(image, screen: display) }
        }
        let chosen: CaptureResult = { [weak self] image, area, display in
            guard let self else { return }
            prefs.set(NSStringFromRect(area), forKey: "lastRect")
            switch command {
            case .gif, .record:
                Recorder.shared.prepare(rect: area, screen: display, gif: command == .gif)
            case .timer:
                self.delayCapture { Capture.shared.region(area, on: display, completion: finish) }
            case .scrolling:
                ScrollCapture.start(area, screen: display, initial: image, completion: finish)
            default: finish(image, area, display)
            }
        }
        if let rect, let screen, !rect.isEmpty {
            Capture.shared.region(rect, on: screen, completion: command == .full ? finish : chosen)
        } else if command == .full || command == .displays {
            Capture.shared.full(all: command == .displays, completion: finish)
        } else if command == .previous, let string = prefs.string(forKey: "lastRect"),
                  let screen = NSScreen.screens.first(where: { $0.frame.intersects(NSRectFromString(string)) }) {
            Capture.shared.region(NSRectFromString(string), on: screen, completion: finish)
        } else {
            Capture.shared.area(window: command == .window, completion: chosen)
        }
    }
    private func delayCapture(_ completion: @escaping () -> Void) {
        countdown = max(1, prefs.integer(forKey: "delay"))
        status.button?.title = " \(countdown)"
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.countdown -= 1
            if self.countdown > 0 { self.status.button?.title = " \(self.countdown)" }
            else {
                self.cancelCountdown()
                let capture = DispatchWorkItem(block: completion)
                self.pendingCapture = capture
                DispatchQueue.main.asyncAfter(deadline: .now()+0.12, execute: capture)
            }
        }
    }
    private func cancelCountdown() {
        pendingCapture?.cancel()
        pendingCapture = nil
        timer?.invalidate()
        timer = nil
        status.button?.title = ""
    }
}
