import AppKit
import SwiftUI
import ServiceManagement

let prefs = UserDefaults.standard

typealias LocalState<T> = SwiftUI.State<T>

final class SettingsWindow: NSObject, NSToolbarDelegate {
    static let current = SettingsWindow()
    private let window = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 720,height: 492), styleMask: [.titled,.closable,.miniaturizable], backing: .buffered, defer: false)
    private let sections = [("General","gearshape"),("Screenshots","camera"),("Recording","video"),("Quick Access","rectangle.on.rectangle"),("Shortcuts","keyboard"),("History","clock.arrow.circlepath")]
    private var ids: [NSToolbarItem.Identifier] { sections.map { NSToolbarItem.Identifier($0.0) } }
    private let bar = NSToolbar(identifier: "SnepShotSettings")
    private var selected = 0
    static func showShortcuts() {
        current.selected = 4
        show()
    }
    static func show() {
        let controller = current
        controller.render()
        NSApp.activate(ignoringOtherApps: true)
        controller.window.makeKeyAndOrderFront(nil)
    }
    override init() {
        super.init()
        window.isReleasedWhenClosed = false
        window.toolbarStyle = .preference
        bar.delegate = self
        bar.displayMode = .iconAndLabel
        bar.allowsUserCustomization = false
        window.toolbar = bar
        window.center()
    }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { ids }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { ids }
    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { ids }
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let index = ids.firstIndex(of: id) else { return nil }
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = sections[index].0
        item.image = symbol(sections[index].1, 20, weight: .regular)
        item.target = self
        item.action = #selector(change)
        item.tag = index
        return item
    }
    @objc private func change(_ sender: NSToolbarItem) { selected = sender.tag; render() }
    private func render() {
        bar.selectedItemIdentifier = ids[selected]
        window.title = sections[selected].0
        let view = SettingsForm(section: selected).frame(width: 720, height: 492)
        window.contentView = NSHostingView(rootView: view)
        window.setContentSize(NSSize(width: 720,height: 492))
    }
}

