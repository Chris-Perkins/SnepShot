import AppKit
import SwiftUI

enum HistoryWindow {
    private static let window: NSWindow = {
        let window = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 900,height: 558), styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
        window.title = "Capture History"
        window.minSize = NSSize(width: 695, height: 365)
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }()
    static func show() {
        let frame = window.frame
        window.contentView = NSHostingView(rootView: HistoryGrid())
        window.setFrame(frame, display: false)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

private struct HistoryGrid: View {
    @LocalState private var items = Media.recent()
    @LocalState private var selection: URL?
    @LocalState private var tab = 0
    @LocalState private var search = ""
    private var filtered: [Media] {
        items.filter { item in
            (search.isEmpty || item.name.localizedCaseInsensitiveContains(search)) &&
            (tab == 0 || (tab == 1 && !item.video && !item.animated) || (tab == 2 && item.video) || (tab == 3 && item.animated))
        }
    }
    private var chosen: Media? { filtered.first { $0.url == selection } }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Type", selection: $tab) {
                    Text("All").tag(0)
                    Text("Screenshots").tag(1)
                    Text("Videos").tag(2)
                    Text("GIFs").tag(3)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 336)
                Spacer()
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search captures", text: $search).textFieldStyle(.plain)
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                    }
                }.padding(7).frame(width: 217).background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
            }.padding(.horizontal, 18).padding(.vertical, 12)
            Divider()
            if filtered.isEmpty {
                ContentUnavailableView(search.isEmpty ? "No Captures" : "No Results", systemImage: "photo.stack", description: Text(search.isEmpty ? "New screenshots and recordings appear here." : "Try another file name."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 182, maximum: 280), spacing: 14)], spacing: 18) {
                        ForEach(filtered, id: \.url) { item in
                            HistoryTile(item: item, selected: selection == item.url)
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) { item.edit() }
                                .onTapGesture { selection = item.url }
                                .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
                                .contextMenu {
                                    Button("Restore Quick Access Overlay") { Overlay.show(item) }
                                    Button(item.video || item.animated ? "Edit Recording…" : "Annotate…") { item.edit() }
                                    Button("Copy") { item.copy() }
                                    Button("Save As…") { item.save(ask: true) }
                                    if !item.video {
                                        Button("Pin to Screen") { if let image = item.image { Actions.pin(image) } }
                                        Button("Extract Text") { if let image = item.image { Actions.recognize(image) } }
                                    }
                                    Divider()
                                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                                    Button("Move to Trash", role: .destructive) { trash(item) }
                                }
                        }
                    }.padding(18)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack(spacing: 12) {
                Text("\(filtered.count) capture\(filtered.count == 1 ? "" : "s")").foregroundStyle(.secondary)
                Spacer()
                Group {
                    Button { if let chosen { trash(chosen) } } label: { Image(systemName: "trash") }.help("Move to Trash")
                    Button { chosen?.copy() } label: { Label("Copy", systemImage: "doc.on.doc") }.keyboardShortcut("c")
                    Button { chosen?.save(ask: true) } label: { Label("Save As…", systemImage: "square.and.arrow.down") }.keyboardShortcut("s")
                    Button { chosen?.edit() } label: { Label("Edit", systemImage: "square.and.pencil") }.keyboardShortcut(.return, modifiers: [])
                    Button("Restore") { if let chosen { Overlay.show(chosen) } }.buttonStyle(.borderedProminent)
                }.disabled(chosen == nil)
            }.padding(14)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in items = Media.recent() }
        .onReceive(NotificationCenter.default.publisher(for: .snepMediaAdded)) { _ in items = Media.recent() }
    }
    private func trash(_ item: Media) {
        do {
            try item.trash()
            items.removeAll { $0.url == item.url }
            if selection == item.url { selection = nil }
        } catch { Actions.error(error.localizedDescription) }
    }
}

extension Notification.Name {
    static let snepMediaAdded = Notification.Name("SnepShot.MediaAdded")
}

private struct HistoryTile: View {
    let item: Media
    let selected: Bool
    @LocalState private var thumbnail: NSImage?
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 9).fill(.quaternary)
                if let thumbnail {
                    Image(nsImage: thumbnail).resizable().scaledToFit().padding(5).shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                } else { ProgressView().controlSize(.small) }
            }
            .frame(height: 126)
            .overlay(alignment: .bottomTrailing) {
                if item.video || item.animated {
                    Text(item.animated ? "GIF" : "VIDEO").font(.caption2.bold()).padding(4).foregroundStyle(.white)
                        .background(.black.opacity(0.64), in: RoundedRectangle(cornerRadius: 4)).padding(9)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(selected ? Color.accentColor : .clear, lineWidth: 3))
            Text(item.name).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
            Text(item.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
        }
        .task(id: item.url) { thumbnail = await item.preview(maxPixel: 460) }
    }
}
