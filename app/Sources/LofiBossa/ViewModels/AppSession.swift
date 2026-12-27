import Foundation
import Observation
import SwiftUI

/// App-wide state that sits above the layout switch (`AdaptiveRootView`), so changing layout
/// (rotating, resizing an iPad window, entering Split View, unfolding an iPhone Duo) never
/// recreates the generator or the open project: playback, selection and any generation in
/// progress carry across (docs/design/HANDOFF.md §2.3).
///
/// Every layout reads it with `@Environment(AppSession.self)`: `selection` says what is shown
/// (library, trash, or a project) and `activeModel` is the open project's view model.
@MainActor @Observable
final class AppSession {
    let store: ProjectStore
    /// One GeneratorClient for the app's lifetime (on the Mac it owns the one generator process).
    let generator: any GeneratorClient
    var selection: SidebarSelection = .allProjects {
        didSet { if selection != oldValue { syncActiveModel() } }
    }
    private(set) var activeModel: ProjectViewModel?

    /// The endless Radio, made the first time something asks for it (so a session that never
    /// opens it never builds its audio engines). It shares the app's one generator.
    var radio: RadioStation {
        if let radioStorage { return radioStorage }
        // The demo's ratings (`--radio-history`) are not saved over the listener's own.
        let keepsTaste = !CommandLine.arguments.contains("--radio-history")
        // Songs are named by the on-device model, except with the fake generator (UI tests).
        let namer: (any RadioSongNaming)? = CommandLine.arguments.contains("--fake-generator") ? nil : OnDeviceSongNamer()
        let station = RadioStation(generator: generator, settings: .saved(), tasteDefaults: keepsTaste ? .standard : nil,
                                   namer: namer, demo: { DemoSongs.song(for: $0) })
        adopt(station)
        return station
    }
    /// The Radio if it exists, without making it.
    var radioIfCreated: RadioStation? { radioStorage }
    @ObservationIgnored private var radioStorage: RadioStation?
    /// The lock screen, Control Center, media keys and headphone buttons.
    @ObservationIgnored private(set) var nowPlaying: NowPlaying!

    func openRadio() { selection = .radio }

    /// Start Radio (first launch): opens its page and plays.
    func startRadio() {
        openRadio()
        playRadio()
    }

    /// Starts (or resumes) the Radio. The open project stops first: one thing plays at a time.
    func playRadio() {
        activeModel?.pause()
        stopBackground()
        let station = radio
        if station.state == .paused { station.resume() } else { station.start() }
        Explore.shared.tick(.radio)
    }

    func toggleRadio() {
        switch radio.state {
        case .idle, .paused: playRadio()
        case .playing, .fallingBehind, .tuningIn: radio.pause()
        }
    }

    private func adopt(_ station: RadioStation) {
        radioStorage = station
        station.onSongGrew = { [weak self] in self?.radioSongGrew($0) ?? false }
        nowPlaying.follow()
    }

    // MARK: Radio songs kept as projects

    /// Keeps a Radio song as a project and returns it: `song` (one from Recently played), or
    /// the song playing now. It takes the mood it was written in. One still being written gets the
    /// rest as it comes. A song saved before is the same project again, back from Recently Deleted
    /// if it was there; only one removed for good is saved anew.
    @discardableResult
    func saveRadioSong(_ song: RadioSong? = nil) -> Project? {
        guard let station = radioIfCreated, let song = song.map(station.latest) ?? station.songToSave else { return nil }
        if let id = savedRadioSongs[song.id], stored(id) != nil {
            restore(id)
            return stored(id)
        }
        let background = station.settings.background
        let project = store.save(song, mood: song.mood ?? station.settings.mood, background: background)
        savedRadioSongs[song.id] = project.id
        growingRadioSongs = growingRadioSongs.filter { station.isWriting($0.key) }
        if station.keepWriting(song.id) { growingRadioSongs[song.id] = GrowingRadioSong(project: project, background: background) }
        return project
    }

