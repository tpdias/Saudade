import Foundation
import Observation
import Accessibility

/// The first-launch tutorial, about two minutes on the real screens:
///
/// 1. Welcome.
/// 2. Press **+** (one line says a song can also start from a picture or words).
/// 3. Pick **Rainy study**.
/// 4. Press **Generate**.
/// 5. About 5 s of "writing", then the song opens and plays. It is a ready-made song
///    (`DemoSongs.tutorialSong`, written ahead of time by the app's own model and finished by
///    hand), so the tour is short and nothing waits on the model loading.
/// 6. Drag one highlighted piano note; a loop around it plays the change back.
/// 7. Talk: ask for a change in words.
/// 8. Their own song: a few words, a picture or a ready-made idea. The tutorial ends on the new
///    song's page; the first song plays on until the new one can be heard, then confetti. Without
///    the model: the Radio.
///
/// Rain and vinyl crackle play from Start until the first song (`OpeningSound`).
///
/// Only on the first launch (no projects and the tutorial never finished or skipped);
/// `--onboarding` forces it and `--onboarding-step N` jumps to a step (screenshots).
@MainActor @Observable
final class Onboarding {
    enum Step: Int, CaseIterable, Comparable {
        case welcome = 1, newSong, mood, generate, writing, note, talk, done
        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    static let doneKey = "lfb.onboarding.done"
    static let stepCount = Step.allCases.count
    /// The mood the tutorial's song is in.
    static let mood = ScenePreset.all.first { $0.name == "Rainy study" }!
    /// How long the "writing" step shows before the song opens.
    static let writingSeconds: Double = 5
    /// The track whose note the tutorial points at.
    static let noteTrack: TrackID = .piano
    /// The note step points at the first piano note on its own in this stretch (seconds): the
    /// tutorial song's short E5 at about 0:07.
    static let noteWindow: ClosedRange<Double> = 5...12

    /// nil while the tutorial is not showing.
    private(set) var step: Step?
    /// What the tutorial's New Song flow shows (the mood applied).
    let draft: ProjectDraft
    /// The name typed in the tutorial's New Song flow (kept current by the flow).
    @ObservationIgnored var name: String = Onboarding.mood.name
    /// The tutorial's song, once Generate made it.
    private(set) var song: ProjectViewModel?
    /// The note step's note in `song` (the piano roll draws a target around it).
    private(set) var targetNote: Note.ID?
    /// 0...1 through the writing step (its progress bar).
    private(set) var writingProgress: Double = 0
    /// The Talk step's message was sent: its callout steps aside while the reply comes, then
    /// the tutorial moves on.
    private(set) var talkSent = false
    /// The note step's note was moved: its Next turns on (the step waits for the drag).
    private(set) var noteMoved = false
    /// What the Talk step's newest message came to; nil until its reply is in.
    private(set) var talkResult: TalkResult?
    /// The Talk step's reply is in (whatever it was): its Next is on.
    var talkHeard: Bool { talkResult != nil }
    /// The layout showing (set by `AdaptiveRootView`): Talk is a sheet on a compact one, and the
    /// Duo's tabletop pose has no notes or Talk to point at.
    var layout: LayoutMode = .regular
    /// The compact layout's Talk sheet is up (set by `PhoneProjectView`); it draws the Talk step.
    private(set) var talkSheetOpen = false
    /// Talk was just asked to open: nothing says it is closed until it has had time to.
    private(set) var talkOpening = false
    /// The "well done" showing now (confetti, chime): after the note is moved and after each
    /// Talk change. Never after a step that's only a button press.
    private(set) var celebration: Celebration?
    /// The style of the song being celebrated: the confetti's colours.
    private(set) var celebratedStyle = MusicStyle.lofi
    /// How many celebrations this run of the tutorial has had (for tests).
    @ObservationIgnored private(set) var celebrationCount = 0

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

    var modelReadiness: ModelReadiness { ModelReadiness(song?.status) }

    // MARK: Their own song (the last card)

    /// Whether the last card asks for an idea. Without the model it offers the Radio (its bundled
    /// songs) alone.
    var canWriteOwnSong: Bool { modelReadiness != .unavailable }

