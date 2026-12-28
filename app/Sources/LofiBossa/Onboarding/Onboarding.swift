import Foundation
import Observation
import Accessibility

/// The first-launch tutorial: the making of the person's first song, about two and a half minutes.
///
/// 1. **What do you miss?** Words, a picture, a place and a feeling (`Feeling`). It is all filled in
///    already, so Write It always works.
/// 2. **Shape**: the model writes the song (`Band`). Nobody waits for it: Next goes on to the note
///    step, on the phrase they have just shaped, and their song is heard when it is there.
/// 3. **Here it is**: the song plays from the start and its notes draw in.
/// 4. **Move one note**: one of the song's own notes, which stays in its key; a loop plays it back.
/// 5. **Ask for a change** in Talk.
/// 6. **Yours**.
///
/// A song that is late, fails or can't be written on this device (the Simulator) never holds the
/// tutorial up: a ready-made one, moved to the person's key, tempo and sound, takes its place
/// (`Earlier`), and the tutorial says so.
///
/// Only on the first launch (no projects and the tutorial never finished or skipped);
/// `--onboarding` forces it and `--onboarding-step N` jumps to a step (screenshots).
@MainActor @Observable
final class Onboarding {
    enum Step: Int, CaseIterable, Comparable {
        case feeling = 1, shape, arrive, note, talk, yours
        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    static let doneKey = "lfb.onboarding.done"

    /// nil while the tutorial is not showing.
    private(set) var step: Step?
    /// The song the tutorial is about, once there is one to hear: the person's own, or a
    /// ready-made one.
    private(set) var song: ProjectViewModel?
    var isRunning: Bool { step != nil }

    /// Whether the music model can write a song yet (a cold first launch loads it for ~20 s).
    enum ModelReadiness: Equatable {
        case ready, loading, unavailable

        init(_ status: GeneratorStatus?) {
            switch status {
            case .ready?: self = .ready
            case .starting?, .loadingModel?: self = .loading
            case .offline?, nil: self = .unavailable
            }
        }
    }

    var modelReadiness: ModelReadiness { ModelReadiness(session?.generator.currentStatus) }

    // MARK: State of the first step

    /// What the person misses. Set by hand through `choose`, or by their words and picture.
    private(set) var feeling = Feeling() { didSet { if step == .feeling, feeling != oldValue { saveProgress() } } }
    /// The picture, and how words and pictures are read.
    private(set) var inspire = InspireModel()
    /// The words or the picture are being read by the model (they were matched simply already).
    private(set) var isReading = false
    /// Why the words or the picture were left out.
    private(set) var readingNote: String?
    @ObservationIgnored private var wordsIdea: SongIdea?
    @ObservationIgnored private var pictureIdea: SongIdea?
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// How long after the last key the words are read.
    static let typingPause: Duration = .milliseconds(700)

    // MARK: State of the song being written

    /// Why a ready-made song took the place of the person's own.
    enum Earlier: Equatable { case late, failed, noModel }
    /// Where the person's song is.
    enum Band: Equatable {
        /// The model is still loading (a cold first launch).
        case gettingReady
        case writing
        /// It takes longer than `lateAfter`: a ready-made one is offered.
        case late
        case ready
        case earlier(Earlier)
    }
    private(set) var band = Band.gettingReady
    /// There is a song to go on with.
    var canHear: Bool { switch band { case .ready, .earlier: true; default: false } }
    /// Seconds from Write It until a ready-made song is offered (tests make it short).
    @ObservationIgnored var lateAfter: Double = 45
    /// The person's own song, from Write It on, also while a ready-made one stands in for it.
    private(set) var own: ProjectViewModel?

    /// The sound pad to play with meanwhile: a phrase of its own, in a library of its own.
    private(set) var pad: ProjectViewModel?
    /// A sound was found on it.
    private(set) var madeSound = false
    /// They have tried a sound, or had time to: Next is on, whether or not the song is there.
    private(set) var hasShaped = false
    static let shapingTime: Double = 5
    @ObservationIgnored private var padFolder: URL?
    var padTrack: TrackID { TutorialPhrase.track(for: asked.style) }

    // MARK: State of the note and Talk steps

    /// The note step is, or was, on the pad's phrase, as the song was still being written. That note
    /// isn't in the song.
    private(set) var noteIsOnPhrase = false
    /// What the note step's note is in.
    var noteModel: ProjectViewModel? { noteIsOnPhrase ? pad : song }
    /// The whole window is the tutorial's: there is no song to show yet, or it is the last page.
    var isOnStage: Bool { step == .feeling || step == .shape || step == .yours || isWritingUnderNote }
    /// The note step on the phrase.
    var isWritingUnderNote: Bool { step == .note && noteIsOnPhrase }
    /// The note step's instrument and note in `noteModel` (the piano roll draws a target around it).
    private(set) var noteTrack = TrackID.piano
    private(set) var targetNote: Note.ID?
    /// The note step's note was moved: its Next turns on (the step waits for the drag).
    private(set) var noteMoved = false
    /// The Talk step's message was sent: its callout steps aside while the reply comes, then
    /// the tutorial moves on.
    private(set) var talkSent = false
    /// What the Talk step's newest message came to; nil until its reply is in.
    private(set) var talkResult: TalkResult?
    /// The Talk step's reply is in (whatever it was): its Next is on.
    var talkHeard: Bool { talkResult != nil }
    /// The layout showing (set by `AdaptiveRootView`): Talk is a sheet on a compact one,
    /// and beside the song on every other.
    var layout: LayoutMode = .regular
    /// The compact layout's Talk sheet is up (set by `PhoneProjectView`); it draws the Talk step.
    private(set) var talkSheetOpen = false
    /// Talk was just asked to open: nothing says it is closed until it has had time to.
    private(set) var talkOpening = false

