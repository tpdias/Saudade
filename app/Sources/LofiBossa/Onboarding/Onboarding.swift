import Foundation
import Observation

/// The first-launch tutorial: it walks the user through making a song on the real screens
/// (press +, see that a song can start from a picture or words, pick a mood, name it, what each settings section does, press Generate) while the
/// app has been writing that very song all along, so it is almost ready when they press
/// Generate.
///
/// Only on the first launch (no projects and the tutorial never finished or skipped);
/// `--onboarding` forces it and `--onboarding-step N` jumps to a step (screenshots). Later
/// launches start as before: the models load, no song is written.
///
/// The hidden song is a `ProjectViewModel` for a project that is not in the store yet, so its
/// `generate()` is the app's normal first take; at Generate the project goes into the store
/// with the name the user typed and the same view model is opened, generation and all.
@MainActor @Observable
final class Onboarding {
    enum Step: Int, CaseIterable, Comparable {
        case welcome = 1, newSong, picture, mood, name, settings, generate, done
        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    /// The sections step 5 walks through, in order.
    enum SettingsPart: Int, CaseIterable { case song, feel, keyAndTempo, sound }

    static let doneKey = "lfb.onboarding.done"
    static let stepCount = Step.allCases.count
    /// The mood the tutorial's song is written in.
    static let mood = ScenePreset.all.first { $0.name == "Rainy study" }!
    /// Short, so it is ready (or nearly) by the time the user presses Generate.
    static let songLength: Double = 30

    /// nil while the tutorial is not showing.
    private(set) var step: Step?
    private(set) var settingsPart: SettingsPart = .song
    /// What the tutorial's New Song flow starts from (the mood applied, the short length).
    private(set) var draft: ProjectDraft
    /// The name typed in the tutorial's New Song flow (kept current by the flow).
    @ObservationIgnored var name: String = Onboarding.mood.name
    /// The song being written in the background.
    private(set) var firstSong: ProjectViewModel?

    var isRunning: Bool { step != nil }
    /// While the New Song flow is under the tutorial, its settings are shown but locked, so the
    /// song written in the background still matches them.
    var locksSettings: Bool { if let step { step >= .picture && step <= .generate } else { false } }

    @ObservationIgnored private weak var session: AppSession?
    @ObservationIgnored private var writer: Task<Void, Never>?
    @ObservationIgnored private var player: Task<Void, Never>?

    init() {
        var draft = ProjectDraft()
        draft.apply(Self.mood)
        draft.length = Self.songLength
        draft.name = Self.mood.name
        self.draft = draft
    }

    static var isDone: Bool {
        get { UserDefaults.standard.bool(forKey: doneKey) }
        set { UserDefaults.standard.set(newValue, forKey: doneKey) }
    }

    // MARK: Start

    /// Starts the tutorial (and the hidden song) on a first launch. Called once, right after
    /// the library loads.
    func startIfFirstLaunch(_ session: AppSession) {
        guard step == nil else { return }
        let args = CommandLine.arguments
        let forced = args.contains("--onboarding") || args.contains("--onboarding-step")
        // Not over something already open (`--demo`, `--radio`), only on the empty library.
        let onLibrary = session.activeModel == nil && session.selection == .allProjects
        guard forced || (!Self.isDone && session.store.active.isEmpty && onLibrary) else { return }
        self.session = session
        step = .welcome
        startWritingTheSong()
        if let i = args.firstIndex(of: "--onboarding-step"), args.count > i + 1,
           let n = Int(args[i + 1]), let target = Step(rawValue: n) {
            jump(to: target)
        }
    }

    /// Credits & Settings ▸ Replay the Tutorial: the same tour on whatever library there is.
    func replay(_ session: AppSession) {
        guard step == nil else { return }
        self.session = session
        firstSong = nil
        name = Self.mood.name
        session.selection = .allProjects
        step = .welcome
        startWritingTheSong()
    }

