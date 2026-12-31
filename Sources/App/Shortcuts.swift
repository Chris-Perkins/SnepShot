import AppKit
import Carbon.HIToolbox

enum Command: String, CaseIterable {
    case allInOne, area, window, full, displays, previous, timer, scrolling, ocr, record, gif, pause, stop, capturePin, pastePin, pasteEdit, open, history, restore, hide, unlock, preferences
    var name: String {
        switch self {
        case .allInOne: return "All-In-One"
        case .area: return "Capture Area"
        case .window: return "Capture Window"
        case .full: return "Capture Fullscreen"
        case .displays: return "Capture All Displays"
        case .previous: return "Capture Previous Area"
        case .timer: return "Self-Timer"
        case .scrolling: return "Scrolling Capture"
        case .ocr: return "Capture Text (OCR)"
        case .record: return "Record Screen"
        case .gif: return "Record GIF"
        case .pause: return "Pause / Resume Recording"
        case .stop: return "Stop Recording"
        case .capturePin: return "Capture and Pin"
        case .pastePin: return "Pin from Clipboard"
        case .pasteEdit: return "Annotate from Clipboard"
        case .open: return "Open File…"
        case .history: return "Capture History"
        case .restore: return "Restore Last Capture"
        case .hide: return Overlay.hidden ? "Show Overlays" : "Hide Overlays"
        case .unlock: return "Unlock All Pins"
        case .preferences: return "Settings…"
        }
    }
    var icon: String {
        switch self {
        case .allInOne: return "viewfinder"
        case .area: return "viewfinder"
        case .window: return "macwindow"
        case .full: return "display"
        case .displays: return "display.2"
        case .previous: return "arrow.clockwise"
        case .timer: return "timer"
        case .scrolling: return "arrow.down"
        case .ocr: return "text.viewfinder"
        case .record: return "video"
        case .gif: return "photo.on.rectangle.angled"
        case .pause: return "pause.circle"
        case .stop: return "stop.circle.fill"
        case .capturePin, .pastePin: return "pin"
        case .pasteEdit: return "pencil.tip"
        case .open: return "folder"
        case .history: return "clock.arrow.circlepath"
        case .restore: return "arrow.uturn.backward"
        case .hide: return Overlay.hidden ? "eye" : "eye.slash"
        case .unlock: return "lock.open"
        case .preferences: return "gearshape"
        }
    }
    var defaultKey: Int? {
        switch self {
        case .area: return kVK_ANSI_4
        case .full: return kVK_ANSI_3
        case .window: return kVK_ANSI_5
        case .record: return kVK_ANSI_R
        case .history: return kVK_ANSI_H
        case .stop: return kVK_ANSI_Period
        default: return nil
        }
    }
}

struct KeyCombo: Codable, Hashable {
    let code: UInt32
    let modifiers: UInt32
    var flags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        for (bit, flag) in Self.bits where modifiers & UInt32(bit) != 0 { flags.insert(flag) }
        return flags
    }
    static let bits: [(Int, NSEvent.ModifierFlags)] = [(shiftKey,.shift),(cmdKey,.command)]
    var permitted: Bool { [UInt32(cmdKey),UInt32(cmdKey | shiftKey)].contains(modifiers) && !key.isEmpty }
    static func recorded(_ event: NSEvent) -> KeyCombo? {
        guard event.modifierFlags.intersection([.control, .option]).isEmpty else { return nil }
        let combo = KeyCombo(Int(event.keyCode), flags: event.modifierFlags)
        return combo.permitted ? combo : nil
    }
    init(code: UInt32, modifiers: UInt32) {
        self.code = code
        self.modifiers = modifiers
    }
    init(_ key: Int, flags: NSEvent.ModifierFlags) {
        code = UInt32(key)
        modifiers = Self.bits.reduce(0) { sum, pair in flags.contains(pair.1) ? sum | UInt32(pair.0) : sum }
    }
    var key: String {
        let keys = [0:"a",1:"s",2:"d",3:"f",4:"h",5:"g",6:"z",7:"x",8:"c",9:"v",11:"b",12:"q",13:"w",14:"e",15:"r",16:"y",17:"t",18:"1",19:"2",20:"3",21:"4",22:"6",23:"5",24:"=",25:"9",26:"7",27:"-",28:"8",29:"0",30:"]",31:"o",32:"u",33:"[",34:"i",35:"p",37:"l",38:"j",39:"'",40:"k",41:";",42:"\\",43:",",44:"/",45:"n",46:"m",47:".",49:" ",50:"\u{60}"]
        return keys[Int(code)] ?? ""
    }
    var label: String {
        (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "") + (key == " " ? "Space" : key.uppercased())
    }
}