    /// The "well done" showing now: a small one once the moved note, or a Talk change, has been
    /// heard, and the large one on the last page.
    private(set) var celebration: Celebration?
    /// The style of the song being celebrated: the confetti's colours.
    private(set) var celebratedStyle = MusicStyle.lofi
    /// How many celebrations this run of the tutorial has had (for tests).
    @ObservationIgnored private(set) var celebrationCount = 0
    /// A change is heard before it is answered (tests that aren't about that turn it off).
    @ObservationIgnored var hearsFirst = true
    @ObservationIgnored private var answering: Task<Void, Never>?

    /// The sound of the place, from the first choice until the song plays.
    @ObservationIgnored let openingSound = OpeningSound()

    @ObservationIgnored private weak var session: AppSession?
    /// Where the progress is kept, also before the tutorial has started.
    @ObservationIgnored private var storeRoot: URL?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var opening: Task<Void, Never>?
    /// The Talk turn last celebrated, so each is celebrated once.
    @ObservationIgnored private var celebratedTurn: SongChat.Turn.ID?
    /// The note step's note as it was: the step is done when its pitch has changed.
    @ObservationIgnored private var originalNote: Note?

    static var isDone: Bool {
        get { TestRun.isUnitTests ? doneInTests : UserDefaults.standard.bool(forKey: doneKey) }
        set {
            if TestRun.isUnitTests { doneInTests = newValue } else { UserDefaults.standard.set(newValue, forKey: doneKey) }
        }
    }
    /// The app, or other tests, may be running beside the unit tests, with the same settings.
    private static var doneInTests = false

    // MARK: Start

    /// Starts the tutorial on a first launch. Called once, right after the library loads.
    func startIfFirstLaunch(_ session: AppSession) {
        guard step == nil else { return }
        storeRoot = session.store.root
        let args = CommandLine.arguments
        let forced = args.contains("--onboarding") || args.contains("--onboarding-step")
        // Not over something already open (`--demo`, `--radio`), only on the empty library.
        let onLibrary = session.activeModel == nil && session.selection == .allProjects
        if !forced, session.store.unreadableCount == 0, let saved = OnboardingProgress.load(from: session.store.root) {
            if onLibrary, !Self.isDone, saved.step == Step.shape.rawValue { takeUpWriting(saved, session); return }
            if saved.step == Step.yours.rawValue { putOff(); return }   // closed on the last page: done
            if saved.song != nil, saved.step >= Step.shape.rawValue { waiting = saved; return }
        }
        guard forced || (!Self.isDone && session.store.active.isEmpty && onLibrary) else { return }
        self.session = session
        if !forced, let saved = OnboardingProgress.load(from: session.store.root) { fill(from: saved) }
        step = .feeling
        if let i = args.firstIndex(of: "--onboarding-step"), args.count > i + 1,
           let n = Int(args[i + 1]), let target = Step(rawValue: n) {
            jump(to: target)
        }
    }

    // MARK: Picking it up again

    /// Left half-way, with a song: the Library's card asks whether to go on.
    private(set) var waiting: OnboardingProgress?

    /// How many steps the card offers, if there is one to show.
    func stepsWaiting(in store: ProjectStore) -> Int? {
        guard step == nil, let waiting, let id = waiting.song,
              store.active.contains(where: { $0.id == id && $0.hasGenerated }) else { return nil }
        return waiting.left
    }

    /// Continue: the song opens on the step that was left.
    func pickUp(_ session: AppSession) {
        guard step == nil, let saved = waiting, let project = session.store.active.first(where: { $0.id == saved.song }) else { return }
        self.session = session
        feeling = saved.feeling
        guard let model = make(project, in: session) else { return }
        song = model
        waiting = nil
        step = .arrive
        if saved.step >= Step.talk.rawValue { toTalk() } else { toNote() }
    }

    /// Not Now: the card goes, and the tutorial stays in Credits & Settings.
    func putOff() {
        waiting = nil
        Self.isDone = true
        if let root = session?.store.root ?? storeRoot { OnboardingProgress.clear(in: root) }
        Explore.shared.offer()
    }

    /// The app was closed while the song was being written: the writing starts again.
    private func takeUpWriting(_ saved: OnboardingProgress, _ session: AppSession) {
        self.session = session
        fill(from: saved)
        step = .feeling
        guard let project = session.store.active.first(where: { $0.id == saved.song }) else { return }
        guard project.versions.isEmpty else {   // it was written after all
            var saved = saved
            saved.step = Step.note.rawValue
            step = nil
            waiting = saved
            return
        }
        asked = feeling.draft()
        asked.name = project.name
        asked.picture = inspire.pictureData
        write(session, into: project)
    }

    private func fill(from saved: OnboardingProgress) {
        feeling = saved.feeling
        guard let root = session?.store.root, let picture = try? Data(contentsOf: OnboardingProgress.pictureFile(in: root)) else { return }
        inspire.setPicture(picture)
    }

    /// Saved at every step, so that closing the app is only a pause.
    private func saveProgress() {
        guard let step, let store = session?.store else { return }
        // On the phrase the song is still being written: it is taken up from there.
        let isWriting = step == .shape || isWritingUnderNote
        let about = isWriting ? own ?? song : song
        if about != nil { store.flushPendingSaves() }   // never a step without its song
        OnboardingProgress(step: (isWriting ? .shape : step).rawValue, feeling: feeling, song: about?.project.id).save(in: store.root)
    }

    /// Credits & Settings (and Help) ▸ Replay the Tutorial: a fresh start, with a new song; the
    /// ones made before stay. One that is somehow still running starts again.
    func replay(_ session: AppSession) {
        if step != nil { close() }
        session.isCreatingProject = false
        self.session = session
        reset()
        session.selection = .allProjects
        step = .feeling
    }