    /// The Radio songs saved this session (song id → project).
    private(set) var savedRadioSongs: [Int: Project.ID] = [:]
    @ObservationIgnored private var growingRadioSongs: [Int: GrowingRadioSong] = [:]

    /// The project a Radio song was saved as, if it is in the library: its button says Open.
    func savedProject(ofRadioSong id: Int) -> Project? {
        savedRadioSongs[id].flatMap(stored).flatMap { $0.deletedAt == nil ? $0 : nil }
    }

    /// More of a saved song was written. It goes into the song's live copy if it has one (which
    /// saves it), else into the library's. Changed, being changed or deleted: it gets no more.
    private func radioSongGrew(_ song: RadioSong) -> Bool {
        guard var growing = growingRadioSongs.removeValue(forKey: song.id), let kept = stored(growing.project.id) else { return false }
        let live = liveModel(for: kept.id)
        guard live?.isChangingNotes != true, let longer = growing.grown(live?.project ?? kept, to: song) else { return false }
        if let live { live.adoptLongerSong(longer) } else { store.update(longer) }
        growingRadioSongs[song.id] = growing
        return true
    }

    /// Tests pass their own `radio`, with a fake clock.
    init(store: ProjectStore, generator: (any GeneratorClient)? = nil, radio: RadioStation? = nil) {
        self.store = store
        self.generator = generator ?? Self.defaultGenerator()
        nowPlaying = NowPlaying(session: self)
        if let radio { adopt(radio) }
    }

    /// `--fake-generator` swaps the model for an instant fake on every platform, so UI tests and
    /// simulator checks need no Python and no model. Otherwise the app uses the model inside it
    /// (OnDeviceGeneratorClient) when the model files are present; the Mac falls back to
    /// launching its Python server, and iOS with `--local-generator` reaches a server already
    /// running on the Mac (from the Simulator).
    static func defaultGenerator() -> any GeneratorClient {
        let args = CommandLine.arguments
        if args.contains("--fake-generator") {
            let fake = FakeGeneratorClient()
            // `--fake-delay SECONDS` makes the fake take time, to look at the generating state.
            if let i = args.firstIndex(of: "--fake-delay"), args.count > i + 1, let s = Double(args[i + 1]) {
                fake.delay = .milliseconds(Int(s * 1000))
            }
            return fake
        }
        // The model inside the app when its files are there (bundled, or `--model-dir`);
        // `--server-generator` (Mac) / `--local-generator` (iOS Simulator) use the Python server.
        #if os(macOS)
        if args.contains("--server-generator") || !ModelFiles.isAvailable { return LocalGeneratorClient() }
        return OnDeviceGeneratorClient()
        #else
        return args.contains("--local-generator") ? LocalGeneratorClient() : OnDeviceGeneratorClient()
        #endif
    }

    func open(_ project: Project) { selection = .project(project.id) }

    /// Opens a song with the export sheet up (Export… in the library).
    func export(_ project: Project) {
        open(project)
        if activeModel?.project.hasGenerated == true { activeModel?.opensExport = true }
    }

    /// Shows the New Project flow (style, then the song's settings) as a sheet on every layout.
    var isCreatingProject = false

    func newProject() { isCreatingProject = true }

    /// The shortcuts that write music: ⌘↩, ⇧⌘↩ and ⌘R.
    enum WritingCommand: CaseIterable { case newTake, extend, rewriteTrack }

    /// Does one of them on the open song, but never under the tutorial.
    func write(_ command: WritingCommand) {
        guard onboarding.allowsWriting else { return }
        switch command {
        case .newTake: activeModel?.generate()
        case .extend: activeModel?.extend()
        case .rewriteTrack: activeModel?.rewriteSelectedTrack()
        }
    }