    /// Where the person's own song is, between their idea and its page opening.
    enum OwnSong: Equatable {
        case idle
        /// The words or the picture are being read.
        case reading
        /// The idea is in, and the model is still loading (a cold first launch).
        case waitingForModel
    }
    private(set) var ownSong = OwnSong.idle
    /// The last card's words and picture.
    private(set) var inspire = InspireModel()
    /// Long enough to be a song, short enough to be whole about a minute after it is asked for.
    static let ownSongSeconds: Double = 60
    /// The last card's ready-made ideas: one tap, nothing to read.
    static let ideas: [ScenePreset] = ["Late night drive", "Morning coffee", "Beach sunset"]
        .compactMap { name in ScenePreset.all.first { $0.name == name } }
    @ObservationIgnored private var ownTask: Task<Void, Never>?

    /// Write My Song: reads the words and the picture, then writes the song. When no mood is
    /// found in them, the card says so (`inspire.state`) and stays.
    func writeOwnSong() {
        guard step == .done, ownSong == .idle, canWriteOwnSong, inspire.canRead, let session else { return }
        ownSong = .reading
        let taken = session.store.active.map(\.name)
        ownTask = Task { [weak self, inspire] in
            await inspire.readNow(length: Self.ownSongSeconds, avoidingTitles: taken)
            guard !Task.isCancelled, let self, self.step == .done else { return }
            guard let idea = inspire.idea else { self.ownSong = .idle; return }
            var draft = idea.draft
            draft.mood = nil   // the nearest mood, not one the person picked
            draft.picture = inspire.pictureData
            await self.write(draft, notes: inspire.notes)
        }
    }

    /// One of the ready-made ideas.
    func writeOwnSong(from idea: ScenePreset) {
        guard step == .done, ownSong == .idle, canWriteOwnSong, let session else { return }
        var draft = ProjectDraft()
        draft.apply(idea)
        draft.length = Self.ownSongSeconds
        var rng = SystemRandomNumberGenerator()
        draft.name = IdeaBlender.title([idea.name], mood: idea, avoiding: session.store.active.map(\.name), using: &rng)
        ownSong = .waitingForModel
        ownTask = Task { [weak self] in await self?.write(draft, notes: []) }
    }

    /// Back to the card's question, with what was typed still there.
    func cancelOwnSong() {
        ownTask?.cancel()
        ownTask = nil
        inspire.cancel()
        ownSong = .idle
    }

    /// Waits for the model if it is still loading, then ends the tutorial on the new song's page.
    /// The tutorial's song plays on in the mini player until the new one can be heard.
    private func write(_ draft: ProjectDraft, notes: [String]) async {
        ownSong = .waitingForModel
        while session?.generator.currentStatus.acceptsJobs != true {
            // It couldn't load: the card now offers the Radio.
            guard canWriteOwnSong else { ownSong = .idle; return }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, step == .done else { return }
        }
        guard !Task.isCancelled, step == .done, let session else { return }
        let first = song
        session.showWhenFree(Toast(L("Writing “\(draft.name)”. It plays as soon as its first part is ready."), duration: 6))
        notes.forEach { session.showWhenFree(Toast($0, duration: 6)) }
        finish()
        session.createProject(from: draft, generate: true)
        guard let own = session.activeModel, own !== first else { return }
        first?.startsOver = { [weak own] in own?.isGeneratorBusy == true }
        own.onFirstHeard = { [weak self, weak own] in
            if let own { self?.celebrate(.ownSong, on: own) }
        }
    }

    /// The last card's Radio: the tutorial ends and it plays.
    func finishWithRadio() {
        guard step == .done, let session else { return }
        finish()
        session.startRadio()
    }

    /// The rain and crackle from Start until the first song plays.
    @ObservationIgnored let openingSound = OpeningSound()

    /// While the New Song flow is under the tutorial, its settings are shown but locked: the
    /// song that opens is Rainy study's.
    var locksSettings: Bool { if let step { step >= .mood && step <= .generate } else { false } }

    @ObservationIgnored private weak var session: AppSession?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var opening: Task<Void, Never>?
    /// The Talk turn last celebrated, so each is celebrated once.
    @ObservationIgnored private var celebratedTurn: SongChat.Turn.ID?
    /// The note step's note as it was: the step is done when its pitch has changed.
    @ObservationIgnored private var originalNote: Note?

    init() {
        var draft = ProjectDraft()
        draft.apply(Self.mood)
        draft.name = Self.mood.name
        if let song = DemoSongs.tutorialSong { draft.length = song.lengthSeconds.rounded() }
        self.draft = draft
    }