    // MARK: Moving through the steps

    /// The step's own button.
    func next() {
        guard let step else { return }
        switch step {
        case .feeling: writeIt()
        case .shape: if canHear { hearSong() } else if hasShaped { toPhraseNote() }
        case .arrive: if noteIsOnPhrase { toTalk() } else { toNote() }
        case .note:
            if noteIsOnPhrase { if noteMoved || canHear { hearSong() } }
            else if noteMoved { toTalk() }      // Next waits for the drag
        case .talk: if talkHeard { toYours() }
        case .yours: finish()
        }
    }

    /// Skip passes the step, from the second on: there is always something to go on to. On the
    /// first, and when the song arrives, it ends the tutorial.
    func skipStep() {
        switch step {
        case .shape: if canHear { hearSong() } else { toPhraseNote() }
        case .note: if noteIsOnPhrase { hearSong() } else { toTalk() }
        case .talk: toYours()
        default: skip()
        }
    }

    // MARK: 1. What do you miss?

    func choose(_ place: Feeling.Place) { feeling.choose(place); playPlace() }
    func choose(_ energy: IdeaEnergy) { feeling.choose(energy); playMusic() }
    func choose(_ light: IdeaBrightness) { feeling.choose(light); playMusic() }
    func choose(_ style: MusicStyle) { feeling.choose(style); playPlace() }

    func surprise() {
        var rng = SystemRandomNumberGenerator()
        let before = feeling.place
        feeling.surprise(using: &rng)
        playPlace()
        // Past two others first, like a wheel.
        let others = Feeling.Place.allCases.filter { $0 != before && $0 != feeling.place }.shuffled(using: &rng).prefix(2)
        rolling?.cancel()
        rolling = Task { [weak self] in
            for place in others {
                self?.rollingPlace = place
                StageHaptics.selection()
                try? await Task.sleep(for: .milliseconds(170))
                guard !Task.isCancelled else { return }
            }
            self?.rollingPlace = nil
        }
    }
    /// The scene Surprise Me goes past on its way to the one it chose.
    private(set) var rollingPlace: Feeling.Place?
    @ObservationIgnored private var rolling: Task<Void, Never>?

    /// The words as typed: matched simply at once, then read by the model after a pause.
    var words: String {
        get { feeling.words }
        set {
            guard step == .feeling, newValue != feeling.words else { return }
            feeling.words = newValue
            wordsIdea = OfflineIdeas.idea(from: newValue)
            follow()
            read(after: Self.typingPause)
        }
    }

    /// A picture was added or taken away.
    func pictureChanged() {
        guard step == .feeling else { return }
        pictureIdea = nil
        if let root = session?.store.root {
            let file = OnboardingProgress.pictureFile(in: root)
            if let data = inspire.pictureData { try? data.write(to: file, options: .atomic) } else { try? FileManager.default.removeItem(at: file) }
        }
        read(after: .zero)
    }

    /// Reads the words and the picture; whatever comes of it, the song can be written meanwhile.
    private func read(after pause: Duration) {
        reading?.cancel()
        readingNote = nil
        let words = feeling.words.trimmingCharacters(in: .whitespacesAndNewlines)
        let picture = pictureIdea == nil ? inspire.picture : nil
        guard !words.isEmpty || picture != nil else { isReading = false; return }
        reading = Task { [weak self, inspire] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            self?.isReading = true
            async let fromWords: InspireModel.Reading? = if words.isEmpty { nil } else { await inspire.readWords(words, temperature: 0.4) }
            async let fromPicture: InspireModel.Reading? = if let picture { await inspire.readPicture(picture, temperature: 0.4) } else { nil }
            let (w, p) = await (fromWords, fromPicture)
            guard !Task.isCancelled, let self, self.step == .feeling else { return }
            self.isReading = false
            if let w { self.wordsIdea = w.idea }
            if let p { self.pictureIdea = p.idea }
            // Only what was left out is worth saying: the rest shows in the controls.
            self.readingNote = [w, p].compactMap { $0 }.first { $0.idea == nil && $0.note != nil }?.note
            self.follow()
        }
    }

    private func follow() {
        let before = feeling
        feeling.follow(words: wordsIdea, picture: pictureIdea)
        if feeling.place != before.place || feeling.style != before.style { playPlace() } else if feeling != before { playMusic() }
    }

    /// The place's sound fades in, and the phrase over it, unless a song is playing (a replay).
    private func playPlace() {
        prepareModel()
        playMusic()
    }

    /// Paused on the first page: choices are quiet until Play.
    private(set) var isMuted = false
    /// The place, or the phrase, can be heard.
    var isMusicOn: Bool { !isMuted && hasMusic }
    private var hasMusic = false

    /// Play and Pause on the first page.
    func toggleMusic() {
        guard step == .feeling else { return }
        if isMusicOn {
            pauseMusic()
        } else {
            if session?.isAnythingPlaying == true { session?.pauseAll() }
            isMuted = false
            playMusic()
        }
    }

    /// At once: Pause, a call, headphones coming out, or the app leaving the screen.
    func pauseMusic() {
        tuning?.cancel()
        openingSound.cut()
        pad?.pause()
        if step == .feeling { isMuted = true }
    }

