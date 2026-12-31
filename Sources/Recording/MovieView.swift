import AVKit
import SwiftUI

private struct MoviePlayer: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.videoGravity = .resizeAspect
        view.player = player
        return view
    }
    func updateNSView(_ nsView: AVPlayerView, context: Context) {}
}

private func movieTime(_ seconds: Double) -> String {
    let ticks = Int((seconds * 100).rounded())
    return String(format: "%02d:%02d.%02d", ticks / 6000, ticks / 100 % 60, ticks % 100)
}

struct MovieView: View {
    @ObservedObject var editor: MovieEditor

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color.black
                if editor.duration > 0 {
                    MoviePlayer(player: editor.player)
                        .allowsHitTesting(false)
                    Color.clear.contentShape(Rectangle()).onTapGesture { editor.toggle() }
                } else {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Preparing preview…").foregroundStyle(.white)
                        if editor.progress > 0 {
                            ProgressView(value: editor.progress).frame(width: 180)
                        }
                    }
                    .preferredColorScheme(.dark)
                }
            }
            if editor.duration > 0 {
                VStack(spacing: 14) {
                    transport
                    MovieTimeline(editor: editor)
                    footer
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
        }
        .background(.regularMaterial)
        .disabled(editor.exporting)
        .overlay {
            if editor.exporting {
                ZStack {
                    Color.black.opacity(0.34)
                    VStack(spacing: 16) {
                        Text(editor.gif ? "Exporting GIF…" : "Exporting MP4…").font(.headline)
                        ProgressView(value: editor.progress).frame(width: 240)
                        Button("Cancel") { editor.cancel() }.keyboardShortcut(.cancelAction)
                    }
                    .padding(24)
                    .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .shadow(radius: 18)
                }
            }
        }
    }

    private var transport: some View {
        HStack(spacing: 14) {
            Button { editor.toggle() } label: {
                Image(systemName: editor.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 16)).frame(width: 22, height: 24)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [])
            .help("Play or pause (Space)")
            HStack(spacing: 6) {
                Text(movieTime(editor.position))
                Text("/  " + movieTime(editor.duration)).foregroundStyle(.secondary)
            }
            .font(.system(size: 12, design: .monospaced))
            Spacer()
            if editor.hasAudio {
                Button { editor.muted.toggle() } label: {
                    Image(systemName: editor.muted || editor.gif ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .frame(width: 24)
                }
                .buttonStyle(.plain)
                .disabled(editor.gif)
                .help(editor.gif ? "GIFs have no audio" : editor.muted ? "Unmute" : "Mute")
            }
            Picker("Speed", selection: $editor.speed) {
                ForEach([0.5, 0.75, 1, 1.25, 1.5, 2, 3, 4], id: \.self) { speed in
                    Text(String(format: "%g×", speed)).tag(speed)
                }
            }
            .frame(width: 120)
            .help("Playback and export speed")
            Picker("Format", selection: $editor.gif) {
                Text("MP4").tag(false)
                Text("GIF").tag(true)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 114)
            .help("Export format")
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Image(systemName: "scissors").foregroundStyle(.secondary)
            Text(movieTime(editor.start) + "  –  " + movieTime(editor.end))
                .font(.system(size: 12, design: .monospaced))
            Divider().frame(height: 14)
            Text("Output " + movieTime((editor.end - editor.start) / editor.speed))
                .monospacedDigit().foregroundStyle(.secondary)
            Spacer()
            Button("Reset") { editor.reset() }
            Button("Export…") { editor.export() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("s", modifiers: .command)
        }
    }
}

private struct MovieTimeline: View {
    @ObservedObject var editor: MovieEditor
    @Namespace private var coordinateSpace
    private let grip: CGFloat = 13
    private let height: CGFloat = 54

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width - 2 * grip)
            let left = width * editor.start / editor.duration
            let right = width * editor.end / editor.duration
            let position = width * editor.position / editor.duration
            ZStack(alignment: .leading) {
                filmstrip(width)
                    .overlay(alignment: .leading) { Color.black.opacity(0.65).frame(width: left) }
                    .overlay(alignment: .trailing) { Color.black.opacity(0.65).frame(width: width - right) }
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .offset(x: grip)
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(.yellow, lineWidth: 2)
                    .frame(width: right - left + 2 * grip, height: height)
                    .offset(x: left)
                Capsule().fill(.white)
                    .frame(width: 3, height: height + 8)
                    .shadow(color: .black.opacity(0.8), radius: 2)
                    .offset(x: position + grip - 1.5)
                Color.clear.contentShape(Rectangle())
                    .gesture(drag(width, edge: nil))
                    .help("Drag to scrub the preview")
                handle(width, leading: true).offset(x: left)
                handle(width, leading: false).offset(x: right + grip)
            }
            .frame(height: height)
            .coordinateSpace(name: coordinateSpace)
        }
        .frame(height: height)
    }

    private func filmstrip(_ width: CGFloat) -> some View {
        let tileWidth = width / CGFloat(MovieEditor.frameCount)
        return HStack(spacing: 0) {
            ForEach(0..<MovieEditor.frameCount, id: \.self) { i in
                Color.black.opacity(0.8)
                    .overlay {
                        if editor.frames.indices.contains(i) {
                            Image(nsImage: editor.frames[i]).resizable().scaledToFill()
                        }
                    }
                    .frame(width: tileWidth, height: height - 4)
                    .clipped()
            }
        }
    }

    private func handle(_ width: CGFloat, leading: Bool) -> some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(.yellow)
            .overlay { Capsule().fill(.black.opacity(0.75)).frame(width: 2, height: 20) }
            .frame(width: grip, height: height)
            .contentShape(Rectangle())
            .gesture(drag(width, edge: leading ? .leading : .trailing))
            .help(leading ? "Drag to trim the start" : "Drag to trim the end")
            .accessibilityLabel(leading ? "Trim start" : "Trim end")
    }

    private func drag(_ width: CGFloat, edge: Edge?) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(coordinateSpace)).onChanged { value in
            let x = value.location.x - grip
            let minimum = min(editor.duration, 0.05)
            if edge == .leading {
                editor.start = max(0, min(editor.end - minimum, (x + grip / 2) / width * editor.duration))
                editor.seek(editor.start)
            } else if edge == .trailing {
                editor.end = min(editor.duration, max(editor.start + minimum, (x - grip / 2) / width * editor.duration))
                editor.seek(editor.end)
            } else {
                editor.seek(x / width * editor.duration)
            }
        }
    }
}