    /// Writes the tutorial's song as soon as the model is ready, in a project that isn't saved
    /// yet.
    private func startWritingTheSong() {
        guard let session, firstSong == nil else { return }
        var project = Project(name: Self.mood.name)
        draft.apply(to: &project)
        let model = ProjectViewModel(project: project, store: session.store, generator: session.generator)
        model.onWillPlay = { [weak session] in session?.radioIfCreated?.pause() }
        firstSong = model
        // Holds the view model itself, so the song still starts if Generate was pressed (and
        // the project opened) before the model finished loading.
        writer = Task { [weak model] in
            // Same wait as the Radio: the model loads at launch (about 20 s the very first time).
            while !Task.isCancelled {
                switch session.generator.currentStatus {
                case .ready, .loadingModel:   // a job waits for the model being loaded
                    model?.generate()
                    return
                case .offline:
                    return   // Generate then makes the song the normal way
                case .starting:
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
        }
    }

    // MARK: Moving through the steps

    func next() {
        guard let step else { return }
        switch step {
        case .welcome: go(.newSong)
        case .newSong: session?.newProject()            // `newSongOpened()` moves on
        case .picture: go(.mood)
        case .mood: go(.name)                           // the flow picks the mood itself
        case .name: settingsPart = .song; go(.settings)
        case .settings:
            if let part = SettingsPart(rawValue: settingsPart.rawValue + 1) {
                settingsPart = part
            } else {
                go(.generate)
            }
        case .generate: generate(name: name)            // the callout's own Generate
        case .done: finish()
        }
    }

    /// The New Song flow opened (from + or the coach mark).
    func newSongOpened() { if step == .newSong { go(.picture) } }

    /// The mood was picked in the flow (also straight from the picture step).
    func moodPicked() { if step == .mood || step == .picture { go(.name) } }

    /// Generate in the tutorial's New Song flow: the song written in the background becomes the
    /// project, under the name the user typed, and opens (playing as soon as it is written).
    func generate(name: String) {
        guard let session else { return }
        session.isCreatingProject = false
        let stillComing = session.generator.currentStatus == .starting
        if let song = firstSong, stillComing || song.isGenerating || song.project.currentSnapshot != nil {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            song.rename(to: trimmed.isEmpty ? Self.mood.name : trimmed)
            session.store.insert(song.project)
            session.adopt(song)
            playWhenWritten(song)
            writer = nil   // the project owns the song now: let a pending start run
        } else {
            firstSong?.teardown()
            var draft = draft
            draft.name = name
            session.createProject(from: draft, generate: true)
            if let model = session.activeModel { playWhenWritten(model) }
        }
        firstSong = nil
        Self.isDone = true   // the song is made: a relaunch before Done starts as usual
        go(.done)
    }

    /// Plays the song once its first take is in (straight away if it already is).
    private func playWhenWritten(_ model: ProjectViewModel) {
        player?.cancel()
        player = Task { [weak model] in
            while !Task.isCancelled {
                guard let model else { return }
                if model.project.currentSnapshot != nil { model.play(); return }
                if case .failed = model.phase { return }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    /// Skip, at any step: the tutorial never shows again. A song already written is kept as a
    /// project; one still being written stops.
    func skip() {
        guard let session else { finish(); return }
        if step != nil, step! < .done, let song = firstSong {
            if song.project.currentSnapshot != nil {
                session.store.insert(song.project)
            } else {
                song.teardown()
            }
        }
        if session.isCreatingProject { session.isCreatingProject = false }
        finish()
    }

    func finish() {
        writer?.cancel()
        writer = nil
        firstSong = nil
        step = nil
        Self.isDone = true
    }

    private func go(_ next: Step) {
        step = next
    }

    /// `--onboarding-step N`: lands on that step with what it needs open.
    private func jump(to target: Step) {
        if target == .settings { settingsPart = .song }
        guard target >= .picture && target <= .generate else { step = target; return }
        // The sheet opens once the window is up (a sheet asked for before it exists never shows).
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.step = target
            self?.session?.newProject()
        }
    }
}
