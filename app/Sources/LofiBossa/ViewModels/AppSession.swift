import Foundation
import Observation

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
        let station = RadioStation(generator: generator, settings: .saved())
        radioStorage = station
        nowPlaying = RadioNowPlaying(station: station) { [weak self] in self?.playRadio() }
        return station
    }
    /// The Radio if it exists, without making it.
    var radioIfCreated: RadioStation? { radioStorage }
    @ObservationIgnored private var radioStorage: RadioStation?
    /// The lock screen / Control Center / media keys while the Radio is on.
    @ObservationIgnored private var nowPlaying: RadioNowPlaying?

    func openRadio() { selection = .radio }

    /// Starts (or resumes) the Radio. The open project stops first: one thing plays at a time.
    func playRadio() {
        activeModel?.pause()
        let station = radio
        if station.state == .paused { station.resume() } else { station.start() }
    }

    func toggleRadio() {
        switch radio.state {
        case .idle, .paused: playRadio()
        case .playing, .fallingBehind, .tuningIn: radio.pause()
        }
    }

    /// Keeps the Radio's current song as a project (its notes so far) and returns it.
    @discardableResult
    func saveRadioSong() -> Project? {
        guard let station = radioIfCreated, let song = station.songToSave else { return nil }
        return store.save(song, mood: station.settings.mood, background: station.settings.background)
    }

    init(store: ProjectStore, generator: (any GeneratorClient)? = nil) {
        self.store = store
        self.generator = generator ?? Self.defaultGenerator()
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

    /// Shows the New Project flow (style, then the song's settings) as a sheet on every layout.
    var isCreatingProject = false

    func newProject() { isCreatingProject = true }

    /// Makes the project the flow described and opens it; `generate` also starts its first take
    /// when the generator is ready (otherwise the project opens empty, ready for Generate).
    func createProject(from draft: ProjectDraft, generate: Bool) {
        let project = store.create(from: draft)
        isCreatingProject = false
        selection = .project(project.id)
        syncActiveModel()
        if generate, case .ready = generator.currentStatus { activeModel?.generate() }
    }

    /// The first-launch tutorial (and the song it writes in the background).
    let onboarding = Onboarding()

    /// Opens a project whose view model already exists (the tutorial's song, which may still be
    /// writing): it becomes the active model as it is, so nothing restarts.
    func adopt(_ model: ProjectViewModel) {
        if activeModel !== model {
            activeModel?.teardown()
            activeModel = model
        }
        selection = .project(model.project.id)
    }

    /// Keeps `activeModel` matching `selection`: creates the view model when a project opens and
    /// tears the old one down when it closes.
    func syncActiveModel() {
        if selection == .radio { activeModel?.pause() }   // the Radio is about to take over
        guard case .project(let id) = selection,
              let project = store.projects.first(where: { $0.id == id }) else {
            activeModel = nil   // as before on the Mac: no teardown when going back to the library
            return
        }
        if activeModel?.project.id != id {
            activeModel?.teardown()
            let model = ProjectViewModel(project: project, store: store, generator: generator)
            model.onWillPlay = { [weak self] in self?.radioIfCreated?.pause() }
            activeModel = model
        }
    }
}