    /// Every choice is heard: the phrase in its key and tempo, from the next beat on.
    private func playMusic() {
        guard !isMuted, session?.isAnythingPlaying == false else { return }
        hasMusic = true
        playPlaceSound()
        guard step == .feeling else { return }
        tuning?.cancel()
        tuning = Task { [weak self] in
            // The place first, then the phrase; a slider pulled along the way only counts where it stops.
            try? await Task.sleep(for: .milliseconds(self?.pad == nil ? 900 : 180))
            guard !Task.isCancelled, let self, self.step == .feeling, let session = self.session else { return }
            let draft = self.feeling.draft(from: self.readIdea)
            guard let pad = self.pad else { self.openPad(in: session, for: draft); return }
            let isPaused = !pad.isPlaying
            if self.padDraft.map({ Self.sound(alike: $0, draft) }) != true {
                if !isPaused { try? await Task.sleep(for: .seconds(CelebrationChime.untilNextBeat(at: pad.audio.position, grid: pad.displayedSnapshot?.beatGrid))) }
                guard !Task.isCancelled, self.pad === pad else { return }
                self.tune(pad, to: draft)
            }
            if isPaused { pad.play() }
        }
    }
    @ObservationIgnored private var tuning: Task<Void, Never>?
    /// What the phrase was made from.
    @ObservationIgnored private var padDraft: ProjectDraft?

    private static func sound(alike a: ProjectDraft, _ b: ProjectDraft) -> Bool {
        a.style == b.style && a.key == b.key && a.tempo == b.tempo && a.effects == b.effects
            && TutorialPhrase.Pace(busyness: a.busyness) == TutorialPhrase.Pace(busyness: b.busyness)
    }

    private func tune(_ pad: ProjectViewModel, to draft: ProjectDraft) {
        padDraft = draft
        pad.replacePhrase(quietPhrase(draft))
        pad.setLoopRange(0...pad.duration)
    }

    /// The lead alone, and softly: the rest comes in while the song is written.
    private func quietPhrase(_ draft: ProjectDraft) -> SongSnapshot {
        var song = TutorialPhrase.song(from: draft)
        let lead = TutorialPhrase.track(for: draft.style)
        for i in song.tracks.indices { song.tracks[i].volume *= SoundOutput.tutorialLevel }
        fullVolumes = Dictionary(uniqueKeysWithValues: song.tracks.map { ($0.id, $0.volume) })
        for i in song.tracks.indices { song.tracks[i].volume *= song.tracks[i].id == lead ? 0.9 : 0 }
        return song
    }
    @ObservationIgnored private var fullVolumes: [TrackID: Double] = [:]
    @ObservationIgnored private var joining: Task<Void, Never>?

    /// The band arrives: the lead comes forward, two bars later the bass, then the brushes.
    private func joinIn() {
        joining?.cancel()
        joining = Task { [weak self] in
            guard let self, let pad = self.pad else { return }
            let lead = self.padTrack, bars = 2 * (pad.displayedSnapshot?.beatGrid?.bar ?? 3)
            for id in [lead, .bass, .drums] {
                if id != lead {
                    try? await Task.sleep(for: .seconds(bars - pad.audio.position.truncatingRemainder(dividingBy: bars)))
                }
                let from = pad.displayedSnapshot?.track(id).volume ?? 0, to = self.fullVolumes[id] ?? from
                for i in 1...8 {
                    guard !Task.isCancelled, self.pad === pad else { return }
                    pad.setVolume(from + (to - from) * Double(i) / 8, for: id)
                    try? await Task.sleep(for: .milliseconds(id == lead ? 90 : 40))
                }
            }
        }
    }

    private func playPlaceSound() {
        var place = feeling.place.sound.background
        place.level *= SoundOutput.tutorialLevel
        openingSound.play(place, vinyl: feeling.style == .lofi ? OpeningSound.vinylLevel * Float(SoundOutput.tutorialLevel) : 0)
    }

    /// iPhone and iPad keep one model loaded: the style's starts loading now, not at Write It.
    private func prepareModel() { session?.generator.prepare(style: feeling.style) }

    /// What the words or the picture said that the controls don't show.
    var readIdea: SongIdea? { wordsIdea ?? pictureIdea }

    // MARK: 2. The song is written

    /// The song's settings, taken when it is asked for.
    @ObservationIgnored private var asked = ProjectDraft()

    /// Write It: always works, whatever was understood.
    func writeIt() {
        guard step == .feeling, let session else { return }
        reading?.cancel()
        isReading = false
        asked = feeling.draft(from: readIdea, avoidingTitles: session.store.active.map(\.name))
        asked.picture = inspire.pictureData
        prepareModel()
        if !isMuted, !session.isAnythingPlaying { playPlaceSound() }
        write(session, into: nil)
    }

    private func write(_ session: AppSession, into project: Project?) {
        band = .gettingReady
        hasShaped = false
        tuning?.cancel()
        go(.shape)
        // The phrase carries on from the first page, or starts now: Write It asked for it.
        if let pad {
            if padDraft.map({ Self.sound(alike: $0, asked) }) != true { tune(pad, to: asked) }
            if !pad.isPlaying, !isMuted { pad.play() }
        } else {
            openPad(in: session, for: asked)
        }
        joinIn()
        guard modelReadiness != .unavailable else {
            if let project { own = make(project, in: session) }
            goOnWithEarlier(.noModel)
            return
        }
        own = make(project ?? session.store.create(from: asked), in: session)
        saveProgress()
        watch(from: .now)
    }

    private func openPad(in session: AppSession, for draft: ProjectDraft) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tutorial-pad-\(UUID().uuidString)", isDirectory: true)
        let store = ProjectStore(root: folder)
        let phrase = store.createTutorialSong(from: draft, snapshot: quietPhrase(draft))
        let model = ProjectViewModel(project: phrase, store: store, generator: session.generator)
        model.startsOver = { [weak self, weak model] in model != nil && self?.pad === model }
        // Write It in a replay: whatever was playing makes room.
        model.onWillPlay = { [weak session] in
            session?.activeModel?.pause()
            session?.stopBackground()
            session?.radioIfCreated?.pause()
        }
        padFolder = folder
        padDraft = draft
        pad = model
        model.setLoopRange(0...model.duration)   // round without a pause
        if !isMuted { model.play() }
    }