    /// Makes the project the flow described and opens it; `generate` also starts its first take
    /// when the generator is ready (otherwise the project opens empty, ready for Generate).
    func createProject(from draft: ProjectDraft, generate: Bool) {
        let project = store.create(from: draft)
        isCreatingProject = false
        selection = .project(project.id)
        syncActiveModel()
        if generate, generator.currentStatus.acceptsJobs { activeModel?.generate() }
    }

    /// The first-launch tutorial (and the song it writes in the background).
    let onboarding = Onboarding()

    /// Help ▸ Replay the Tutorial. Not over a New Song sheet being filled in: its choices would be lost.
    var canReplayTutorial: Bool { !isCreatingProject || onboarding.isRunning }
    func replayTutorial() { if canReplayTutorial { onboarding.replay(self) } }

    /// Opens a project whose view model already exists (the tutorial's song, which may still be
    /// writing): it becomes the active model as it is, so nothing restarts.
    func adopt(_ model: ProjectViewModel) {
        if activeModel !== model {
            activeModel?.teardown()
            activeModel = model
        }
        selection = .project(model.project.id)
    }

    /// A song that was playing when the user went somewhere else (another song, the library, the
    /// Radio's page): it keeps playing and the mini player controls it. Starting anything else
    /// stops it.
    private(set) var backgroundModel: ProjectViewModel?

    enum MiniPlayerContent { case song(ProjectViewModel), radio(RadioStation) }

    /// What the mini player controls: the song playing in the background, else the Radio while it
    /// is on and its page isn't showing. Never both.
    var miniPlayer: MiniPlayerContent? {
        if let backgroundModel { return .song(backgroundModel) }
        if selection != .radio, let station = radioIfCreated, station.isOn { return .radio(station) }
        return nil
    }

    /// One take is written at a time; the rest wait in this line.
    let generationQueue = GenerationQueue()
    /// Songs the user left while they were being written (or waiting to be): they carry on, and
    /// coming back finds the same progress instead of a fresh, idle view model.
    private var writingModels: [Project.ID: ProjectViewModel] = [:]

    /// The live view model of a song, if it has one (open, playing in the background, or writing).
    func liveModel(for id: Project.ID) -> ProjectViewModel? {
        if activeModel?.project.id == id { return activeModel }
        if backgroundModel?.project.id == id { return backgroundModel }
        return writingModels[id]
    }

    /// "Writing…" or "#2 in line" for a song's card or row, wherever the song is; nil otherwise.
    func writingState(of id: Project.ID) -> ProjectViewModel.WritingState? { liveModel(for: id)?.writingState }

    /// Plays a song from the library without opening it: it becomes the background song, so the
    /// mini player controls it. Pressing it again while it plays pauses it.
    func togglePlayInBackground(_ project: Project) {
        if let model = liveModel(for: project.id), model.isPlaying {
            model.pause()
            return
        }
        guard project.currentSnapshot != nil else { open(project); return }
        let model: ProjectViewModel
        if let live = liveModel(for: project.id), live !== activeModel {
            model = live
        } else {
            model = makeModel(for: project)
        }
        if backgroundModel !== model {
            stopBackground()
            writingModels[project.id] = nil
            backgroundModel = model
        }
        model.play()
    }

    /// Whether this song is the one playing in the background.
    func isPlayingInBackground(_ id: Project.ID) -> Bool {
        backgroundModel?.project.id == id && backgroundModel?.isPlaying == true
    }

    /// Pauses everything that can be heard: the open song, the one in the mini player, songs still
    /// being written, and the Radio. For a call, or headphones coming out.
    func pauseAll() {
        activeModel?.pause()
        backgroundModel?.pause()
        writingModels.values.forEach { $0.pause() }
        radioIfCreated?.pause()
        onboarding.openingSound.cut()
        onboarding.pad?.pause()
    }

    /// Whether a song or the Radio can be heard.
    var isAnythingPlaying: Bool {
        if activeModel?.isPlaying == true || backgroundModel?.isPlaying == true { return true }
        guard let station = radioIfCreated else { return false }
        return station.state != .idle && station.state != .paused
    }