    static var isDone: Bool {
        get { UserDefaults.standard.bool(forKey: doneKey) }
        set { UserDefaults.standard.set(newValue, forKey: doneKey) }
    }

    // MARK: Start

    /// Starts the tutorial on a first launch. Called once, right after the library loads.
    func startIfFirstLaunch(_ session: AppSession) {
        guard step == nil else { return }
        let args = CommandLine.arguments
        let forced = args.contains("--onboarding") || args.contains("--onboarding-step")
        // Not over something already open (`--demo`, `--radio`), only on the empty library.
        let onLibrary = session.activeModel == nil && session.selection == .allProjects
        guard forced || (!Self.isDone && session.store.active.isEmpty && onLibrary) else { return }
        self.session = session
        step = .welcome
        if let i = args.firstIndex(of: "--onboarding-step"), args.count > i + 1,
           let n = Int(args[i + 1]), let target = Step(rawValue: n) {
            jump(to: target)
        }
    }

    /// Credits & Settings (and Help) ▸ Replay the Tutorial: the same tour, with a new copy of
    /// the song. One that is somehow still running starts again.
    func replay(_ session: AppSession) {
        if step != nil {
            session.isCreatingProject = false
            close()
        }
        self.session = session
        reset()
        name = Self.mood.name
        session.selection = .allProjects
        step = .welcome
    }

    // MARK: Moving through the steps

    func next() {
        guard let step else { return }
        switch step {
        case .welcome:
            if session?.isAnythingPlaying == false { openingSound.start() }   // (a replay over a song)
            go(.newSong)
        case .newSong: session?.newProject()            // `newSongOpened()` moves on
        case .mood: go(.generate)                       // the flow picks the mood itself
        case .generate: generate(name: name)            // the callout's own Generate
        case .writing: openSong()
        case .note: if noteMoved { toTalk() }      // Next waits for the drag
        case .talk: if talkHeard { toDone() }
        case .done: finish()
        }
    }

    /// The New Song flow opened (from + or the coach mark).
    func newSongOpened() { if step == .newSong { go(.mood) } }

    /// The mood was picked in the flow.
    func moodPicked() { if step == .mood { go(.generate) } }

    /// Generate in the tutorial's New Song flow: the ready-made song becomes a project under the
    /// name the user typed, opens under the writing card, and plays once that's done.
    func generate(name: String) {
        guard let session, step == .generate || step == .mood else { return }
        session.isCreatingProject = false
        guard let model = makeSong(named: name, in: session) else {
            // No bundled song (a build without resources): the tutorial ends, and the song is
            // made the normal way (nothing is written while the tutorial is showing).
            var draft = draft
            draft.name = name
            finish()
            session.createProject(from: draft, generate: true)
            return
        }
        song = model
        model.startsOver = { [weak self, weak model] in self?.song === model && self?.isRunning == true }
        Self.isDone = true   // the song is made: a relaunch from here starts as usual
        go(.writing)
        writingProgress = 0
        model.notesRevealed = 0   // drawn in as the card "writes" it
        timer?.cancel()
        timer = Task { [weak self] in
            let ticks = 50
            for i in 1...ticks {
                try? await Task.sleep(for: .seconds(Self.writingSeconds / Double(ticks)))
                guard !Task.isCancelled, let self else { return }
                self.writingProgress = Double(i) / Double(ticks)
                self.song?.notesRevealed = self.writingProgress
            }
            guard !Task.isCancelled, let self, self.step == .writing else { return }
            self.openSong()
        }
    }

    /// The tutorial song as a new project in the library, opened (not playing yet).
    private func makeSong(named name: String, in session: AppSession) -> ProjectViewModel? {
        guard let snapshot = DemoSongs.tutorialSong else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var draft = draft
        draft.name = trimmed.isEmpty ? Self.mood.name : trimmed
        let project = session.store.createTutorialSong(from: draft, snapshot: snapshot)
        session.open(project)
        session.syncActiveModel()
        guard let model = session.activeModel, model.project.id == project.id else { return nil }
        return model
    }