    /// What was found on the pad; nil: still as recorded.
    private var padSound: TrackSound? { pad?.displayedSnapshot?.track(padTrack).sound }

    /// The pad goes; what was found on it is in the song. One still being written gets it when it is there.
    private func closePad() {
        guard let pad else { return }
        keepPadSound()
        self.pad = nil
        padDraft = nil
        joining?.cancel()
        pad.teardown()
        if let padFolder { try? FileManager.default.removeItem(at: padFolder) }
        padFolder = nil
    }

    private func keepPadSound() {
        if let sound = padSound {
            own?.firstSounds = [padTrack: sound]
            madeSound = true
            for model in [own, song] {
                if let model, model.project.currentSnapshot?.hasTrack(padTrack) == true { model.setSound(sound, for: padTrack) }
            }
        }
    }

    /// Starts the writing once the model is there, and waits for the song.
    private func watch(from start: ContinuousClock.Instant) {
        timer?.cancel()
        timer = Task { [weak self] in
            var isAsked = false
            while !Task.isCancelled {
                guard let self, self.step == .shape || self.isWritingUnderNote, let own = self.own else { return }
                if !self.hasShaped, self.padSound != nil || ContinuousClock.now - start > .seconds(Self.shapingTime) { self.hasShaped = true }
                if !isAsked {
                    switch self.modelReadiness {
                    case .unavailable: self.goOnWithEarlier(.noModel); return
                    case .ready:
                        isAsked = true
                        own.askedInTutorial { own.generate() }
                        self.band = .writing
                    case .loading: break
                    }
                } else if own.hasFailed {
                    self.goOnWithEarlier(.failed)
                    return
                } else if own.project.currentSnapshot != nil, !own.isGeneratorBusy {
                    self.song = own
                    self.band = .ready
                    if let pad = self.pad, pad.isPlaying { CelebrationChime.answer(on: pad) }
                    CelebrationHaptic.play()
                    return
                }
                if self.band != .late, ContinuousClock.now - start > .seconds(self.lateAfter) { self.band = .late }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }

    /// A ready-made song takes the place of theirs. A late one is still written, and announced
    /// after the tutorial.
    private func goOnWithEarlier(_ why: Earlier) {
        timer?.cancel()
        guard let session, let ready = DemoSongs.tutorialSong(for: asked.style) else { finish(); return }
        var draft = asked
        if why == .late {
            draft.name = localizedName(feeling.place.moodName)
            draft.picture = nil
        }
        let empty = why == .late ? nil : own?.project.id
        if why != .late { own = nil }
        song = make(session.store.createTutorialSong(from: draft, snapshot: ready.fitted(to: draft)), in: session)
        // Nothing came of it: the ready-made song has its name and picture.
        if let empty, let project = session.store.projects.first(where: { $0.id == empty }) { session.store.permanentlyDelete(project) }
        band = .earlier(why)
        saveProgress()
    }

    /// Opens a project behind the tutorial, not playing yet.
    private func make(_ project: Project, in session: AppSession) -> ProjectViewModel? {
        session.open(project)
        session.syncActiveModel()
        guard let model = session.activeModel, model.project.id == project.id else { return nil }
        // Under the tutorial it starts over instead of ending in silence.
        model.startsOver = { [weak self, weak model] in self?.song === model && self?.isRunning == true }
        return model
    }

    // MARK: 3. Here it is

    /// Hear Your Song: it plays from the start while its notes draw in. While it isn't there, a
    /// ready-made one instead.
    func hearSong() {
        guard step == .shape || isWritingUnderNote else { return }
        if !canHear { goOnWithEarlier(.late) }
        guard step == .shape || isWritingUnderNote, let song else { return }
        song.seek(to: 0)
        song.notesRevealed = 0
        go(.arrive)
        guard hearsFirst, let pad, pad.isPlaying, let grid = pad.displayedSnapshot?.beatGrid else {
            keepPadSound()
            start(song)
            return
        }
        // The phrase leads into it: a fill over the last beat of the half bar, and the song on the one.
        keepPadSound()
        song.warmUp()
        let wait = Self.handOver(at: pad.audio.position, grid: grid), style = pad.project.style
        joining?.cancel()
        pad.setVolume(fullVolumes[.drums] ?? 0.7, for: .drums)
        timer?.cancel()
        timer = Task { [weak self, weak song] in
            let fill = wait - grid.beat
            try? await Task.sleep(for: .seconds(fill))
            var at = 0.0
            for hit in TutorialPhrase.fill(style: style) {
                try? await Task.sleep(for: .seconds(hit.beats * grid.beat - at))
                guard !Task.isCancelled else { return }
                at = hit.beats * grid.beat
                pad.previewNote(pitch: hit.pitch, velocity: hit.velocity, track: .drums, length: 0.12)
            }
            try? await Task.sleep(for: .seconds(grid.beat - at))
            guard !Task.isCancelled, let self, let song, self.step == .arrive else { return }
            self.start(song)
        }
    }

    /// Seconds until the phrase's next half bar, with a whole beat before it for the fill.
    static func handOver(at position: Double, grid: BeatGrid) -> Double {
        CelebrationChime.untilNextBeat(at: position, grid: BeatGrid(bpm: grid.bpm / 2, offset: grid.offset), least: grid.beat * 1.1)
    }

    /// The song's first note: the phrase stops, and the place fades out under it. The song is the
    /// event: nothing else plays or falls over it.
    private func start(_ song: ProjectViewModel) {
        song.play()
        closePad()
        openingSound.stop()
        StageHaptics.impactMedium()
        timer?.cancel()
        // The band comes in one by one, a beat each.
        let seconds = 4 * (song.displayedSnapshot?.beatGrid?.beat ?? 1)
        timer = Task { [weak self, weak song] in
            let ticks = 60
            for i in 1...ticks {
                try? await Task.sleep(for: .seconds(seconds / Double(ticks)))
                guard !Task.isCancelled, self?.step == .arrive else { return }
                song?.notesRevealed = Double(i) / Double(ticks)
            }
            song?.notesRevealed = nil
        }
    }

    // MARK: 4. Move one note

    /// The piano roll opens on the note to drag, with a two-bar loop around it, so a change is
    /// heard within a few seconds.
    private func toNote() {
        timer?.cancel()
        closePad()   // Next, before the phrase had handed over
        openingSound.stop()
        guard let song, let snapshot = song.project.currentSnapshot else { toYours(); return }
        song.notesRevealed = nil
        guard let pick = TutorialNote.pick(in: snapshot) else { toTalk(); return }   // an empty song: nobody is stuck
        offer(pick, in: snapshot, of: song)
        go(.note)
    }

    /// The same step on the pad's phrase, while the song is being written.
    private func toPhraseNote() {
        guard step == .shape, let pad, let snapshot = pad.displayedSnapshot, let pick = TutorialPhrase.pick(in: snapshot) else { return }
        noteIsOnPhrase = true
        offer(pick, in: snapshot, of: pad)
        go(.note)
    }

    private func offer(_ pick: (track: TrackID, note: Note), in snapshot: SongSnapshot, of song: ProjectViewModel) {
        noteTrack = pick.track
        targetNote = pick.note.id
        originalNote = pick.note
        noteMoved = false
        let bar = snapshot.beatGrid.map { 4 * 60 / $0.bpm } ?? 3
        let start = max((pick.note.start / bar).rounded(.down) * bar - bar, 0)
        song.setLoopRange(start...min(start + 2 * bar, snapshot.lengthSeconds))
        song.seek(to: start)
        song.tutorialNoteID = pick.note.id
        song.tutorialKeyNotes = song.displayedKey.flatMap { MusicKey.pitchClasses[$0] }
        song.openEditor(for: noteTrack)
        // Selected, so the first drag moves it (on an iPhone, a drag on an unselected note
        // scrolls the roll).
        song.selectedNoteIDs = [pick.note.id]
        song.onNoteEdit = { [weak self] in self?.noteEdited() }
        song.play()
    }

    /// A note was changed in the roll. Once it is the highlighted one, at another pitch:
    /// celebrate, and turn on Next. The loop keeps playing the change; the user moves on when
    /// they've heard it.
    private func noteEdited() {
        guard step == .note, !noteMoved, let song = noteModel, let originalNote,
              let notes = song.project.currentSnapshot?.track(noteTrack).notes else { return }
        guard let now = notes.first(where: { $0.id == originalNote.id }) else {
            // Deleted: back it comes, or the step could never be done.
            song.updateEditingNotes(NoteEditing.sorted(notes + [originalNote]), for: noteTrack)
            song.selectedNoteIDs = [originalNote.id]
            return
        }
        guard now.pitch != originalNote.pitch else { return }
        song.onNoteEdit = nil
        noteMoved = true
        // Heard in its place first.
        let until = now.start + min(now.duration, 0.5)
        answer(.note, on: song) { last, position in last < until && position >= until && position < until + 1 }
    }

    /// Answers a change after it has been heard: once `heard(before, now)` is true of two places the
    /// song has just been at. Stopped, or never there, it doesn't wait for ever.
    private func answer(_ kind: Celebration.Kind, on song: ProjectViewModel, isSilent: Bool = false,
                        once heard: @escaping (Double, Double) -> Bool) {
        answering?.cancel()
        guard hearsFirst else { celebrate(kind, on: song, isSilent: isSilent); return }
        let from = step
        answering = Task { [weak self, weak song] in
            let start = ContinuousClock.now
            var last = song?.position ?? 0
            while ContinuousClock.now - start < .seconds(12) {
                try? await Task.sleep(for: .milliseconds(30))
                guard !Task.isCancelled, let self, let song, self.step == from else { return }
                let now = song.position
                if !song.isPlaying || heard(last, now) { break }
                last = now
            }
            guard !Task.isCancelled, let self, let song, self.step == from else { return }
            self.celebrate(kind, on: song, isSilent: isSilent)
        }
    }

    // MARK: 5. Ask for a change

    private func toTalk() {
        timer?.cancel()
        closePad()
        openingSound.stop()
        if let song {
            song.onNoteEdit = nil
            song.tutorialNoteID = nil
            song.tutorialKeyNotes = nil
            if song.isPianoRollOpen { song.closeEditor() }   // the edit becomes a version
            song.clearLoop()
            song.changesOnTheBar = hearsFirst
            song.chat.suggestsRewrites = false
            song.chat.onTurnAdded = { [weak self] in
                guard let self, self.step == .talk else { return }
                self.talkSent = true
                self.talkResult = nil
            }
        }
        talkSent = false
        talkResult = nil
        celebratedTurn = nil
        go(.talk)
        openTalk()
        // A message sent from Talk (a chip or typed): once its reply is in, Next turns on,
        // whatever the reply was, so nobody gets stuck. One that changed the song is celebrated,
        // also after others that didn't, and when the change was made by answering a question.
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
                guard let self, self.step == .talk, let chat = self.song?.chat else { return }
                guard let turn = chat.turns.last else { continue }
                self.talkSent = true   // already set by `onTurnAdded`; this covers a turn added before
                let result = TalkResult(turn)
                if self.talkResult != result { self.talkResult = result }
                if case .changed(let heard)? = result, self.celebratedTurn != turn.id, !turn.outcome.realChanges.isEmpty {
                    self.celebratedTurn = turn.id
                    self.madeWish = true
                    // After a bar of the new version; without a sound where less was asked for.
                    let changes = turn.outcome.realChanges, bar = self.song?.displayedSnapshot?.beatGrid?.bar ?? 3
                    var played = 0.0
                    if let song = self.song {
                        self.answer(heard == .now ? .talk : .talkLater, on: song, isSilent: changes.contains(where: \.isGentler)) { last, now in
                            guard !song.changeIsComing else { return false }
                            played += min(max(now - last, 0), 0.2)
                            return heard != .now || played >= bar
                        }
                    }
                }
            }
        }
    }

