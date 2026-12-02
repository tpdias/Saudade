import MediaPlayer
import SwiftUI

/// The Radio on the lock screen, in Control Center and on the Mac's media keys: the song's
/// title, mood and style art, and play / pause / next. Shown while the station is on, cleared
/// when it turns off. Owned by `AppSession` next to the station.
@MainActor
final class RadioNowPlaying {
    private let station: RadioStation
    private let play: () -> Void
    private var targets: [(MPRemoteCommand, Any)] = []
    /// What the cached artwork shows: the style, and the song (none while tuning in).
    private var artworkKey: String?
    private var artwork: MPMediaItemArtwork?

    /// `play` starts or resumes the Radio the way the app's own button does (stopping a project).
    init(station: RadioStation, play: @escaping () -> Void) {
        self.station = station
        self.play = play
        observe()
    }

    // MARK: Following the station

    private func observe() {
        withObservationTracking {
            _ = station.state
            _ = station.currentSong?.id
            _ = station.settings.style
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.update()
                self?.observe()
            }
        }
    }

    private func update() {
        let center = MPNowPlayingInfoCenter.default()
        guard station.isOn else {
            center.nowPlayingInfo = nil
            #if os(macOS)
            center.playbackState = .stopped
            #endif
            removeCommands()
            return
        }
        addCommands()
        let style = station.currentSong?.style ?? station.settings.style
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: station.currentSong?.title ?? L("Tuning in…"),
            MPMediaItemPropertyArtist: L("\(SaudadeBrand.name) Radio"),
            MPMediaItemPropertyAlbumTitle: "\(station.settings.mood.name) · \(style.title)",
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: station.state == .paused ? 0.0 : 1.0,
        ]
        if let art = artwork(for: style, song: station.currentSong) { info[MPMediaItemPropertyArtwork] = art }
        center.nowPlayingInfo = info
        #if os(macOS)
        center.playbackState = station.state == .paused ? .paused : .playing
        #endif
    }

    // MARK: Commands

    private func addCommands() {
        guard targets.isEmpty else { return }
        let commands = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor (RadioNowPlaying) -> Void) {
            command.isEnabled = true
            let target = command.addTarget { [weak self] _ in
                MainActor.assumeIsolated { if let self { action(self) } }
                return .success
            }
            targets.append((command, target))
        }
        on(commands.playCommand) { $0.play() }
        on(commands.pauseCommand) { $0.station.pause() }
        on(commands.togglePlayPauseCommand) { me in
            me.station.state == .paused ? me.play() : me.station.pause()
        }
        on(commands.nextTrackCommand) { me in Task { await me.station.skip() } }
    }

    private func removeCommands() {
        for (command, target) in targets {
            command.removeTarget(target)
            command.isEnabled = false
        }
        targets = []
    }

    // MARK: Artwork

    private func artwork(for style: MusicStyle, song: RadioSong?) -> MPMediaItemArtwork? {
        let key = "\(style.rawValue)-\(song.map { String($0.artVariant) } ?? "disc")"
        if key == artworkKey, let artwork { return artwork }
        let renderer = ImageRenderer(content: RadioSleeve(style: style, song: song).frame(width: 600, height: 600))
        renderer.scale = 1
        #if os(iOS)
        guard let image = renderer.uiImage else { return nil }
        #else
        guard let image = renderer.nsImage else { return nil }
        #endif
        let art = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        artworkKey = key
        artwork = art
        return art
    }
}