    /// After the writing step: the song plays, with the piano roll open on the note to drag and
    /// a two-bar loop around it, so a change is heard within a few seconds.
    private func openSong() {
        timer?.cancel()
        openingSound.stop()   // it fades out under the song
        writingProgress = 1
        song?.notesRevealed = nil
        guard let song, let snapshot = song.project.currentSnapshot else { go(.done); return }
        let notes = snapshot.track(Self.noteTrack).notes
        let target = Self.targetNote(in: notes)
        targetNote = target?.id
        originalNote = target
        // No note to drag (never for the bundled song): Next works at once, so nobody is stuck.
        noteMoved = target == nil
        if let target {
            let bar = snapshot.beatGrid.map { 4 * 60 / $0.bpm } ?? 3
            let start = (target.start / bar).rounded(.down) * bar
            song.setLoopRange(max(start - bar, 0)...(start + bar))
            song.seek(to: max(start - bar, 0))
            song.tutorialNoteID = target.id
            song.openEditor(for: Self.noteTrack)
            // Selected, so the first drag moves it (on an iPhone, a drag on an unselected note
            // scrolls the roll).
            song.selectedNoteIDs = [target.id]
            song.onNoteEdit = { [weak self] in self?.noteEdited() }
        }
        song.play()
        go(.note)
    }

    /// The first piano note on its own (nothing else starting with it) in `noteWindow`.
    static func targetNote(in notes: [Note]) -> Note? {
        notes.first { n in
            noteWindow.contains(n.start) && !notes.contains { $0.id != n.id && abs($0.start - n.start) < 0.05 }
        }
    }

    /// A note was changed in the roll. Once it is the highlighted one, at another pitch:
    /// celebrate, and turn on Next. The loop keeps playing the change; the user moves on when
    /// they've heard it.
    private func noteEdited() {
        guard step == .note, !noteMoved, let song, let originalNote,
              let notes = song.project.currentSnapshot?.track(Self.noteTrack).notes else { return }
        guard let now = notes.first(where: { $0.id == originalNote.id }) else {
            // Deleted: back it comes, or the step could never be done.
            song.updateEditingNotes(NoteEditing.sorted(notes + [originalNote]), for: Self.noteTrack)
            song.selectedNoteIDs = [originalNote.id]
            return
        }
        guard now.pitch != originalNote.pitch else { return }
        song.onNoteEdit = nil
        noteMoved = true
        celebrate(.note)
    }