    /// Brings Talk into view on every layout: the inspector (shown even in iPad portrait, as ⌘T
    /// does), the Duo's panel or, on a compact layout, the Talk sheet. Also **Open Talk**, after
    /// it was closed.
    func openTalk() {
        guard step == .talk, let song else { return }
        if song.isPianoRollOpen { song.closeEditor() }
        song.inspectorTab = .talk
        song.opensTalk = true
        NotificationCenter.default.post(name: .lfbShowInspector, object: nil)
        talkOpening = true
        opening?.cancel()
        opening = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.talkOpening = false
        }
    }

    /// The compact layout's Talk sheet came up or went away.
    func talkSheetChanged(isOpen: Bool) {
        guard talkSheetOpen != isOpen else { return }
        talkSheetOpen = isOpen
        opening?.cancel()
        talkOpening = false
    }

    /// Something in the song is worth seeing beside what is pointed at: the note being moved and its
    /// name, or the lanes Talk has changed.
    var showsTheBand: Bool {
        switch step {
        case .note: noteModel?.isInNoteGesture == true
        case .talk: talkResult == .changed(.now)
        default: false
        }
    }

    /// The last change in Talk has its Before button.
    var canHearBefore: Bool { song?.chat.turns.last?.mixBefore != nil }

    /// The last page: the Talk step's hooks go.
    private func toYours() {
        timer?.cancel()
        if let song {
            unhook(song)
            song.opensTalk = false
        }
        go(.yours)
        tellTheEnd()
    }

    /// The last page: how many of `made` have been said, and whether all of it is there.
    private(set) var saidCount = 0
    private(set) var isEndTold = false

    /// What they made, a line on each beat, each with a note of the home chord: four things make all
    /// of it. Then the one large celebration, for a song they wrote or changed. Next works all along.
    private func tellTheEnd() {
        let made = made, isTheirs = band == .ready || noteMoved || madeWish
        saidCount = 0
        isEndTold = false
        guard hearsFirst, let song else {
            saidCount = made.count
            isEndTold = true
            if isTheirs { celebrate(.finale) }
            return
        }
        timer = Task { [weak self, weak song] in
            // The page first.
            try? await Task.sleep(for: .milliseconds(700))
            let pitches = CelebrationChime.pitches(key: song?.displayedKey), track = song.map(CelebrationChime.lead) ?? .piano
            for i in made.indices {
                guard let song else { return }
                let beat = song.displayedSnapshot?.beatGrid?.beat ?? 0.7
                let wait = song.isPlaying ? CelebrationChime.untilNextBeat(at: song.position, grid: song.displayedSnapshot?.beatGrid, least: 0.3) : beat
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled, let self, self.step == .yours else { return }
                self.saidCount = i + 1
                song.previewNote(pitch: pitches[i % pitches.count], velocity: 74 + 6 * i, track: track, length: 1.2)
                StageHaptics.selection()
            }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self, self.step == .yours else { return }
            if isTheirs { self.celebrate(.finale) }
            // What to do next comes after it, so nothing competes.
            try? await Task.sleep(for: .milliseconds(isTheirs ? 1400 : 0))
            if !Task.isCancelled { self.isEndTold = true }
        }
    }

    /// Play and Pause in the note step's callout. It only starts and stops the loop: the step
    /// still waits for the note, which stays selected.
    func toggleLoopPlayback() {
        guard step == .note else { return }
        noteModel?.togglePlay()
    }

    // MARK: When there is nothing to point at

    /// A card for the note and Talk steps while what they point at isn't on screen.
    enum StandIn: Equatable {
        /// Talk was closed: ask to open it again.
        case openTalk
    }

    /// What the root draws instead of the step's own words, when `targetOnScreen` is false. nil:
    /// the step as usual.
    func standIn(targetOnScreen: Bool) -> StandIn? {
        guard !targetOnScreen else { return nil }
        switch step {
        case .talk:
            if case .changed? = talkResult { return nil }   // done: the usual words, and Next
            if talkIsElsewhere { return nil }
            // Beside the song, a reply being read needs no card: Talk is most likely in view.
            if layout != .compact, talkSent, talkResult == nil { return nil }
            return .openTalk
        default:
            return nil
        }
    }

    /// The Talk step is drawn in the Talk sheet, or Talk is on its way: the root draws nothing.
    var talkIsElsewhere: Bool { step == .talk && (talkSheetOpen || talkOpening) }

    // MARK: Skip on its own

    /// A Talk message is being read: no callout, so Talk itself shows a Skip above its text
    /// field, in a row of its own that covers nothing.
    var talkIsReading: Bool { step == .talk && talkSent && talkResult == nil }

    /// Whether a layer that draws no card or callout for the Talk step shows a floating Skip, so
    /// there is one at every moment. `talkOnScreen`: Talk is in that layer's view tree. The root
    /// leaves it to the Talk sheet while that is up.
    func floatsSkip(talkOnScreen: Bool, inSheet: Bool) -> Bool {
        guard step == .talk, inSheet || !talkSheetOpen else { return false }
        return !(talkIsReading && talkOnScreen)
    }

    // MARK: Keyboard shortcuts

    /// ⌘N: not during the tutorial.
    var allowsNewProject: Bool { step == nil }
    /// ⌘↩, ⇧⌘↩, ⌘R, and every button that writes music (`ProjectViewModel.writingBlocker`): not
    /// during the tutorial. What is asked for in Talk is still written.
    var allowsWriting: Bool { step == nil }

    /// Confetti from what was changed, notes in the song's key, a success haptic, and a line for
    /// VoiceOver. It clears itself once the confetti has fallen.
    func celebrate(_ kind: Celebration.Kind, on model: ProjectViewModel? = nil, isSilent: Bool = false) {
        let celebration = Celebration(kind: kind)
        self.celebration = celebration
        celebrationCount += 1
        if let song = model ?? song {
            celebratedStyle = song.project.style
            switch kind {
            case .ownSong: break   // it has just started: nothing over it
            case .finale: CelebrationChime.play(on: song)
            case .note, .talk, .talkLater: if !isSilent { CelebrationChime.answer(on: song) }
            }
        }
        CelebrationHaptic.play()
        AccessibilityNotification.Announcement(celebration.spoken).post()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Celebration.duration + 0.2))
            if self?.celebration?.id == celebration.id { self?.celebration = nil }
        }
    }

    // MARK: The end

    /// What the person did, for the last page.
    enum Made: CaseIterable { case memory, sound, note, wish }
    var made: [Made] { Made.allCases.filter { [.memory: true, .sound: madeSound, .note: noteMoved && !noteIsOnPhrase, .wish: madeWish][$0] == true } }
    /// A Talk change was made.
    private(set) var madeWish = false

    /// The last page's Make It Longer: the first song grows instead of ending.
    var canMakeLonger: Bool { song?.canExtend == true && modelReadiness == .ready && song?.isGeneratorBusy == false }
    func finishLonger() {
        guard step == .yours, let song else { return }
        finish()
        song.extend()
    }

    /// The last page's Explore: the Library, where its card is.
    func finishExploring() {
        guard step == .yours, let session else { return }
        finish()
        session.selection = .allProjects
    }

    /// The last page's Radio: the tutorial ends and it plays.
    func finishWithRadio() {
        guard step == .yours, let session else { return }
        finish()
        session.startRadio()
    }

    /// Skip: the tutorial never shows by itself again. A song already made, or being written,
    /// stays in the library, and plays.
    func skip() {
        switch step {
        case .shape, .note where noteIsOnPhrase:
            closePad()
            // One still being written plays, and is celebrated, once it is there.
            if let song { song.play() } else if let own {
                if band == .gettingReady { own.askedInTutorial { own.generate() } }   // it waits for the model
                own.onFirstHeard = { [weak self, weak own] in if let own { self?.celebrate(.ownSong, on: own) } }
            }
        default: break
        }
        finish()
    }

    func finish() {
        guard step != nil else { return }
        if let song, song.displayedSnapshot?.hasTrack(.keys) == true { MixerInvitation.shared.offer(on: song, after: 6) }
        let root = session?.store.root
        close()
        if let root { OnboardingProgress.clear(in: root) }
        waiting = nil
        Self.isDone = true
        Explore.shared.offer()
        session?.releaseNotices()   // a late song of theirs, written meanwhile
        session?.showWhenFree(Toast(Self.replayHint, duration: 5))
    }

    /// Shown once when the tutorial is skipped or finished.
    static var replayHint: String { L("Replay the tutorial any time in Credits & Settings.") }

    /// Takes the tutorial off the screen and its hooks off the song.
    private func close() {
        if let song {
            unhook(song)
            song.opensTalk = false
        }
        reset()
        step = nil
    }

    private func unhook(_ song: ProjectViewModel) {
        song.onNoteEdit = nil
        song.changesOnTheBar = false
        song.tutorialNoteID = nil
        song.tutorialKeyNotes = nil
        song.chat.onTurnAdded = nil
        song.chat.suggestsRewrites = true
        song.notesRevealed = nil
        if song.isPianoRollOpen { song.closeEditor() }   // the edit becomes a version
        song.clearLoop()
    }

    private func reset() {
        rolling?.cancel()
        rollingPlace = nil
        tuning?.cancel()
        joining?.cancel()
        closePad()
        isMuted = false
        hasMusic = false
        timer?.cancel()
        timer = nil
        opening?.cancel()
        opening = nil
        answering?.cancel()
        answering = nil
        reading?.cancel()
        reading = nil
        isReading = false
        readingNote = nil
        wordsIdea = nil
        pictureIdea = nil
        feeling = Feeling()
        inspire = InspireModel()
        openingSound.stop()
        song = nil
        own = nil
        band = .gettingReady
        madeSound = false
        madeWish = false
        targetNote = nil
        originalNote = nil
        talkSent = false
        noteMoved = false
        noteIsOnPhrase = false
        hasShaped = false
        talkResult = nil
        talkSheetOpen = false
        talkOpening = false
        celebratedTurn = nil
    }

    private func go(_ next: Step) {
        step = next
        saveProgress()
    }

    /// `--onboarding-step N`: lands on that step, with the ready-made song from the third on.
    private func jump(to target: Step) {
        guard target > .feeling else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, let session = self.session else { return }
            if target == .shape {
                self.writeIt()
                if CommandLine.arguments.contains("--onboarding-phrase") { self.skipStep() }   // the note step on the phrase
                return
            }
            self.asked = self.feeling.draft(avoidingTitles: session.store.active.map(\.name))
            self.step = .shape
            self.goOnWithEarlier(.noModel)
            self.hearSong()
            if target >= .note { self.toNote() }
            if target >= .talk { self.toTalk() }
            if target >= .yours { self.toYours() }
        }
    }
}
