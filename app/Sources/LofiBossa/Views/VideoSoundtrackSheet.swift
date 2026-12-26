import SwiftUI
import AVKit
import UniformTypeIdentifiers

/// "Video soundtrack": pick a video from Files, match the song's length to it, preview the music
/// against the picture, and export the video with the music mixed in. Works offline.
struct VideoSoundtrackSheet: View {
    @Bindable var model: ProjectViewModel
    @Environment(\.dismiss) private var dismiss

    private enum Stage: Equatable { case idle, working, done(URL), failed(String) }

    @State private var picking = false
    @State private var videoURL: URL?
    @State private var info: VideoSoundtrack.Info?
    @State private var player: AVPlayer?
    @State private var options = VideoSoundtrack.Options()
    @State private var stage: Stage = .idle
    @State private var previewing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SaudadeSpace.s20) {
                HStack {
                    Text("Video Soundtrack").saudadeFont(.displayS).foregroundStyle(Color.ink)
                    Spacer()
                    Button("Close") { stopPreview(); dismiss() }.buttonStyle(.saudadeSecondary).keyboardShortcut(.cancelAction)
                }
                if let info, let player {
                    VideoPlayer(player: player)
                        .frame(minHeight: 180, maxHeight: 260)
                        .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.tile, style: .continuous))
                    Text("\(videoURL?.lastPathComponent ?? "Video") · \(formatTimecode(info.duration))"
                         + (info.hasAudio ? "" : " · no sound"))
                        .saudadeFont(.meta).foregroundStyle(Color.ink2)
                    controls(info)
                } else {
                    Text("No video")
                        .saudadeFont(.body).foregroundStyle(Color.ink3)
                        .help("The music is mixed into a copy; the original is not changed.")
                }
                Button(videoURL == nil ? "Choose Video…" : "Choose Another…") { picking = true }
                    .buttonStyle(.saudadeSecondary)
                    .accessibilityIdentifier("video-choose")
                footer
            }
            .padding(SaudadeSpace.s24)
        }
        .background(Color.surface)
        #if os(macOS)
        .frame(width: 520, height: 600)
        #endif
        .fileImporter(isPresented: $picking, allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie]) { result in
            if case .success(let url) = result { Task { await load(url) } }
        }
        .onDisappear { stopPreview() }
        .saudadeStyle(model.project.style)
    }

    @ViewBuilder private func controls(_ info: VideoSoundtrack.Info) -> some View {
        let target = VideoSoundtrack.songLength(forVideo: info.duration)
        VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
            HStack {
                Button(previewing ? "Pause" : "Play with Music") { togglePreview() }
                    .disabled(model.project.currentSnapshot == nil)
                .buttonStyle(.saudadeSecondary)
                Button("Restart") { restartPreview() }.buttonStyle(.saudadeSecondary)
            }

            SectionHead("Length").padding(.top, SaudadeSpace.s12)
            HStack {
                Text(lengthNote(info)).saudadeFont(.meta).foregroundStyle(Color.ink2)
                Spacer()
                Button("Match \(formatTimecode(target))") { model.setLength(target) }
                    .buttonStyle(.saudadeSecondary)
                    .disabled(abs(model.project.lengthSeconds - target) < 0.5)
                    .help("Sets the next song's length to fit the video")
            }

            SectionHead("Mix").padding(.top, SaudadeSpace.s12)
            ValueSlider(title: "Music", value: Binding(get: { Double(options.musicVolume) }, set: { options.musicVolume = Float($0) }),
                        range: 0...1, defaultValue: Double(VideoSoundtrack.Options().musicVolume))
            Toggle("Duck under video sound", isOn: $options.duckUnderOriginal)
                .checkboxToggleStyle()
                .saudadeFont(.body)
                .disabled(!info.hasAudio)
            Picker("Fade out", selection: $options.fadeOut) {
                ForEach([0.0, 1, 2, 4], id: \.self) { Text($0 == 0 ? "None" : "\(Int($0)) s").tag($0) }
            }
        }
    }

    private func lengthNote(_ info: VideoSoundtrack.Info) -> String {
        let song = model.duration
        if song < info.duration - 0.5 {
            return L("Song \(formatTimecode(song)) · repeats")
        } else if song > info.duration + 0.5 {
            return L("Song \(formatTimecode(song)) · cut at end")
        }
        return L("Song \(formatTimecode(song)) · fits")
    }

    @ViewBuilder private var footer: some View {
        switch stage {
        case .idle:
            Button("Export Video") { Task { await export() } }
                .buttonStyle(.saudadePrimary)
                .disabled(videoURL == nil || model.project.currentSnapshot == nil)
                .accessibilityIdentifier("video-export")
        case .working:
            HStack { ProgressView().controlSize(.small); Text("Mixing…").saudadeFont(.body).foregroundStyle(Color.ink2) }
        case .done(let url):
            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                Label("Exported \(url.lastPathComponent)", systemImage: "checkmark.circle.fill")
                    .saudadeFont(.body).foregroundStyle(Color.statusReady)
                #if os(macOS)
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }.buttonStyle(.saudadeSecondary)
                #else
                ShareLink("Share…", item: url)
                #endif
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                Text("Export failed. \(message)").saudadeFont(.body).foregroundStyle(Color.statusFailure)
                Button("Try Again") { stage = .idle }.buttonStyle(.saudadeSecondary)
            }
        }
    }

    // MARK: Actions

    private func load(_ url: URL) async {
        stopPreview()
        if videoURL != url { videoURL?.stopAccessingSecurityScopedResource() }
        _ = url.startAccessingSecurityScopedResource()
        do {
            let loaded = try await VideoSoundtrack.info(for: url)
            videoURL = url
            info = loaded
            player = AVPlayer(url: url)
            player?.isMuted = TestRun.isMuted
            stage = .idle
        } catch {
            stage = .failed(error.localizedDescription)
        }
    }

    private func togglePreview() {
        guard let player else { return }
        if previewing { stopPreview(); return }
        model.seek(to: min(player.currentTime().seconds, model.duration))
        model.play()
        player.play()
        previewing = true
    }

    private func restartPreview() {
        player?.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        model.seek(to: 0)
    }

    private func stopPreview() {
        guard previewing else { return }
        player?.pause()
        model.pause()
        previewing = false
    }

    private func export() async {
        guard let videoURL else { return }
        stopPreview()
        guard let destination = chooseDestination(for: videoURL) else { return }
        stage = .working
        let music = FileManager.default.temporaryDirectory.appendingPathComponent("music-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: music) }
        do {
            try model.renderMusicForVideo(to: music)
            try await VideoSoundtrack.export(video: videoURL, music: music, to: destination, options: options)
            stage = .done(destination)
        } catch {
            stage = .failed(error.localizedDescription)
        }
    }

    private func chooseDestination(for video: URL) -> URL? {
        let base = video.deletingPathExtension().lastPathComponent + " with music"
        #if os(macOS)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = base
        return panel.runModal() == .OK ? panel.url : nil
        #else
        return FileManager.default.temporaryDirectory.appendingPathComponent(base).appendingPathExtension("mp4")
        #endif
    }
}