    /// Stops and drops the song playing in the background (the mini player's close button, or
    /// something else starting to play).
    func stopBackground() {
        guard let model = backgroundModel else { return }
        backgroundModel = nil
        model.pause()
        if model.isGeneratorBusy || model.hasFailed {
            // A take still being written finishes and saves; a failed one shows when it is opened.
            writingModels[model.project.id] = model
        } else {
            model.teardown()
        }
    }

    // MARK: The library's changes to a song

    // Rename, move, delete and restore go through here, not straight to the store: a song that is
    // open, playing in the mini player, or still being written has its own copy, which has to change too.

    func rename(_ id: Project.ID, to name: String) {
        guard let project = stored(id) else { return }
        store.rename(project, to: name)
        updateLiveModel(id)
    }

    /// Puts a song in a folder (nil: back at the top).
    func move(_ id: Project.ID, to folder: Folder.ID?) {
        store.move(id, to: folder)
        updateLiveModel(id)
    }

    /// Deletes a folder; the songs in it move up to its parent.
    func deleteFolder(_ id: Folder.ID) {
        let songs = store.projects.filter { $0.folderID == id }.map(\.id)
        store.deleteFolder(id)
        songs.forEach(updateLiveModel)
        if selection == .folder(id) { selection = .allProjects }
    }

    /// Moves a song to Recently Deleted and offers Undo. It stops playing, and a take being
    /// written or waiting in line is cancelled.
    func delete(_ id: Project.ID) {
        guard stored(id) != nil else { return }
        growingRadioSongs = growingRadioSongs.filter { $0.value.project.id != id }   // Undo brings it back as it is now
        if let model = liveModel(for: id) {
            // Before the song goes to the trash: an open piano roll's edits are saved with it.
            model.discard()
            if activeModel === model { activeModel = nil }
            if backgroundModel === model { backgroundModel = nil }
            writingModels[id] = nil
        }
        if let project = stored(id) { store.moveToTrash(project) }
        if selection == .project(id) { selection = .allProjects }
        toast = Toast(L("Moved to Recently Deleted"),
                      action: .init("Undo", identifier: "toast-undo") { [weak self] in self?.restore(id) })
    }

    /// Brings a song back from Recently Deleted, as it was.
    func restore(_ id: Project.ID) {
        guard let project = stored(id), project.deletedAt != nil else { return }
        store.restoreFromTrash(project)
        updateLiveModel(id)
    }

    private func stored(_ id: Project.ID) -> Project? { store.projects.first { $0.id == id } }

    private func updateLiveModel(_ id: Project.ID) {
        guard let project = stored(id) else { return }
        liveModel(for: id)?.adoptLibraryChanges(from: project)
    }

    // MARK: Notices

    /// The message at the bottom of the window, on every layout.
    var toast: Toast? {
        didSet { if toast == nil, !waitingToasts.isEmpty { toast = waitingToasts.removeFirst().toast } }
    }
    /// Messages nobody asked for wait for the one showing, so they never take its Undo away.
    /// Opening the song one is about makes it old news.
    @ObservationIgnored private var waitingToasts: [(song: Project.ID?, toast: Toast)] = []

    /// A song left while it was being written is done: it says so instead of starting to play.
    private func wasWritten(_ model: ProjectViewModel) {
        guard activeModel !== model else { return }
        let id = model.project.id
        writingModels[id] = nil   // it is all saved: opening it starts from the library's copy
        announce(L("“\(model.project.name)” is ready"), about: id)
    }

    /// A song left while it was being written couldn't be. Its view model stays, so opening it
    /// shows what happened, with Try Again.
    private func writeFailed(_ model: ProjectViewModel) {
        guard activeModel !== model, store.active.contains(where: { $0.id == model.project.id }) else { return }
        announce(L("“\(model.project.name)” couldn't be finished"), about: model.project.id, isFailure: true)
    }

