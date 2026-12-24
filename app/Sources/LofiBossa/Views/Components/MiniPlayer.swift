import SwiftUI

/// The song that keeps playing after you leave it (another song, the library): a slim player
/// along the bottom of the window with its name, play/pause, a progress line and a close button.
/// Click the name to go back to the song. With no such song, the Radio while it is on and its page
/// isn't showing: its song, play/pause and Next. Otherwise nothing.
struct MiniPlayer: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        switch session.miniPlayer {
        case .song(let model)?:
            Bar(model: model, open: { session.open(model.project) }, close: session.stopBackground)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        case .radio(let station)?:
            RadioBar(station: station, toggle: session.toggleRadio, open: session.openRadio)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        case nil:
            EmptyView()
        }
    }

    /// The line under the Radio's song.
    static func status(of station: RadioStation) -> String {
        if station.state == .paused { return L("Paused · Radio") }
        if station.isNextComing { return L("Next song coming") }
        return station.state == .tuningIn ? L("Tuning in") : L("Playing · Radio")
    }

    /// The line under the song's name.
    static func status(isPlaying: Bool, style: MusicStyle) -> String {
        switch (isPlaying, style) {
        case (true, .lofi): L("Playing · Lo-Fi")
        case (true, .bossa): L("Playing · Bossa Nova")
        case (false, .lofi): L("Paused · Lo-Fi")
        case (false, .bossa): L("Paused · Bossa Nova")
        }
    }

    private struct Bar: View {
        let model: ProjectViewModel
        let open: () -> Void
        let close: () -> Void

        /// 44 pt buttons for a finger; the paddings give back what they add, so the glyphs and the
        /// bar's height stay where they were.
        private let touch = SaudadePlatform.current.isTouch

        private var progress: Double { model.duration > 0 ? min(max(model.position / model.duration, 0), 1) : 0 }

        var body: some View {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    Rectangle().fill(Color.stageLineStrong)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(model.project.style == .lofi ? Color.lofiGlow : Color.bossaGlow)
                                .frame(width: geo.size.width * progress)
                        }
                }
                .frame(height: 2)
                HStack(spacing: touch ? SaudadeSpace.s4 : SaudadeSpace.s12) {
                    Button(action: model.togglePlay) {
                        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                            .frame(width: touch ? SaudadeSize.Touch.hit : 28, height: touch ? SaudadeSize.Touch.hit : 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(model.isPlaying ? "Pause" : "Play")
                    .accessibilityIdentifier("mini-player-toggle")

                    Button(action: open) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(model.project.name)
                                .saudadeFont(.label)
                                .lineLimit(1)
                            Text(verbatim: MiniPlayer.status(isPlaying: model.isPlaying, style: model.project.style))
                                .saudadeFont(.meta)
                                .foregroundStyle(Color.stageInk2)
                        }
                        .frame(maxWidth: .infinity, minHeight: touch ? SaudadeSize.Touch.hit : nil, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Go back to this song")
                    .accessibilityIdentifier("mini-player-open")

                    Button(action: close) {
                        Image(systemName: "xmark")
                            .frame(width: touch ? SaudadeSize.Touch.hit : 24, height: touch ? SaudadeSize.Touch.hit : 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.stageInk2)
                    .accessibilityLabel("Stop and close")
                    .accessibilityIdentifier("mini-player-close")
                }
                .foregroundStyle(Color.stageInk)
                .padding(.leading, SaudadeSpace.contentInset - (touch ? 8 : 0))
                .padding(.trailing, SaudadeSpace.contentInset - (touch ? 10 : 0))
                .padding(.vertical, touch ? SaudadeSpace.s4 : SaudadeSpace.s8)
                .background(Color.stage)
            }
            .environment(\.colorScheme, .dark)
        }
    }

    private struct RadioBar: View {
        let station: RadioStation
        let toggle: () -> Void
        let open: () -> Void

        private let touch = SaudadePlatform.current.isTouch

        var body: some View {
            let isPlaying = station.state != .paused
            VStack(spacing: 0) {
                Rectangle().fill(station.shownStyle == .lofi ? Color.lofiGlow : Color.bossaGlow).frame(height: 2)
                HStack(spacing: touch ? SaudadeSpace.s4 : SaudadeSpace.s12) {
                    Button(action: toggle) {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .frame(width: touch ? SaudadeSize.Touch.hit : 28, height: touch ? SaudadeSize.Touch.hit : 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isPlaying ? L("Pause Radio") : L("Play Radio"))
                    .accessibilityIdentifier("mini-radio-toggle")

                    Button(action: open) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(station.shownTitle ?? L("Radio"))
                                .saudadeFont(.label)
                                .lineLimit(1)
                            Text(verbatim: MiniPlayer.status(of: station))
                                .saudadeFont(.meta)
                                .foregroundStyle(Color.stageInk2)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: touch ? SaudadeSize.Touch.hit : nil, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Go back to the Radio")
                    .accessibilityHint("Goes back to the Radio")
                    .accessibilityIdentifier("mini-radio-open")

                    Button { Task { await station.skip() } } label: {
                        Group {
                            if station.isNextComing {
                                ProgressView().controlSize(.small).tint(Color.stageInk2)
                            } else {
                                Image(systemName: "forward.end")
                            }
                        }
                        .frame(width: touch ? SaudadeSize.Touch.hit : 28, height: touch ? SaudadeSize.Touch.hit : 28)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!station.canSkip)
                    .opacity(station.canSkip || station.isNextComing ? 1 : 0.45)
                    .help("Next song")
                    .accessibilityLabel("Next")
                    .accessibilityValue(station.isNextComing ? L("Next song coming") : "")
                    .accessibilityIdentifier("mini-radio-next")
                }
                .foregroundStyle(Color.stageInk)
                .padding(.leading, SaudadeSpace.contentInset - (touch ? 8 : 0))
                .padding(.trailing, SaudadeSpace.contentInset - (touch ? 10 : 0))
                .padding(.vertical, touch ? SaudadeSpace.s4 : SaudadeSpace.s8)
                .background(Color.stage)
            }
            .environment(\.colorScheme, .dark)
        }
    }
}