private struct SettingsForm: View {
    let section: Int
    @LocalState private var folder = LocalFiles.directory
    @LocalState private var access = CGPreflightScreenCaptureAccess()
    @LocalState private var login = SMAppService.mainApp.status == .enabled
    @LocalState private var recording: Command?
    @LocalState private var monitor: Any?
    @LocalState private var revision = 0
    @AppStorage("windowBackground") private var backdrop = "gradient"
    @AppStorage("after") private var afterCapture = "overlay"
    @AppStorage("requestedAccess") private var requestedAccess = false
    @AppStorage("prefix") private var prefix = Media.defaultFilenamePrefix
    @AppStorage("popupWidth") private var popupWidth = 210
    @AppStorage("popupSeconds") private var popupSeconds = 0
    @AppStorage("lastPopupInterval") private var interval = 30
    @AppStorage("moveOverlay") private var moveOverlay = true
    private func check(_ title: String, _ key: String) -> some View {
        Toggle(title, isOn: Binding(get: { _ = revision; return prefs.bool(forKey: key) }, set: {
            prefs.set($0, forKey: key)
            revision += 1
        }))
    }
    private func choice<T: Hashable>(_ title: String, _ key: String, _ rows: [(String,T)]) -> some View {
        Picker(title, selection: Binding(get: { _ = revision; return prefs.object(forKey: key) as? T ?? rows[0].1 }, set: { value in
            prefs.set(value, forKey: key)
            revision += 1
            if key == "corner" { Overlay.layout() }
        })) {
            ForEach(rows, id: \.1) { title, value in Text(title).tag(value) }
        }.fixedSize(horizontal: false, vertical: true)
    }
    var body: some View {
        Form {
            switch section {
            case 1: screenshots
            case 2: recordingSettings
            case 3: overlay
            case 4: shortcuts
            case 5: history
            default: general
            }
        }
        .formStyle(.grouped)
        .onDisappear { stopListening() }
        .onReceive(NotificationCenter.default.publisher(for: Shortcuts.changed)) { _ in revision += 1 }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            if recording != nil { stopListening() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            folder = LocalFiles.directory
            access = CGPreflightScreenCaptureAccess()
            login = SMAppService.mainApp.status == .enabled
        }
    }
    @ViewBuilder private var general: some View {
        Section {
            HStack(spacing: 13) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 50, height: 50)
                VStack(alignment: .leading, spacing: 4) {
                    Text("SnepShot").font(.title3.bold())
                    Text(access ? "Screen capture is enabled." : "Allow screen recording to take screenshots and record video.").foregroundStyle(.secondary)
                }
                Spacer()
                if access {
                    Button("Capture Area") { NSApp.keyWindow?.orderOut(nil); (NSApp.delegate as? SnepApp)?.run(.area) }
                } else {
                    Button(requestedAccess ? "Open Settings…" : "Allow Access…") {
                        access = SnepApp.requestAccess()
                    }.buttonStyle(.borderedProminent)
                }
            }
            Toggle("Launch SnepShot at login", isOn: Binding(get: { login }, set: { value in
                do {
                    if value { try SMAppService.mainApp.register() }
                    else { try SMAppService.mainApp.unregister() }
                    login = SMAppService.mainApp.status == .enabled
                } catch { Actions.error(error.localizedDescription) }
            }))
            check("Play sound after taking a screenshot", "playSound")
        }
        Section("Saving") {
            HStack {
                Text("Save to")
                Spacer()
                Button { chooseFolder() } label: { Label(folder?.lastPathComponent ?? "Choose a Folder…", systemImage: "folder") }
            }
            check("Ask for a destination when saving", "askSave")
            TextField("Filename prefix", text: $prefix)
                .multilineTextAlignment(.trailing)
            choice("Image format", "format", [("PNG","png"),("JPEG","jpg")])
        }
        Section("Capture shortcuts") {
            HStack {
                ForEach([Command.area,.full,.record], id: \.self) { command in
                    VStack(spacing: 4) {
                        Text(command.name).foregroundStyle(.secondary)
                        Text(Shortcuts.shared.requested[command]?.label ?? "Unassigned").font(.headline)
                            .foregroundStyle(Shortcuts.shared.conflicts[command] == nil ? Color.primary : Color.orange)
                    }.frame(maxWidth: .infinity)
                }
            }
        }
    }
    private func chooseFolder() {
        if let selected = LocalFiles.chooseDirectory() { folder = selected }
    }
    @ViewBuilder private var screenshots: some View {
        Section("After taking a screenshot") {
            choice("Action", "after", [("Show Quick Access Overlay","overlay"),("Copy to clipboard","copy"),("Save to file","save"),("Copy and save","both"),("Open Annotate","annotate"),("Pin to screen","pin")])
            if afterCapture == "overlay" {
                check("Also copy to clipboard", "alsoCopy")
                check("Also save to file", "alsoSave")
            }
        }
        Section("Capture") {
            check("Hide desktop icons in screenshots", "hideIcons")
            check("Include mouse cursor", "includeCursor")
            check("Freeze screen during selection", "freeze")
            check("Show magnifier", "magnifier")
            choice("Self-timer", "delay", [("3 seconds",3),("5 seconds",5),("10 seconds",10),("30 seconds",30)])
        }
        Section("Window capture") {
            check("Include window shadow", "shadow")
            choice("Background", "windowBackground", [("Transparent","transparent"),("Desktop","desktop"),("Gradient","gradient"),("White","white"),("Black","black"),("Custom image","custom")])
            if backdrop != "transparent" {
                choice("Padding", "windowPadding", [("None",0),("10 pt",10),("20 pt",20),("40 pt",40),("80 pt",80)])
            }
            if backdrop == "custom" {
                Button(LocalFiles.windowImage?.lastPathComponent ?? "Choose an image…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.image]
                    if panel.runModal() == .OK, let url = panel.url, LocalFiles.remember(url, for: .windowImage) { revision += 1 }
                }
            }
        }
        Text("Press Space to select a window. Press A to adjust an area after dragging. Use ⌘ and the arrow keys to resize, then press Return.").foregroundStyle(.secondary)
    }
    @ViewBuilder private var recordingSettings: some View {
        Section("Screen recording") {
            choice("Countdown", "recorder.countdown", [("Off",0),("3 seconds",3),("5 seconds",5),("10 seconds",10)])
            choice("Video frame rate", "recorder.fps", [("15 FPS",15),("24 FPS",24),("30 FPS",30),("60 FPS",60)])
            choice("GIF frame rate", "recorder.gifFPS", [("5 FPS",5),("10 FPS",10),("15 FPS",15),("24 FPS",24),("30 FPS",30)])
            check("Use standard resolution on Retina displays", "recorder.standardResolution")
            check("Show mouse cursor", "showCursorOnRecordings")
            check("Highlight mouse clicks", "highlightClicks")
            check("Show keyboard shortcuts", "showKeystrokes")
        }
        Section("Audio and editing") {
            check("Record microphone", "recorder.microphone")
            check("Record computer audio", "recorder.systemAudio")
            check("Open editor after recording", "editRecording")
        }
    }
    @ViewBuilder private var overlay: some View {
        Section("Appearance") {
            choice("Position on screen", "corner", [("Left","bottomLeft"),("Right","bottomRight"),("Top left","topLeft"),("Top right","topRight")])
            Toggle("Move to active screen", isOn: $moveOverlay)
                .onChange(of: moveOverlay) { Overlay.layout() }
            LabeledContent("Overlay size") {
                Slider(value: Binding(get: { Double(Overlay.sizeIndex) }, set: { value in
                    popupWidth = Overlay.widths[Int(value.rounded())]
                    Overlay.layout()
                }), in: 0...4, step: 1)
                .frame(width: 172)
                .accessibilityLabel("Overlay size")
                .accessibilityValue("\(popupWidth) points")
            }
        }
        Section("Behavior") {
            Toggle("Auto-close", isOn: Binding(get: { popupSeconds > 0 }, set: { value in
                if popupSeconds > 0 { interval = popupSeconds }
                popupSeconds = value ? interval : 0
            }))
            .onChange(of: popupSeconds) { for card in Overlay.panels { card.schedule() } }
            choice("Action", "saveOnTimeout", [("Close",false),("Save and Close",true)]).disabled(popupSeconds == 0)
            Picker("Interval", selection: Binding(get: { popupSeconds == 0 ? interval : popupSeconds }, set: { value in
                popupSeconds = value
                interval = value
            })) {
                ForEach([5,10,30,60], id: \.self) { Text("\($0) seconds").tag($0) }
            }.disabled(popupSeconds == 0)
        }
        Section {
            check("Close after dragging", "dismissAfterDragging")
                .help("Hold Shift while dragging to keep the capture in the tray.")
            choice("Save button behavior", "askSave", [("Save to export location",false),("Choose destination",true)])
                .help("Hold Shift while clicking Save to choose a destination.")
            Button("Restore Last Capture") { Overlay.restore() }
        }
    }
    @ViewBuilder private var history: some View {
        Section("Capture history") {
            choice("Keep recent captures", "historyDays", [("Until next launch",0),("1 day",1),("3 days",3),("7 days",7),("14 days",14),("30 days",30),("Forever",-1)])
            HStack {
                Button("Open Capture History") { HistoryWindow.show() }
                Button("Show in Finder") {
                    try? FileManager.default.createDirectory(at: Media.root, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(Media.root)
                }
            }
        }
        Text("History is stored on this Mac. Expired captures move to the Trash at launch. Files saved to your destination folder are kept separately.").foregroundStyle(.secondary)
    }
    @ViewBuilder private var shortcuts: some View {
        Section {
            Text("Click a shortcut, then press ⌘ or ⇧⌘ with a key. Press Escape to cancel.").foregroundStyle(.secondary)
            if !Shortcuts.shared.conflicts.isEmpty {
                Label("Shortcuts in use", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(Shortcuts.shared.conflictMessage).font(.callout)
            }
            HStack {
                if Shortcuts.shared.hasSystemConflict {
                    Button("Open Keyboard Shortcuts…") { stopListening(); Shortcuts.shared.openKeyboardSettings() }
                }
                Button("Retry") { stopListening(); Shortcuts.shared.reload(); Shortcuts.shared.promptForConflicts() }
            }
        }
        Section {
            ForEach(Command.allCases, id: \.self) { command in
                HStack {
                    Label(command.name, systemImage: command.icon)
                    Spacer()
                    if Shortcuts.shared.conflicts[command] != nil {
                        Button("In Use") { Shortcuts.shared.promptForConflicts() }.buttonStyle(.plain).foregroundStyle(.orange)
                    }
                    Button(recording == command ? "Type shortcut…" : Shortcuts.shared.requested[command]?.label ?? "Record Shortcut") { listen(command) }
                        .frame(minWidth: 126, alignment: .trailing)
                    Button { stopListening(); Shortcuts.shared.set(command, combo: nil); revision += 1 } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain).accessibilityLabel("Remove \(command.name) shortcut")
                }
            }
        }.id(revision)
        Button("Restore Defaults") { stopListening(); Shortcuts.shared.reset(); revision += 1 }
    }
    private func listen(_ command: Command) {
        stopListening()
        recording = command
        let activeWindow = NSApp.keyWindow
        Shortcuts.shared.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window === activeWindow else { return event }
            if event.keyCode == 53 { stopListening(); return nil }
            guard let combo = KeyCombo.recorded(event) else { NSSound.beep(); return nil }
            stopListening()
            Shortcuts.shared.set(command, combo: combo)
            revision += 1
            return nil
        }
    }
    private func stopListening() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            Shortcuts.shared.reload()
        }
        monitor = nil
        recording = nil
    }
}