    /// Says something about a song that isn't in front, with Open.
    private func announce(_ message: String, about id: Project.ID, isFailure: Bool = false) {
        let notice = Toast(message, action: .init("Open", identifier: "toast-open") { [weak self] in
            guard let self, store.active.contains(where: { $0.id == id }) else { return }
            selection = .project(id)
        }, duration: 8, isFailure: isFailure)
        // Open would take the song the tutorial is about away from under it.
        if onboarding.isRunning { heldNotices.append((id, notice)) } else { showWhenFree(notice, about: id) }
    }
    @ObservationIgnored private var heldNotices: [(song: Project.ID, toast: Toast)] = []
    /// The tutorial is over: what it held back is said now.
    func releaseNotices() {
        let held = heldNotices
        heldNotices = []
        held.forEach { showWhenFree($0.toast, about: $0.song) }
    }

    /// Shows a message nobody asked for: now, or after the one showing. `song` is the one it is about.
    func showWhenFree(_ message: Toast, about song: Project.ID? = nil) {
        if toast == nil { toast = message } else { waitingToasts.append((song, message)) }
    }

    /// The app is quitting or leaving the foreground: everything goes to disk now, with the open
    /// piano roll's edits as a version of their own. The roll stays open, for when the app returns.
    func saveEverything() {
        activeModel?.commitEditingSession()
        store.flushPendingSaves()
    }

    /// A model leaving the screen: one that is playing carries on in the background, the rest
    /// are torn down. Its piano roll closes, so its edits become a version.
    private func park(_ model: ProjectViewModel?) {
        guard let model else { return }
        if model.isPianoRollOpen { model.closeEditor() }
        if model.isPlaying {
            if backgroundModel !== model { stopBackground() }
            backgroundModel = model
        } else if model.isGeneratorBusy {
            writingModels[model.project.id] = model   // keeps writing (or waiting its turn) while the user is elsewhere
        } else {
            model.teardown()
            store.removeIfUntouched(model.project.id)   // opened and left without a note: nothing to keep
        }
    }

    private func makeModel(for project: Project) -> ProjectViewModel {
        let model = ProjectViewModel(project: project, store: store, generator: generator)
        model.queue = generationQueue
        model.isTutorialOn = { [weak self] in self?.onboarding.isRunning ?? false }
        model.onWillPlay = { [weak self, weak model] in
            self?.radioIfCreated?.pause()
            if let self, self.backgroundModel !== model { self.stopBackground() }
        }
        model.place = { [weak self, weak model] in
            guard let self, let model else { return .away }
            return activeModel === model ? .front : backgroundModel === model ? .miniPlayer : .away
        }
        model.onWritten = { [weak self, weak model] in
            if let model { self?.wasWritten(model) }
        }
        model.onWriteFailed = { [weak self, weak model] in
            if let model { self?.writeFailed(model) }
        }
        return model
    }

    /// Keeps `activeModel` matching `selection`: creates the view model when a project opens and
    /// parks or tears the old one down when it closes.
    func syncActiveModel() {
        if selection == .radio {   // the Radio is about to take over
            activeModel?.pause()
            stopBackground()
        }
        guard case .project(let id) = selection,
              let project = store.projects.first(where: { $0.id == id }) else {
            park(activeModel)
            activeModel = nil
            return
        }
        waitingToasts.removeAll { $0.song == id }
        if activeModel?.project.id != id {
            park(activeModel)
            // (One whose write failed stays, so coming back shows what happened and Try Again.)
            writingModels = writingModels.filter { $0.value.isGeneratorBusy || $0.value.hasFailed }
            if let model = writingModels.removeValue(forKey: id) {
                activeModel = model   // still writing: the same progress, not a new view model
            } else if let model = backgroundModel, model.project.id == id {
                backgroundModel = nil   // back to the song that was playing: it carries on, now in front
                activeModel = model
            } else {
                activeModel = makeModel(for: project)
                activeModel?.chat.leaveNote()
            }
        }
    }
}