final class Shortcuts {
    static let shared = Shortcuts()
    var action: ((Command) -> Void)?
    private(set) var active: [Command:KeyCombo] = [:]
    private(set) var requested: [Command:KeyCombo] = [:]
    private(set) var conflicts: [Command:Conflict] = [:]
    private var isRecordingShortcut = false
    private var showingAlert = false
    private var settingsObserver: NSObjectProtocol?
    static let changed = Notification.Name("SnepShot.shortcutsChanged")
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts")!
    enum Conflict: Equatable {
        case system, app, duplicate(Command)
    }
    private var reserved: Set<KeyCombo> = []
    private var refs: [Command:EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    func install() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard result == noErr, id.signature == 0x534E4550, id.id < Command.allCases.count else { return OSStatus(eventNotHandledErr) }
            let command = Command.allCases[Int(id.id)]
            guard Shortcuts.shared.refs[command] != nil else { return OSStatus(eventNotHandledErr) }
            Shortcuts.shared.action?(command)
            return noErr
        }, 1, &type, nil, &handler)
        reload()
    }
    func suspend() {
        isRecordingShortcut = true
        for ref in refs.values { UnregisterEventHotKey(ref) }
        refs.removeAll()
    }
    private func reservedKeys() -> Set<KeyCombo> {
        var keys: Set<KeyCombo> = []
        var raw: Unmanaged<CFArray>?
        if CopySymbolicHotKeys(&raw) == noErr, let entries = raw?.takeRetainedValue() as? [[String: Any]] {
            for item in entries {
                guard item[kHISymbolicHotKeyEnabled as String] as? Bool == true,
                      let code = item[kHISymbolicHotKeyCode as String] as? UInt32,
                      let modifiers = item[kHISymbolicHotKeyModifiers as String] as? UInt32 else { continue }
                keys.insert(KeyCombo(code: code, modifiers: modifiers))
            }
        }
        return keys
    }
    static func preferred(_ command: Command, defaults: UserDefaults) -> KeyCombo? {
        let key = "shortcut.\(command.rawValue)"
        if let data = defaults.data(forKey: key) {
            guard !data.isEmpty, let previous = try? JSONDecoder().decode(KeyCombo.self, from: data) else { return nil }
            if previous.permitted { return previous }
            let migrated = KeyCombo(Int(previous.code), flags: previous.flags.union(.command))
            guard migrated.permitted else { return nil }
            defaults.set(try? JSONEncoder().encode(migrated), forKey: key)
            return migrated
        }
        return command.defaultKey.map { KeyCombo($0, flags: [.command, .shift]) }
    }

    func reload() {
        suspend()
        isRecordingShortcut = false
        active.removeAll()
        requested.removeAll()
        conflicts.removeAll()
        reserved = reservedKeys()
        let custom = Command.allCases.filter { prefs.data(forKey: "shortcut.\($0.rawValue)") != nil }
        for command in custom + Command.allCases.filter({ !custom.contains($0) }) {
            guard let combo = Self.preferred(command, defaults: prefs) else { continue }
            requested[command] = combo
            if let owner = active.first(where: { $0.value == combo })?.key {
                conflicts[command] = .duplicate(owner)
            } else if reserved.contains(combo) {
                conflicts[command] = .system
            } else if !register(command, combo) {
                conflicts[command] = .app
            }
        }
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    private func register(_ command: Command, _ combo: KeyCombo) -> Bool {
        guard combo.permitted else { return false }
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x534E4550, id: UInt32(Command.allCases.firstIndex(of: command)!))
        let result = RegisterEventHotKey(combo.code, combo.modifiers, id, GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref)
        guard result == noErr, let ref else { return false }
        refs[command] = ref
        active[command] = combo
        return true
    }

    func set(_ command: Command, combo: KeyCombo?) {
        if let combo {
            guard combo.permitted else { return }
            if let existing = requested.first(where: { $0.key != command && $0.value == combo })?.key {
                Actions.error("\(combo.label) is assigned to \(existing.name). Clear that shortcut first.")
                return
            }
            prefs.set(try? JSONEncoder().encode(combo), forKey: "shortcut.\(command.rawValue)")
        } else {
            prefs.set(Data(), forKey: "shortcut.\(command.rawValue)")
        }
        reload()
        if conflicts[command] != nil { promptForConflicts() }
    }

    func reset() {
        for command in Command.allCases { prefs.removeObject(forKey: "shortcut.\(command.rawValue)") }
        reload()
        promptForConflicts()
    }

    func retryIfNeeded() {
        guard !isRecordingShortcut, !showingAlert, !conflicts.isEmpty else { return }
        reload()
    }

    func openKeyboardSettings() {
        let workspace = NSWorkspace.shared
        if settingsObserver == nil {
            settingsObserver = workspace.notificationCenter.addObserver(forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.bundleIdentifier == "com.apple.systempreferences" else { return }
                if let observer = self.settingsObserver { workspace.notificationCenter.removeObserver(observer) }
                self.settingsObserver = nil
                self.retryIfNeeded()
            }
        }
        if !NSWorkspace.shared.open(Self.settingsURL) {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.keyboard?Shortcuts")!)
        }
    }

    static func systemHint(for combo: KeyCombo) -> String? {
        guard combo.flags == [.command, .shift] else { return nil }
        switch combo.key {
        case "3": return "Save picture of screen as a file"
        case "4": return "Save picture of selected area as a file"
        case "5": return "Screenshot and recording options"
        case "6":
            if #available(macOS 27, *) { return "Ask Siri about selected area" }
            return "Save picture of the Touch Bar as a file"
        default: return nil
        }
    }

    var hasSystemConflict: Bool { conflicts.values.contains(.system) }
    var conflictMessage: String {
        var messages: [String] = []
        var screenshotRows: [String] = []
        var hasOtherSystemKey = false
        for command in Command.allCases {
            guard let reason = conflicts[command], let combo = requested[command] else { continue }
            let item = "\(combo.label)   \(command.name)"
            switch reason {
            case .system:
                messages.append("\(item)  ·  macOS")
                if let name = Self.systemHint(for: combo) { screenshotRows.append("“\(name)”") }
                else { hasOtherSystemKey = true }
            case .app: messages.append("\(item)  ·  Another app")
            case .duplicate(let owner): messages.append("\(item)  ·  \(owner.name)")
            }
        }
        if !screenshotRows.isEmpty {
            messages.append("\nIn Keyboard Shortcuts, select Screenshots in the sidebar and turn off " + screenshotRows.joined(separator: " and ") + ".")
            if conflicts.keys.contains(where: { requested[$0]?.key == "6" && conflicts[$0] == .system }) {
                messages.append("macOS can reserve ⇧⌘6 even when this row is hidden. If it’s missing, choose a different shortcut in SnepShot.")
            }
        }
        if hasOtherSystemKey { messages.append("\nDisable the matching shortcut in Keyboard Shortcuts.") }
        if conflicts.values.contains(.app) { messages.append("\nDisable the matching shortcuts in the other app or quit that app.") }
        if !conflicts.isEmpty { messages.append("\nReturn to SnepShot to retry, or choose different keys in Settings → Shortcuts.") }
        return messages.joined(separator: "\n")
    }

    func promptForConflicts() {
        guard !showingAlert, !conflicts.isEmpty else { return }
        showingAlert = true
        let alert = NSAlert()
        alert.messageText = "Some SnepShot shortcuts are in use"
        alert.informativeText = conflictMessage
        alert.addButton(withTitle: hasSystemConflict ? "Open Keyboard Shortcuts…" : "Change SnepShot Shortcuts…")
        alert.addButton(withTitle: "Retry")
        alert.addButton(withTitle: "Later").keyEquivalent = "\u{1b}"
        NSApp.activate(ignoringOtherApps: true)
        let choice = alert.runModal()
        showingAlert = false
        switch choice {
        case .alertFirstButtonReturn:
            if hasSystemConflict { openKeyboardSettings() }
            else { SettingsWindow.showShortcuts() }
        case .alertSecondButtonReturn:
            reload()
            if conflicts.isEmpty { Toast.show("Shortcuts Enabled", symbol: "keyboard") }
            else { DispatchQueue.main.async { self.promptForConflicts() } }
        default: break
        }
    }
}
