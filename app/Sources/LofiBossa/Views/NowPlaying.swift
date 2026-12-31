import MediaPlayer
import SwiftUI

/// What the lock screen, Control Center, the media keys and headphone buttons show and control:
/// the song or the Radio that is sounding or, with everything paused, the one that sounded last.
/// The app has one, owned by `AppSession`, so the buttons never act on something else.
@MainActor
final class NowPlaying {
    enum Source: Equatable { case radio, song(Project.ID) }

    private weak var session: AppSession?
    /// nil until something plays, and again once it is gone (the Radio off, the song deleted).
    private(set) var source: Source?
    private var targets: [(MPRemoteCommand, Any)] = []
    /// What the cached artwork shows.
    private var artworkKey: String?
    private var artwork: MPMediaItemArtwork?
    /// Counts the calls of `follow`: only the latest one's changes matter.
    private var following = 0

    init(session: AppSession) {
        self.session = session
        follow()
    }

    // MARK: Following what plays

    /// Shows what is so now and keeps following it. Called again when the Radio is made.
    func follow() {
        following += 1
        let this = following
        withObservationTracking { update() } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.following == this else { return }
                self.follow()
            }
        }
    }

    /// The buttons ask this first: a press may come right after a change.
    private func currentSource() -> Source? {
        guard let session else { return nil }
        let radio = session.radioIfCreated
        let radioState = radio?.state ?? .idle   // (read in every case, to be told when it changes)
        let songs = [session.activeModel, session.backgroundModel].compactMap { $0 }
        if let playing = songs.filter(\.isPlaying).first {
            source = .song(playing.project.id)
        } else if radioState != .idle, radioState != .paused {
            source = .radio
        } else if source == .radio, radioState == .idle {
            source = nil
        }
        if case .song(let id) = source, song(id) == nil { source = nil }
        return source
    }

    /// The song as it is now: its live copy, else the library's. nil once deleted.
    private func song(_ id: Project.ID) -> Project? {
        guard let kept = session?.store.projects.first(where: { $0.id == id }), kept.deletedAt == nil else { return nil }
        return session?.liveModel(for: id)?.project ?? kept
    }

    private func update() {
        switch currentSource() {
        case .radio?:
            guard let station = session?.radioIfCreated else { return }
            show(radioInfo(station), isPlaying: station.state != .paused, hasNext: station.canSkip || station.isNextComing)
        case .song(let id)?:
            guard let project = song(id) else { return }
            let isPlaying = session?.liveModel(for: id)?.isPlaying == true
            show(songInfo(project), isPlaying: isPlaying, hasNext: false)
        case nil:
            guard !targets.isEmpty else { return }
            let center = MPNowPlayingInfoCenter.default()
            center.nowPlayingInfo = nil
            #if os(macOS)
            center.playbackState = .stopped
            #endif
            removeCommands()
        }
    }

    private func show(_ info: [String: Any], isPlaying: Bool, hasNext: Bool) {
        addCommands()
        MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled = hasNext
        var info = info
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = info
        #if os(macOS)
        center.playbackState = isPlaying ? .playing : .paused
        #endif
    }

    private func radioInfo(_ station: RadioStation) -> [String: Any] {
        let style = station.shownStyle, mood = station.settings.mood.name, song = station.shownSong
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: station.shownTitle ?? L("Tuning in…"),
            MPMediaItemPropertyArtist: L("\(SaudadeBrand.name) Radio"),
            MPMediaItemPropertyAlbumTitle: "\(mood) · \(style.title)",
            MPNowPlayingInfoPropertyIsLiveStream: true,
        ]
        info[MPMediaItemPropertyArtwork] = artwork("\(style.rawValue)-\(song.map { String($0.artVariant) } ?? mood)") {
            RadioSleeve(style: style, song: song, mood: mood)
        }
        return info
    }

    private func songInfo(_ project: Project) -> [String: Any] {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: project.name,
            MPMediaItemPropertyArtist: SaudadeBrand.name,
            MPMediaItemPropertyAlbumTitle: project.style.title,
        ]
        let look = project.pictureFile ?? project.mood ?? project.currentVersionID.map { "\($0)" } ?? ""
        info[MPMediaItemPropertyArtwork] = artwork("\(project.id)-\(project.style.rawValue)-\(look)") { [store = session?.store] in
            ProjectSleeve(project: project).environment(store)
        }
        return info
    }

    // MARK: Commands

    private func addCommands() {
        guard targets.isEmpty else { return }
        let commands = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor (NowPlaying) -> Void) {
            command.isEnabled = true
            let target = command.addTarget { [weak self] _ in
                MainActor.assumeIsolated { if let self { action(self) } }
                return .success
            }
            targets.append((command, target))
        }
        on(commands.playCommand) { $0.play() }
        on(commands.pauseCommand) { $0.pause() }
        on(commands.togglePlayPauseCommand) { $0.togglePlay() }
        on(commands.nextTrackCommand) { $0.next() }
    }

    private func removeCommands() {
        for (command, target) in targets {
            command.removeTarget(target)
            command.isEnabled = false
        }
        targets = []
    }

    /// Plays the way the app's own buttons do (what else is playing stops).
    func play() {
        switch currentSource() {
        case .radio?: session?.playRadio()
        case .song(let id)?:
            guard let session, let project = song(id), session.liveModel(for: id)?.isPlaying != true else { return }
            if let model = session.activeModel, model.project.id == id {
                model.play()
            } else {
                session.togglePlayInBackground(project)
            }
        case nil: break
        }
    }

    func pause() {
        switch currentSource() {
        case .radio?: session?.radioIfCreated?.pause()
        case .song(let id)?: session?.liveModel(for: id)?.pause()
        case nil: break
        }
    }

    func togglePlay() {
        let isPlaying = switch currentSource() {
        case .radio?: session?.radioIfCreated?.state != .paused
        case .song(let id)?: session?.liveModel(for: id)?.isPlaying == true
        case nil: false
        }
        isPlaying ? pause() : play()
    }

    func next() {
        guard currentSource() == .radio, let station = session?.radioIfCreated else { return }
        Task { await station.skip() }
    }

    // MARK: Artwork

    private func artwork(_ key: String, @ViewBuilder of view: () -> some View) -> MPMediaItemArtwork? {
        if key == artworkKey, let artwork { return artwork }
        let renderer = ImageRenderer(content: view().frame(width: 600, height: 600))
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