    private func toTalk() {
        timer?.cancel()
        if let song {
            song.onNoteEdit = nil
            song.tutorialNoteID = nil
            if song.isPianoRollOpen { song.closeEditor() }   // the edit becomes a version
            song.clearLoop()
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
                    self.celebrate(heard == .now ? .talk : .talkLater)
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

    /// The done card: the Talk step's hooks go.
    private func toDone() {
        timer?.cancel()
        song?.chat.onTurnAdded = nil
        song?.chat.suggestsRewrites = true
        go(.done)
    }

    /// Play and Pause in the note step's callout. It only starts and stops the loop: the step
    /// still waits for the note, which stays selected.
    func toggleLoopPlayback() {
        guard step == .note else { return }
        song?.togglePlay()
    }

    // MARK: When there is nothing to point at

    /// A card for the note and Talk steps while what they point at isn't on screen.
    enum StandIn: Equatable {
        /// Talk was closed: ask to open it again.
        case openTalk
        /// The Duo is half folded, watch on top: neither the notes nor Talk is shown.
        case openFlat
    }

    /// What the root draws instead of the step's own words, when `targetOnScreen` is false. nil:
    /// the step as usual.
    func standIn(targetOnScreen: Bool) -> StandIn? {
        guard !targetOnScreen else { return nil }
        switch step {
        case .note:
            return layout == .tabletop && !noteMoved ? .openFlat : nil
        case .talk:
            if case .changed? = talkResult { return nil }   // done: the usual words, and Next
            if layout == .tabletop { return .openFlat }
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

    /// ⌘N: during the tutorial only on the New Song step, where it does what the step asks.
    var allowsNewProject: Bool { step == nil || step == .newSong }
    /// ⌘↩, ⇧⌘↩, ⌘R, and every button that writes music (`ProjectViewModel.writingBlocker`): not
    /// during the tutorial. What is asked for in Talk is still written.
    var allowsWriting: Bool { step == nil }

    /// Confetti from what was changed, a chime in the song's key, a success haptic, and a line
    /// for VoiceOver. It clears itself once the confetti has fallen.
    func celebrate(_ kind: Celebration.Kind, on model: ProjectViewModel? = nil) {
        let celebration = Celebration(kind: kind)
        self.celebration = celebration
        celebrationCount += 1
        if let song = model ?? song {
            celebratedStyle = song.project.style
            CelebrationChime.play(on: song)
        }
        CelebrationHaptic.play()
        AccessibilityNotification.Announcement(celebration.spoken).post()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Celebration.duration + 0.2))
            if self?.celebration?.id == celebration.id { self?.celebration = nil }
        }
    }

    /// Skip, at any step: the tutorial never shows again. A song already made stays in the
    /// library, playing.
    func skip() {
        if let session, session.isCreatingProject { session.isCreatingProject = false }
        if let song, step == .writing, !song.isPlaying { song.play() }
        finish()
    }

    func finish() {
        guard step != nil else { return }
        close()
        Self.isDone = true
        session?.showWhenFree(Toast(Self.replayHint, duration: 5))
    }

    /// Shown once when the tutorial is skipped or finished.
    static var replayHint: String { L("Replay the tutorial any time in Credits & Settings.") }

    /// Takes the tutorial off the screen and its hooks off the song.
    private func close() {
        if let song {
            song.onNoteEdit = nil
            song.tutorialNoteID = nil
            song.chat.onTurnAdded = nil
            song.chat.suggestsRewrites = true
            song.opensTalk = false
            song.notesRevealed = nil
            if song.isPianoRollOpen { song.closeEditor() }
            song.clearLoop()
        }
        reset()
        step = nil
    }

    private func reset() {
        timer?.cancel()
        timer = nil
        opening?.cancel()
        opening = nil
        cancelOwnSong()
        inspire = InspireModel()
        openingSound.stop()
        song = nil
        targetNote = nil
        originalNote = nil
        writingProgress = 0
        talkSent = false
        noteMoved = false
        talkResult = nil
        talkSheetOpen = false
        talkOpening = false
        celebratedTurn = nil
    }

    private func go(_ next: Step) {
        step = next
    }

    /// `--onboarding-step N`: lands on that step with what it needs open.
    private func jump(to target: Step) {
        guard target >= .mood else { step = target; return }
        // The sheet opens once the window is up (a sheet asked for before it exists never shows).
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, let session = self.session else { return }
            if target <= .generate {
                self.step = target
                session.newProject()
                return
            }
            self.step = .generate
            self.generate(name: self.name)
            guard target > .writing else { return }
            self.openSong()
            if target >= .talk { self.toTalk() }
            if target == .done { self.toDone() }
        }
    }
}

/// What a Talk message came to, for the tutorial's Talk step.
enum TalkResult: Equatable {
    /// When a change is heard: a mix change at once, a song setting in the next take, new notes
    /// once they are written.
    enum Heard: Equatable { case now, nextTake, whenWritten }

    case changed(Heard)
    /// It asked a question, or a big change waits for a tap.
    case waiting
    /// The person answered a confirmation with Not Now: nothing changed, as they wanted.
    case declined
    /// Nothing changed, or the reply failed.
    case nothing

    /// nil while the reply is being read.
    init?(_ turn: SongChat.Turn) {
        switch turn.state {
        case .thinking: return nil
        case .failed: self = .nothing
        case .answered:
            let made = turn.outcome.realChanges
            if made.contains(where: { $0.kind == .mix }) || (made.isEmpty && turn.tookBack) { self = .changed(.now) }
            else if made.contains(where: { $0.kind == .setting }) { self = .changed(.nextTake) }
            else if !made.isEmpty { self = .changed(.whenWritten) }
            else if turn.outcome.confirmation != nil || turn.question != nil { self = .waiting }
            else if turn.declined { self = .declined }
            else { self = .nothing }
        }
    }
}

/// The note step's highlight: how far it reaches around the note, and what counts as inside it.
/// While it shows, a drag that starts in it moves that note (never resizes it or scrolls).
enum TutorialHighlight {
    /// The target around the note, and the ring's distance from the target.
    static let noteMargin = CGSize(width: 4, height: 3)
    static let ringPad: CGFloat = 6

    static func contains(_ point: CGPoint, noteRect: CGRect) -> Bool {
        noteRect.insetBy(dx: -noteMargin.width - ringPad, dy: -noteMargin.height - ringPad).contains(point)
    }
}
