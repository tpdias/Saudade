import AVFoundation
#if os(macOS)
import AppKit
#endif
import Observation
import UniformTypeIdentifiers

/// A stretch of time on one track, picked by dragging on its lane.
struct SectionSelection: Equatable {
    var track: TrackID
    var range: ClosedRange<Double>
}

enum InspectorTab: String, CaseIterable, Identifiable {
    case sound = "Sound", versions = "Versions", talk = "Talk"
    var id: String { rawValue }
}

/// One project's live state: the song, playback, generation, versions and the piano-roll
/// editing session. One instance per open project; owns its own AudioEngine.
///
/// Mix changes (mute, solo, volume, instrument, effects) mutate the current version's
/// snapshot in place and are not themselves versioned — only Generate, Rewrite, a
/// note-editing session, and Restore create a new version (see design handoff §3.9).
@MainActor @Observable
final class ProjectViewModel {
    private(set) var project: Project
    let generator: any GeneratorClient
    /// (Readable for the tests, which stop its engine the way the system does.)
    @ObservationIgnored private(set) var audio = AudioEngine()
    /// The mixed output, for tests that listen to what the app plays.
    var audioOutput: AVAudioNode { audio.outputNode }
    let store: ProjectStore

    // Generation
    private(set) var phase: GenerationPhase = .idle {
        didSet {
            guard phase == .idle, let held = heldFailure else { return }
            heldFailure = nil
            phase = held
        }
    }
    /// Playback or an export failed while something was being written: it shows once that is done.
    @ObservationIgnored private var heldFailure: GenerationPhase?
    /// What failed last, for Try Again.
    private enum FailedAction {
        case take, extend(by: Double), rewrite(TrackID, ClosedRange<Double>?), play, export
    }
    @ObservationIgnored private var failedAction = FailedAction.take
    /// The rewrites that were waiting behind it: Try Again lines them up again.
    @ObservationIgnored private var failedQueue: [PendingRewrite] = []
    var status: GeneratorStatus { generator.currentStatus }
    private var generateTask: Task<Void, Never>?
    /// One write at a time across songs (set by `AppSession`; nil = no waiting).
    @ObservationIgnored var queue: GenerationQueue?
    /// Takes of this song waiting for a turn (after the one being written, or another song's).
    var queuedTakes: Int { queue?.count(of: project.id) ?? 0 }
    var isQueued: Bool { queuedTakes > 0 }
    /// 1 = next up, while queued.
    var queuePosition: Int? { queue?.position(of: project.id) }
    /// Generate can line up another take while this song's take is being written or waits. Not
    /// during an extend: that isn't in the line, so the take would start on top of it.
    var canQueueTake: Bool {
        queue != nil && canGenerate && (isQueued || (isGenerating && queue?.running?.project == project.id))
    }
    /// A take (or an extend) is being written or waits: Generate becomes Queue, beside Stop.
    var isTakeUnderWay: Bool { isGenerating || isQueued }
    /// Whether the button that asks for a take, now or in line, does anything.
    var canAskForTake: Bool { writingBlocker == nil && status.acceptsJobs && canGenerate && (!isGeneratorBusy || canQueueTake) }
    /// What the library says about the song while the model has work for it; nil when it has none
    /// (done, failed, stopped).
    enum WritingState: Equatable {
        case writing
        /// Waiting for other songs; 1 = next up.
        case inLine(Int?)

        /// On a card or row.
        var label: String {
            switch self {
            case .writing: L("Writing…")
            case .inLine(let n): n.map { L("#\($0) in line") } ?? L("In line")
            }
        }
        /// For VoiceOver.
        var spoken: String {
            switch self {
            case .writing: L("Being written")
            case .inLine(let n): n.map { L("Waiting in line, number \($0)") } ?? L("Waiting in line")
            }
        }
    }
    var writingState: WritingState? {
        if isGenerating || rewritingTrack != nil { return .writing }
        return isQueued ? .inLine(queuePosition) : nil
    }
    private var rewriteAttempts: [TrackID: Int] = [:]

    // Transport
    private(set) var isPlaying = false
    private(set) var position: Double = 0
    var loopRange: ClosedRange<Double>?
    var isLoopEnabled = false
    private var ticker: Timer?

    // Selection / editing
    var selectedTrack: TrackID?
    var isPianoRollOpen = false
    var editingTrack: TrackID?
    private var editingSnapshotBeforeSession: SongSnapshot?
    var selectedNoteIDs: Set<Note.ID> = []

    // Section editing (cut / copy / paste of a stretch of one track)
    var sectionSelection: SectionSelection?
    private(set) var clipboard: SectionClip?
    /// Selections and pastes land on this grid, in seconds.
    static let sectionGrid = 0.25

    // Stage timeline zoom (the track lanes; the piano roll zooms on its own)
    private var timelineState = TimelineWindow()

    // Inspector
    var inspectorTab: InspectorTab = .sound
    /// Set by Song ▸ Talk to Your Song (⌘T): Talk's field takes focus when it next shows.
    var focusesTalkField = false
    /// Asks a compact layout (the iPhone) to present Talk, without putting the keyboard up: the
    /// tutorial's Talk step, whose starter chip should stay in view.
    var opensTalk = false
    /// Asks the song's page to open the export sheet: Export… in the library, or Try Again after
    /// an export failed. The page takes it with `onExportRequest`.
    var opensExport = false
    /// While the tutorial "writes" this (ready-made) song: how much of it the stage shows, 0...1.
    var notesRevealed: Double?

    /// Opens Talk with its field ready to type in (the commands also show the inspector).
    func startTalking() {
        inspectorTab = .talk
        focusesTalkField = true
    }
    /// Set while "listening" to a past version from the Versions tab, without restoring it.
    var listeningVersionID: Version.ID?

    /// Called just before the song starts playing, so the Radio can step aside (one audio owner
    /// at a time; set by `AppSession`).
    @ObservationIgnored var onWillPlay: (() -> Void)?
    /// Where the song is: its page is open, it is in the mini player, or neither (left while it
    /// was being written). Playback only starts by itself where there are controls for it.
    enum Place { case front, miniPlayer, away }
    /// Set by `AppSession`.
    @ObservationIgnored var place: () -> Place = { .front }
    /// Called when everything asked for is written (a take, an extend or rewrites, with nothing
    /// of this song left in line), so the session can say so when the song isn't in front.
    @ObservationIgnored var onWritten: (() -> Void)?
    /// Called when writing failed, with nothing of this song left in line.
    @ObservationIgnored var onWriteFailed: (() -> Void)?
    /// Called once, when a take first starts playing by itself because it was just written (its
    /// first part, or all of a short one) with the song in front. While it is set, a short take
    /// plays by itself too: the tutorial's ending celebrates the person's own song.
    @ObservationIgnored var onFirstHeard: (() -> Void)?
    /// Sounds found on the tutorial's pad while the first take was being written.
    @ObservationIgnored var firstSounds: [TrackID: TrackSound] = [:]
    /// At the end of the song: start again instead of stopping (the tutorial's song, under the
    /// tutorial and while the person's own is written). No loop shows on the ruler.
    @ObservationIgnored var startsOver: () -> Bool = { false }
    /// Called when a change to a track's notes in the piano roll is finished (a click, or the
    /// end of a drag): the tutorial's note step moves on.
    @ObservationIgnored var onNoteEdit: (() -> Void)?
    /// The note the tutorial points at in the piano roll (the roll zooms to it).
    var tutorialNoteID: Note.ID? { didSet { if tutorialNoteID == nil, oldValue != nil { letBandBack() } } }
    /// The key's pitch classes: while set, the tutorial's note only lands on these, so every move
    /// sounds right.
    @ObservationIgnored var tutorialKeyNotes: Set<Int>?
    @ObservationIgnored private var tutorialPitchBeforeGesture: Int?

    init(project: Project, store: ProjectStore, generator: any GeneratorClient) {
        self.project = project
        self.store = store
        self.generator = generator
        listenToAudio()
        if let snapshot = project.currentSnapshot { loadIntoAudio(snapshot) }
    }

    /// Called by the owner (RootView) before dropping its reference, since a class that is
    /// both `@MainActor` and `@Observable` can't touch its own main-actor state from a plain
    /// `deinit` (deinit runs nonisolated). Stops the playback timer so it does not keep firing
    /// after the view model that scheduled it is gone. An open piano roll closes, so its edits
    /// and the take from before them are both kept.
    func teardown() {
        chat.endMeeting()
        pause()
        stopPhrase()
        if isPianoRollOpen { closeEditor() }
        queue?.leave(project.id)
        generateTask?.cancel()
        cancelExport()
    }

    // MARK: Derived state

    var displayedSnapshot: SongSnapshot? {
        if let id = listeningVersionID { return project.versions.first { $0.id == id }?.snapshot }
        if let writingTake { return writingTake }
        return project.currentSnapshot
    }
    var duration: Double {
        // A take being written in parts keeps the whole take's width, so the lanes don't jump.
        if listeningVersionID == nil, let writingTake { return max(writingTake.lengthSeconds, project.lengthSeconds) }
        return displayedSnapshot?.lengthSeconds ?? project.lengthSeconds
    }
    /// How far a long new take is written (it plays up to there), while it is written in parts.
    var writtenUpTo: Double? { listeningVersionID == nil ? writingTake?.lengthSeconds : nil }
    /// Writing, with nothing of the new take to hear yet: the lanes show the writing sweep.
    var isWritingStart: Bool { isGenerating && writtenUpTo == nil }
    var isListeningToPastVersion: Bool { listeningVersionID != nil }
    var listeningVersion: Version? { project.versions.first { $0.id == listeningVersionID } }

    /// Why a track's notes can't be edited right now, in words to show beside what is off; nil
    /// when they can. Edits always go into the current version, never the one being listened to.
    func noteEditBlocker(for track: TrackID) -> String? {
        if let olderVersionBlocker { return olderVersionBlocker }
        switch phase {
        case .generating: return L("Wait for the take being written.")
        case .rewriting(track, _): return L("Wait for the change being written.")
        default: return nil
        }
    }
    /// Why the mix (and each track's own settings) can't be changed right now, or nil.
    var mixBlocker: String? { olderVersionBlocker }
    private var olderVersionBlocker: String? {
        isListeningToPastVersion ? L("This is an older version. Restore it to edit its notes or change its mix.") : nil
    }

    private var currentIndex: Int? { project.versions.firstIndex { $0.id == project.currentVersionID } }
    /// While a piano roll is open, Undo / Redo step through that session's note edits (the
    /// version list stays put until the roll closes); otherwise they move the version pointer.
    /// In the Mixer they step through its changes and never touch the take.
    var canUndo: Bool { isPianoRollOpen ? canUndoNoteEdit : isMixerOpen ? canUndoMix : canUndoVersion }
    var canRedo: Bool { isPianoRollOpen ? canRedoNoteEdit : isMixerOpen ? canRedoMix : canRedoVersion }
    var canUndoVersion: Bool { undoVersionIndex != nil }
    var canRedoVersion: Bool { redoVersionIndex != nil }

    /// The versions Undo stepped back from, latest last: Redo returns along them.
    private var undonePath: [Version.ID] = []

    /// Where Undo goes from the version at `index`: the one it was made from, or the one before
    /// it for songs saved before that was recorded.
    private func origin(of index: Int) -> Int? {
        if let id = project.versions[index].madeFrom,
           let made = project.versions[..<index].firstIndex(where: { $0.id == id }) { return made }
        return index > 0 ? index - 1 : nil
    }
    private var undoVersionIndex: Int? { currentIndex.flatMap(origin) }
    /// Where Redo goes: back along the path just undone, otherwise (the song was reopened since)
    /// to the newest version made from this one.
    private var redoVersionIndex: Int? {
        guard let current = currentIndex else { return project.versions.isEmpty ? nil : 0 }
        if let last = undonePath.last, let i = project.versions.firstIndex(where: { $0.id == last }), origin(of: i) == current { return i }
        return project.versions.indices.last { $0 > current && origin(of: $0) == current }
    }
    var isGeneratorBusy: Bool { isQueued || { if case .idle = phase { false } else { if case .failed = phase { false } else { true } } }() }
    var hasFailed: Bool { if case .failed = phase { true } else { false } }
    var isGenerating: Bool { if case .generating = phase { true } else { false } }
    /// A long new take, as far as it is written: shown and played while the rest is written
    /// (it becomes a version only once it is whole). nil otherwise.
    private(set) var writingTake: SongSnapshot?
    /// Playback reached the end of what's written: it carries on when the next part lands.
    @ObservationIgnored private var waitingForMore = false
    var rewritingTrack: TrackID? { if case .rewriting(let t, _) = phase { t } else { nil } }

    /// What the seed field shows: the pinned value, the last used seed, or "Random".
    var displaySeed: UInt32? { project.pinnedSeed ?? displayedSnapshot?.seed }
    var isDiceOn: Bool { project.pinnedSeed == nil }

    /// The user's choice, unless the current style has no fine-tuned checkpoint, in which
    /// case the pretrained model is used regardless — asking the server for a checkpoint
    /// that doesn't exist is a 422, not a style we have any business requesting silently.
    var hasFinetunedForStyle: Bool { generator.finetunedStyles.contains(project.style) }
    var activeModel: NoteModel { hasFinetunedForStyle ? project.model : .pretrained }

    func isAudible(_ id: TrackID) -> Bool {
        guard let track = displayedSnapshot?.track(id) else { return true }
        let anySolo = displayedSnapshot?.tracks.contains { $0.isSoloed } ?? false
        return anySolo ? track.isSoloed : !track.isMuted
    }
    func isDimmedBySolo(_ id: TrackID) -> Bool {
        let anySolo = displayedSnapshot?.tracks.contains { $0.isSoloed } ?? false
        return anySolo && !(displayedSnapshot?.track(id).isSoloed ?? false)
    }

    // MARK: Generation

    private var tracksToGenerate: [TrackID] { project.currentSnapshot?.trackIDs ?? TrackID.core }

    /// The busyness the model's notes for a track are cleaned to: the track's own, or the song's.
    func busyness(for id: TrackID) -> Double {
        project.currentSnapshot?.track(id).busyness ?? project.songBusyness
    }

    /// How long a track's new notes should be: the track's own, or the song's.
    func noteLength(for id: TrackID) -> Double {
        project.currentSnapshot?.track(id).noteLength ?? project.songNoteLength
    }

    /// Tracks the next Generate keeps as they are (and writes the others around).
    var lockedTracks: Set<TrackID> {
        Set(project.currentSnapshot?.tracks.filter(\.isLocked).map(\.id) ?? [])
    }

    /// Every track locked leaves nothing for Generate to write.
    var canGenerate: Bool {
        guard let snapshot = project.currentSnapshot else { return true }
        return !snapshot.tracks.allSatisfy(\.isLocked)
    }

    /// Whether the tutorial is showing. Set by `AppSession`.
    @ObservationIgnored var isTutorialOn: () -> Bool = { false }
    @ObservationIgnored private var isAskedInTalk = false

    /// Why the buttons that write music are off under the tutorial, in words to show beside
    /// them; nil when they work. What is already being written, or waiting in line, carries on.
    var writingBlocker: String? {
        isTutorialOn() && !isAskedInTalk ? L("This works after the tutorial.") : nil
    }

    /// Runs what the person asked for in Talk: the tutorial's Talk step invites it, so it may write.
    func askedInTalk(_ change: () -> Void) {
        isAskedInTalk = true
        defer { isAskedInTalk = false }
        change()
    }
    /// The same for the tutorial's own song.
    func askedInTutorial(_ change: () -> Void) { askedInTalk(change) }

    /// Writes a new take: right away, or when the song being written now is done.
    func generate() {
        guard !isDiscarded, writingBlocker == nil, canGenerate, !isGeneratorBusy || canQueueTake else { return }
        guard let queue else { startGenerate(entry: nil); return }
        queue.request(project.id) { [weak self] entry in self?.startGenerate(entry: entry) }
    }

    private func startGenerate(entry: GenerationQueue.Entry?) {
        if isPianoRollOpen { closeEditor() }
        let locked = lockedTracks
        let seed = project.pinnedSeed ?? UInt32.random(in: 0...UInt32.max)
        phase = .generating(startedAt: .now, seed: seed)
        generateTask = Task {
            defer { if let entry { queue?.finished(entry) } }
            do {
                for try await event in generator.generate(
                    style: project.style, model: activeModel, length: project.lengthSeconds,
                    seed: project.pinnedSeed, tracks: tracksToGenerate,
                    busyness: Dictionary(uniqueKeysWithValues: tracksToGenerate.map { ($0, busyness(for: $0)) }),
                    noteLength: Dictionary(uniqueKeysWithValues: tracksToGenerate.map { ($0, noteLength(for: $0)) }),
                    music: project.music,
                    keeping: locked.isEmpty ? nil : project.currentSnapshot, locked: locked
                ) {
                    switch event {
                    case .partial(let snapshot):
                        showWritingTake(prepared(snapshot, locked: locked))
                    case .finished(let whole):
                        let snapshot = prepared(whole, locked: locked)
                        let resume = waitingForMore
                        writingTake = nil
                        waitingForMore = false
                        let kept = snapshot.trackIDs.filter(locked.contains)
                        appendVersion(kind: kept.isEmpty ? .newTake(seed: snapshot.seed)
                                                         : .takeAroundLocked(seed: snapshot.seed, kept: kept),
                                      changed: Set(snapshot.trackIDs).subtracting(locked), snapshot: snapshot)
                        if resume, place() != .away { play() }
                        if onFirstHeard != nil, !isPlaying, place() == .front { seek(to: 0); play(); firstHeard() }
                        onFirstHeard = nil
                    }
                }
                // Stop ends the stream without an error: a take still part-written goes away.
                try Task.checkCancellation()
                dropWritingTake()
                phase = .idle
                startNextRewrite()   // rewrites asked for while this take was written work on the new one
                announceWritten()
            } catch is CancellationError {
                queuedRewrites = []
                dropWritingTake()
                phase = .idle
            } catch {
                dropWritingTake()
                fail(.take, L("That take didn't finish."), error)
            }
        }
    }

    /// A new take as the project keeps it: the mix carried over, the first take's starting mix,
    /// the background sound, and which tracks were kept locked.
    private func prepared(_ take: SongSnapshot, locked: Set<TrackID>) -> SongSnapshot {
        var snapshot = carryOverMixIfSameStyle(onto: take)
        // The first take gets the mix the project was made with (a mood's, or a picture's and
        // words'), if it is for this style.
        if project.currentSnapshot == nil, let starting = project.startingEffects, snapshot.style == project.style {
            snapshot.effects = starting
        }
        if project.currentSnapshot == nil {
            for i in snapshot.tracks.indices { snapshot.tracks[i].sound = firstSounds[snapshot.tracks[i].id] ?? snapshot.tracks[i].sound }
        }
        // The background isn't part of a style: it carries over to every new take (the first
        // one gets what was picked when the project was made).
        if let background = project.currentSnapshot?.effects.background ?? project.startingBackground {
            snapshot.effects.background = background
        }
        // The mix as it is on the part already shown (changed while it was written).
        if let writingTake { snapshot = carryOverMixIfSameStyle(onto: snapshot, from: writingTake) }
        for i in snapshot.tracks.indices { snapshot.tracks[i].isLocked = locked.contains(snapshot.tracks[i].id) }
        return snapshot
    }

    private func announceWritten() {
        guard !isGeneratorBusy else { return }
        // After a new take, not after each rewrite.
        if case .newTake = project.current?.kind { chat.leaveNote() }
        onWritten?()
    }

    /// The start of a long take plays from 0:00 as soon as it lands, if the song is in front;
    /// each longer part swaps in under the playhead.
    private func showWritingTake(_ snapshot: SongSnapshot) {
        let first = writingTake == nil, place = place()
        // Playing in the mini player: the take it plays carries on until the new one is whole.
        if first, isPlaying, place != .front { return }
        writingTake = snapshot
        if listeningVersionID != nil { listeningVersionID = nil }
        if first {
            if isPianoRollOpen { closeEditor() }
            loadIntoAudio(snapshot)
            seek(to: 0)
            if place == .front { play(); firstHeard() }
        } else {
            let resume = waitingForMore
            waitingForMore = false
            loadIntoAudio(snapshot, resumeIfPlaying: true)
            if resume, place != .away { play() }
        }
    }

    private func firstHeard() {
        guard isPlaying, let heard = onFirstHeard else { return }
        onFirstHeard = nil
        heard()
    }

    /// Stop (or a failure) part-way through a long take: back to the take there was.
    private func dropWritingTake() {
        guard writingTake != nil else { return }
        writingTake = nil
        waitingForMore = false
        if let current = project.currentSnapshot {
            loadIntoAudio(current, resumeIfPlaying: true)
        } else {
            pause()
            seek(to: 0)
        }
    }

    nonisolated static let maxSongLength: Double = 180
    nonisolated static let extendStep: Double = 30

    var canExtend: Bool {
        guard let snapshot = project.currentSnapshot else { return false }
        return !isGeneratorBusy && listeningVersionID == nil && snapshot.lengthSeconds < Self.maxSongLength - 1
    }

    /// Continues the current song for `seconds` more, every track at once; a new version.
    func extend(by seconds: Double = ProjectViewModel.extendStep) {
        guard !isDiscarded, writingBlocker == nil, canExtend else { return }
        if isPianoRollOpen { closeEditor() }
        guard let snapshot = project.currentSnapshot, let source = project.currentVersionID else { return }
        let seed = UInt32.random(in: 0...UInt32.max)
        phase = .generating(startedAt: .now, seed: seed)
        generateTask = Task {
            do {
                let ids = snapshot.trackIDs
                let longer = try await generator.extend(
                    snapshot, by: seconds, model: activeModel, seed: seed,
                    busyness: Dictionary(uniqueKeysWithValues: ids.map { ($0, busyness(for: $0)) }),
                    noteLength: Dictionary(uniqueKeysWithValues: ids.map { ($0, noteLength(for: $0)) }),
                    music: project.music)
                appendVersion(kind: .extend(to: longer.lengthSeconds), changed: Set(ids),
                              snapshot: merging(longer, extending: snapshot, of: source),
                              madeFrom: versionToWriteInto(snapshot, of: source))
                phase = .idle
                announceWritten()
            } catch is CancellationError {
                phase = .idle
            } catch {
                fail(.extend(by: seconds), L("The song couldn't be extended."), error)
            }
        }
    }

    func cancelGenerate() {
        // Stopping a song that only waits leaves the line; one being written is stopped, and its
        // other waiting takes carry on.
        if !isGenerating, queue?.leave(project.id) == true { return }
        generateTask?.cancel()
    }

    /// The stretch being rewritten, when only part of `rewritingTrack` is (nil = the whole track).
    private(set) var rewritingRange: ClosedRange<Double>?

    /// Rewrites just the selected section of its track with the model.
    func rewriteSection() {
        guard let sel = sectionSelection, canEditSections else { return }
        rewrite(sel.track, range: sel.range)
    }

    /// A rewrite asked for while the song is busy writing: it waits and runs when the rest is done.
    struct PendingRewrite: Equatable {
        var track: TrackID
        var range: ClosedRange<Double>?
    }

    /// Rewrites waiting for their turn, in order (also the tracks `addTracks` writes after the first).
    private(set) var queuedRewrites: [PendingRewrite] = []

    /// A rewrite can line up behind a take or another rewrite that is being written.
    var canQueueRewrite: Bool { project.currentSnapshot != nil && (rewritingTrack != nil || isGenerating) }

    /// 1 = next up; nil = this track has no rewrite waiting.
    func rewriteSlot(of track: TrackID) -> Int? { queuedRewrites.firstIndex { $0.track == track }.map { $0 + 1 } }

    func dequeueRewrite(_ track: TrackID) { queuedRewrites.removeAll { $0.track == track } }

    private func startNextRewrite() {
        guard !queuedRewrites.isEmpty else { return }
        let next = queuedRewrites.removeFirst()
        startRewrite(next.track, range: next.range)
    }

    func rewrite(_ track: TrackID, range: ClosedRange<Double>? = nil) {
        guard writingBlocker == nil else { return }
        startRewrite(track, range: range)
    }

    private func startRewrite(_ track: TrackID, range: ClosedRange<Double>?) {
        guard !isDiscarded else { return }
        if isGeneratorBusy {
            let pending = PendingRewrite(track: track, range: range)
            if canQueueRewrite, rewritingTrack != track || rewritingRange != range, !queuedRewrites.contains(pending) {
                queuedRewrites.append(pending)
            }
            return
        }
        // An open roll's edits become a version first. The roll itself closes only if it is this
        // track's: another one can still be edited while this one is written.
        if isPianoRollOpen { if editingTrack == track { closeEditor() } else { commitEditingSession() } }
        guard let snapshot = project.currentSnapshot, let source = project.currentVersionID else { return }
        rewritingRange = range
        phase = .rewriting(track, startedAt: .now)
        let attempt = (rewriteAttempts[track] ?? 0) + 1
        rewriteAttempts[track] = attempt
        let seed = rewriteSeed(songSeed: snapshot.seed, track: track, attempt: attempt)
        generateTask = Task {
            do {
                let (notes, detectedKey) = try await generator.rewrite(
                    track: track, model: activeModel, in: snapshot, seed: seed, range: range,
                    busyness: busyness(for: track), noteLength: noteLength(for: track),
                    music: project.music)
                if isPianoRollOpen { commitEditingSession() }   // another track's edits stay a version of their own
                var newSnapshot = merging(notes, of: track, range: range, writtenFor: snapshot, of: source)
                newSnapshot.detectedKey = detectedKey
                let made = versionToWriteInto(snapshot, of: source)
                if let range {
                    appendVersion(kind: .rewriteSection(track, start: range.lowerBound, end: range.upperBound),
                                  changed: [track], snapshot: newSnapshot, madeFrom: made)
                    sectionSelection = SectionSelection(track: track, range: range)   // keep it, to try again
                } else {
                    appendVersion(kind: .rewrite(track), changed: [track], snapshot: newSnapshot, madeFrom: made)
                }
                rewritingRange = nil
                phase = .idle
                startNextRewrite()
                announceWritten()
            } catch is CancellationError {
                rewritingRange = nil
                queuedRewrites = []
                phase = .idle
            } catch {
                rewritingRange = nil
                fail(.rewrite(track, range), L("The \(track.inlineTitle) didn't finish rewriting."), error)
            }
        }
    }

    /// The song a finished rewrite or extend goes into: the current one, with whatever changed
    /// while it was written. If Undo or Redo has moved to a song the notes weren't written for
    /// (another take, another length), it is the version they were written for, as it is now.
    private func versionToWriteInto(_ written: SongSnapshot, of source: Version.ID) -> Version.ID {
        if let now = project.currentSnapshot, now.seed == written.seed, now.style == written.style,
           now.lengthSeconds == written.lengthSeconds, now.trackIDs == written.trackIDs,
           let current = project.currentVersionID { return current }
        return source
    }
    private func songToWriteInto(_ written: SongSnapshot, of source: Version.ID) -> SongSnapshot {
        let id = versionToWriteInto(written, of: source)
        return project.versions.first { $0.id == id }?.snapshot ?? written
    }

    /// Puts only the rewritten notes into the song as it is now, so its mix and other tracks stay.
    private func merging(_ notes: [Note], of track: TrackID, range: ClosedRange<Double>?,
                         writtenFor song: SongSnapshot, of source: Version.ID) -> SongSnapshot {
        var result = songToWriteInto(song, of: source)
        guard let i = result.tracks.firstIndex(where: { $0.id == track }) else { return result }
        let now = result.tracks[i].notes
        if let range, now != song.track(track).notes {
            // The rest of the track changed too: only the section comes from the rewrite.
            result.tracks[i].notes = (NoteEditing.removing(now, range: range) + NoteEditing.notes(notes, in: range))
                .sorted { $0.start < $1.start }
        } else {
            result.tracks[i].notes = notes
        }
        return result
    }

    /// The longer song with the mix, locks and notes of the song as it is now.
    private func merging(_ longer: SongSnapshot, extending song: SongSnapshot, of source: Version.ID) -> SongSnapshot {
        var result = songToWriteInto(song, of: source)
        for i in result.tracks.indices {
            let id = result.tracks[i].id, written = longer.track(id).notes
            if result.tracks[i].notes == song.track(id).notes {
                result.tracks[i].notes = written
            } else {
                result.tracks[i].notes += written.filter { $0.start >= song.lengthSeconds }
            }
        }
        result.lengthSeconds = longer.lengthSeconds
        result.seed = longer.seed
        result.detectedKey = longer.detectedKey
        result.tempo = longer.tempo
        result.beatOffset = longer.beatOffset
        return result
    }

    func cancelRewrite() { cancelGenerate() }
    func dismissError() { if case .failed = phase { phase = .idle } }

    private func fail(_ action: FailedAction, _ message: String, _ error: Error) {
        let track: TrackID? = if case .rewrite(let id, _) = action { id } else { nil }
        let failure = GenerationPhase.failed(message: message,
                                             detail: (error as? API.ServerError)?.message ?? error.localizedDescription,
                                             trackScope: track)
        failedAction = action
        switch action {
        case .play, .export:
            failedQueue = []
            if isGenerating || rewritingTrack != nil { heldFailure = failure; return }
        case .take, .extend, .rewrite:
            failedQueue = queuedRewrites
            queuedRewrites = []
            phase = failure
            // (With another take in line, how that one goes is what gets said.)
            if !isGeneratorBusy { onWriteFailed?() }
            return
        }
        phase = failure
    }

    /// Try Again: does what failed once more. An export asks for the export sheet.
    func retry() {
        guard hasFailed else { return }
        switch failedAction {
        case .take, .extend, .rewrite: guard writingBlocker == nil else { return }   // it stays, to try again later
        case .play, .export: break
        }
        let waiting = failedQueue
        dismissError()
        switch failedAction {
        case .take: generate()
        case .extend(let seconds): extend(by: seconds)
        case .rewrite(let track, let range): rewrite(track, range: range)
        case .play: play()
        case .export: opensExport = true
        }
        if isGeneratorBusy { queuedRewrites = waiting }
    }

    /// First generate for a new style (or the project's first ever) gets that style's default
    /// instruments and effects; later generates keep whatever the user has set up.
    private func carryOverMixIfSameStyle(onto fresh: SongSnapshot, from source: SongSnapshot? = nil) -> SongSnapshot {
        guard let current = source ?? project.currentSnapshot, current.style == fresh.style else { return fresh }
        var result = fresh
        result.effects = current.effects
        for i in result.tracks.indices {
            let id = result.tracks[i].id
            let previous = current.track(id)
            result.tracks[i].instrument = previous.instrument
            result.tracks[i].volume = previous.volume
            result.tracks[i].isMuted = previous.isMuted
            result.tracks[i].isSoloed = previous.isSoloed
            result.tracks[i].effects = previous.effects
            result.tracks[i].sound = previous.sound
            result.tracks[i].busyness = previous.busyness
            result.tracks[i].noteLength = previous.noteLength
        }
        return result
    }

    /// `source` is the version it was made from; nil: the current one.
    private func appendVersion(kind: VersionKind, changed: Set<TrackID>, snapshot: SongSnapshot, madeFrom source: Version.ID? = nil) {
        let number = (project.versions.map(\.number).max() ?? 0) + 1
        let version = Version(number: number, createdAt: .now, kind: kind, changedTracks: changed, snapshot: snapshot,
                              madeFrom: source ?? project.currentVersionID)
        undonePath = []
        project.versions.append(version)
        project.currentVersionID = version.id
        // The Length setting is for the next take: only a take or an extend moves it, not an edit.
        switch kind {
        case .newTake, .takeAroundLocked, .extend: project.lengthSeconds = snapshot.lengthSeconds
        default: break
        }
        if number > 1 {
            switch kind {
            case .newTake, .takeAroundLocked: Explore.shared.tick(.take)
            case .rewrite: Explore.shared.tick(.rewrite)
            default: break
            }
        }
        if listeningVersionID != nil { listeningVersionID = nil }
        // A roll still open carries on in the new version: closing it compares with these notes.
        if isPianoRollOpen { editingSnapshotBeforeSession = snapshot }
        if case .sectionEdit = kind {} else { sectionSelection = nil }   // a new take, rewrite or restore invalidates it
        persist()
        loadIntoAudio(snapshot, resumeIfPlaying: true)
    }

    // MARK: Versions (history)

    /// ⌘Z, the toolbar Undo buttons and the iPhone roll's Undo: a note edit while a roll is
    /// open, a change to the mix in the Mixer, otherwise the previous version.
    func undo() { isPianoRollOpen ? undoNoteEdit() : isMixerOpen ? undoMix() : undoVersion() }
    func redo() { isPianoRollOpen ? redoNoteEdit() : isMixerOpen ? redoMix() : redoVersion() }

    func undoVersion() {
        guard !isPianoRollOpen, let undone = project.currentVersionID, let target = undoVersionIndex else { return }
        undonePath.append(undone)
        project.currentVersionID = project.versions[target].id
        listeningVersionID = nil
        sectionSelection = nil
        persist()
        if let s = project.currentSnapshot { loadIntoAudio(s, resumeIfPlaying: isPlaying) }
    }

    func redoVersion() {
        guard !isPianoRollOpen, let target = redoVersionIndex else { return }
        if undonePath.last == project.versions[target].id { undonePath.removeLast() } else { undonePath = [] }
        project.currentVersionID = project.versions[target].id
        listeningVersionID = nil
        sectionSelection = nil
        persist()
        if let s = project.currentSnapshot { loadIntoAudio(s, resumeIfPlaying: isPlaying) }
    }

    /// Plays a past version from the current playhead position, without restoring it. An open
    /// piano roll closes first: its edits belong to the current version, not the one it would show.
    func listen(to version: Version) {
        // The current version isn't an older one: it plays as it is, and stays editable.
        if version.id == project.currentVersionID, writingTake == nil { backToCurrentVersion(); return }
        if isPianoRollOpen { closeEditor() }
        listeningVersionID = version.id
        loadIntoAudio(version.snapshot, resumeIfPlaying: isPlaying)
    }

    func backToCurrentVersion() {
        listeningVersionID = nil
        if let s = project.currentSnapshot { loadIntoAudio(s, resumeIfPlaying: isPlaying) }
    }

    /// Adds a new version on top of the one being listened to, rather than rewinding, so
    /// nothing is lost and the restore is itself undoable.
    func restoreListeningVersion() {
        guard let version = listeningVersion else { return }
        appendVersion(kind: .restore(fromVersion: version.number), changed: Set(version.snapshot.trackIDs), snapshot: version.snapshot)
    }

    func toggleKept(_ version: Version) {
        guard let i = project.versions.firstIndex(where: { $0.id == version.id }) else { return }
        project.versions[i].isKept.toggle()
        persist()
    }

    // MARK: Section editing

    /// Edits apply to the current version, so they are off while listening to a past one, while
    /// the generator is busy (its result would overwrite them), and while the piano roll is open
    /// (which has its own editing session).
    var canEditSections: Bool {
        project.currentSnapshot != nil && !isListeningToPastVersion && !isGeneratorBusy && !isPianoRollOpen
    }
    var canPasteSection: Bool { canEditSections && clipboard != nil }
    private var pasteTarget: TrackID? { sectionSelection?.track ?? clipboard?.source }

    private func snapToGrid(_ t: Double) -> Double {
        (t / Self.sectionGrid).rounded() * Self.sectionGrid
    }

    /// Selects `from...to` on one track, snapped to the grid and kept inside the song.
    func selectSection(track: TrackID, from: Double, to: Double) {
        let length = duration
        let lo = min(max(snapToGrid(min(from, to)), 0), length)
        let hi = min(max(snapToGrid(max(from, to)), 0), length)
        guard hi - lo >= Self.sectionGrid else { sectionSelection = nil; return }
        sectionSelection = SectionSelection(track: track, range: lo...hi)
    }

    func clearSectionSelection() { sectionSelection = nil }

    private func notes(of track: TrackID) -> [Note] { project.currentSnapshot?.track(track).notes ?? [] }

    func label(_ range: ClosedRange<Double>) -> String {
        "\(formatTimecode(range.lowerBound))–\(formatTimecode(range.upperBound))"
    }

    private func commitSection(_ title: String, track: TrackID, notes newNotes: [Note]) {
        guard var snapshot = project.currentSnapshot,
              let i = snapshot.tracks.firstIndex(where: { $0.id == track }) else { return }
        snapshot.tracks[i].notes = newNotes
        appendVersion(kind: .sectionEdit(track, title), changed: [track], snapshot: snapshot)
    }

    /// Talk's change to a part of the song, on one instrument or several, as one version.
    /// False when the notes can't be changed now, or nothing in them would change.
    func changePart(_ range: ClosedRange<Double>, of tracks: [TrackID], title: String, _ change: (Track) -> [Note]) -> Bool {
        if isPianoRollOpen { closeEditor() }
        guard canEditSections, var snapshot = project.currentSnapshot else { return false }
        var changed: Set<TrackID> = []
        for i in snapshot.tracks.indices where tracks.contains(snapshot.tracks[i].id) {
            let new = change(snapshot.tracks[i])
            if new != snapshot.tracks[i].notes { snapshot.tracks[i].notes = new; changed.insert(snapshot.tracks[i].id) }
        }
        guard let first = tracks.first(where: changed.contains) else { return false }
        appendVersion(kind: .sectionEdit(first, title), changed: changed, snapshot: snapshot)
        return true
    }

    func copySection() {
        guard let sel = sectionSelection, canEditSections else { return }
        var clip = NoteEditing.copy(notes(of: sel.track), range: sel.range)
        clip.source = sel.track
        clipboard = clip
    }

    func cutSection() {
        guard let sel = sectionSelection, canEditSections else { return }
        copySection()
        commitSection(L("Cut \(sel.track.inlineTitle) \(label(sel.range))"), track: sel.track,
                      notes: NoteEditing.removing(notes(of: sel.track), range: sel.range))
    }

    func deleteSection() {
        guard let sel = sectionSelection, canEditSections else { return }
        commitSection(L("Deleted \(sel.track.inlineTitle) \(label(sel.range))"), track: sel.track,
                      notes: NoteEditing.removing(notes(of: sel.track), range: sel.range))
    }

    /// Pastes at the playhead (on the grid), onto the selected track, or the track it was
    /// copied from if nothing is selected. The pasted stretch becomes the selection.
    func pasteSection(onto track: TrackID? = nil) {
        guard canPasteSection, let clip = clipboard, let track = track ?? pasteTarget else { return }
        let at = min(snapToGrid(position), max(duration - Self.sectionGrid, 0))
        let result = NoteEditing.pasting(clip, into: notes(of: track), at: at, songLength: duration)
        let end = min(at + clip.length, duration)
        commitSection(L("Pasted into \(track.inlineTitle) at \(formatTimecode(at))"), track: track, notes: result)
        if end - at >= Self.sectionGrid { sectionSelection = SectionSelection(track: track, range: at...end) }
    }

    func duplicateSection() {
        guard let sel = sectionSelection, canEditSections, sel.range.upperBound < duration else { return }
        let result = NoteEditing.duplicating(notes(of: sel.track), range: sel.range, songLength: duration)
        let length = sel.range.upperBound - sel.range.lowerBound
        let newEnd = min(sel.range.upperBound + length, duration)
        commitSection(L("Duplicated \(sel.track.inlineTitle) \(label(sel.range))"), track: sel.track, notes: result)
        sectionSelection = SectionSelection(track: sel.track, range: sel.range.upperBound...newEnd)
    }

    /// Moves the selected stretch by `seconds` (snapped to the grid), overwriting the destination.
    func moveSection(by seconds: Double) {
        guard let sel = sectionSelection, canEditSections else { return }
        let offset = snapToGrid(seconds)
        guard abs(offset) >= Self.sectionGrid else { return }
        let moved = NoteEditing.moving(notes(of: sel.track), range: sel.range, by: offset, songLength: duration)
        guard moved.range != sel.range else { return }
        commitSection(L("Moved \(sel.track.inlineTitle) \(label(sel.range)) to \(formatTimecode(moved.range.lowerBound))"),
                      track: sel.track, notes: moved.notes)
        sectionSelection = SectionSelection(track: sel.track, range: moved.range)
    }

    func useSectionAsLoop() {
        guard let sel = sectionSelection else { return }
        setLoopRange(sel.range)
    }

    // MARK: Adding and removing tracks

    /// The optional tracks this song doesn't have yet.
    var addableTracks: [TrackID] {
        guard let snapshot = displayedSnapshot else { return [] }
        return TrackID.optional.filter { !snapshot.hasTrack($0) }
    }
    var canChangeTracks: Bool {
        project.currentSnapshot != nil && !isListeningToPastVersion && !isGeneratorBusy && !isPianoRollOpen
    }

    /// Adds an optional track (as its own version, so it can be undone) and asks the model to
    /// write it. If the generator can't, the empty track stays and can be rewritten later.
    func addTrack(_ id: TrackID) {
        addTracks([id])
    }

    /// Adds several optional tracks as one version, then has the model write them one after
    /// another, each to fit the song and the ones written before it.
    func addTracks(_ ids: [TrackID]) {
        guard writingBlocker == nil, canChangeTracks, var snapshot = project.currentSnapshot else { return }
        let new = TrackID.optional.filter { ids.contains($0) && !snapshot.hasTrack($0) }
        guard let first = new.first else { return }
        for id in new {
            snapshot.tracks.append(Track(
                id: id, instrument: snapshot.style.defaultInstruments[id] ?? id.defaultInstrument,
                effects: snapshot.style.defaultTrackEffects[id] ?? TrackEffects()))
        }
        snapshot.tracks.sort { TrackID.allCases.firstIndex(of: $0.id)! < TrackID.allCases.firstIndex(of: $1.id)! }
        appendVersion(kind: new.count == 1 ? .addTrack(first) : .addTracks(new), changed: Set(new), snapshot: snapshot)
        selectedTrack = first
        queuedRewrites = new.dropFirst().map { PendingRewrite(track: $0, range: nil) }
        rewrite(first)
    }

    /// Removes an optional track. The four core tracks always stay.
    func removeTrack(_ id: TrackID) {
        guard canChangeTracks, !id.isCore, var snapshot = project.currentSnapshot, snapshot.hasTrack(id) else { return }
        snapshot.tracks.removeAll { $0.id == id }
        if selectedTrack == id { selectedTrack = nil }
        if sectionSelection?.track == id { sectionSelection = nil }
        appendVersion(kind: .removeTrack(id), changed: [id], snapshot: snapshot)
    }

    // MARK: Chat

    /// The Talk conversation for this song, made the first time it's opened; not saved.
    @ObservationIgnored lazy var chat = SongChat(model: self)

    /// The song as it is before a chat turn changes it: its settings, the current version and
    /// that version's mix.
    var chatRestorePoint: Project { project }

    /// Takes a chat turn back: the settings, the name and the mix as they were, and the version
    /// that was current. Takes written meanwhile stay in Versions (as after Undo), and so do
    /// pictures and the folder, which a chat doesn't change.
    func restore(chatPoint saved: Project) {
        talkMix = nil
        if isPianoRollOpen, saved.currentVersionID != project.currentVersionID { closeEditor() }
        var restored = saved
        restored.versions = project.versions
        if let id = saved.currentVersionID, let old = saved.versions.first(where: { $0.id == id }),
           let i = restored.versions.firstIndex(where: { $0.id == id }) {
            restored.versions[i].snapshot.effects = old.snapshot.effects
            for t in restored.versions[i].snapshot.tracks.indices {
                guard let was = old.snapshot.tracks.first(where: { $0.id == restored.versions[i].snapshot.tracks[t].id }) else { continue }
                restored.versions[i].snapshot.tracks[t].volume = was.volume
                restored.versions[i].snapshot.tracks[t].isMuted = was.isMuted
                restored.versions[i].snapshot.tracks[t].isSoloed = was.isSoloed
                restored.versions[i].snapshot.tracks[t].effects = was.effects
                restored.versions[i].snapshot.tracks[t].sound = was.sound
                restored.versions[i].snapshot.tracks[t].busyness = was.busyness
                restored.versions[i].snapshot.tracks[t].noteLength = was.noteLength
            }
        }
        if !restored.versions.contains(where: { $0.id == saved.currentVersionID }) { restored.currentVersionID = project.currentVersionID }
        restored.folderID = project.folderID
        restored.deletedAt = project.deletedAt
        restored.sleeveImage = project.sleeveImage
        restored.coverImage = project.coverImage
        restored.modifiedAt = .now
        let versionChanged = restored.currentVersionID != project.currentVersionID
        if versionChanged { undonePath = [] }
        let oldStyle = project.style
        project = restored
        if project.style != oldStyle { generator.prepare(style: project.style) }
        listeningVersionID = nil
        if versionChanged { sectionSelection = nil }
        resetMixUndo()   // Talk's own Undo covers what it changed
        persist()
        if let s = project.currentSnapshot { loadIntoAudio(s, resumeIfPlaying: isPlaying) }
    }

    /// Takes these tracks' rewrites out of the line (a chat turn being undone).
    func dequeueRewrites(of tracks: Set<TrackID>) { queuedRewrites.removeAll { tracks.contains($0.track) } }

    // MARK: Mix (not versioned)

    private func mutateCurrentTrack(_ id: TrackID, _ body: (inout Track) -> Void) { mutateCurrentTracks([id], body) }
    private func mutateCurrentTracks(_ ids: Set<TrackID>, _ body: (inout Track) -> Void) {
        guard mixBlocker == nil else { return }
        hearInTalk(nil)
        let before = mixState
        defer { recordMix(from: before) }
        // A take being written shows (and plays) its own copy of the mix: change it too, so the
        // keys answer now; each part that lands carries the current take's mix over again.
        if var take = writingTake, take.tracks.contains(where: { ids.contains($0.id) }) {
            for i in take.tracks.indices where ids.contains(take.tracks[i].id) { body(&take.tracks[i]) }
            writingTake = take
            if currentIndex == nil { pushMixToAudio() }
        }
        guard let vi = currentIndex else { return }
        let changed = project.versions[vi].snapshot.tracks.indices.filter { ids.contains(project.versions[vi].snapshot.tracks[$0].id) }
        guard !changed.isEmpty else { return }
        for i in changed { body(&project.versions[vi].snapshot.tracks[i]) }
        persist()
        pushMixToAudio()
    }

    func setMuted(_ muted: Bool, for id: TrackID) { mutateCurrentTrack(id) { $0.isMuted = muted } }
    func setSoloed(_ soloed: Bool, for id: TrackID) { mutateCurrentTrack(id) { $0.isSoloed = soloed } }
    func setVolume(_ v: Double, for id: TrackID) {
        endCompare()
        mutateCurrentTrack(id) { $0.volume = v }
    }
    /// While the song is stopped, one note is played on the new instrument (playing, it is heard anyway).
    func setInstrument(_ name: String, for id: TrackID) {
        let before = displayedSnapshot?.track(id).instrument
        mutateCurrentTrack(id) { $0.instrument = name }
        guard !isPlaying, let now = displayedSnapshot?.track(id), now.instrument != before else { return }
        previewNote(pitch: Self.instrumentPreviewPitch(for: id, notes: now.notes), velocity: 90, track: id, length: 0.6)
    }

    /// The middle one of the part's own notes, so it is heard where it plays; the snare for the drums.
    nonisolated static func instrumentPreviewPitch(for id: TrackID, notes: [Note]) -> Int {
        if id == .drums { return 38 }
        guard !notes.isEmpty else { return id == .bass ? 40 : 60 }
        return notes.map(\.pitch).sorted()[notes.count / 2]
    }

    func setTrackEffects(_ effects: TrackEffects, for id: TrackID) {
        endCompare()
        mutateCurrentTrack(id) { $0.effects = effects }
    }
    func setSound(_ sound: TrackSound?, for id: TrackID) {
        endCompare()   // a change is heard at once
        mutateCurrentTrack(id) { $0.sound = sound }
        soundFound()
    }
    /// nil = follow the song's busyness. Takes effect on the next generate or rewrite.
    func setTrackBusyness(_ value: Double?, for id: TrackID) { mutateCurrentTrack(id) { $0.busyness = value } }
    func setTrackNoteLength(_ value: Double?, for id: TrackID) { mutateCurrentTrack(id) { $0.noteLength = value } }
    func setLocked(_ locked: Bool, for id: TrackID) { mutateCurrentTrack(id) { $0.isLocked = locked } }

    /// Back to the style's starting effects for this track (neutral if the style gives it none).
    func resetTrackEffects(for id: TrackID) {
        setTrackEffects(project.style.defaultTrackEffects[id] ?? TrackEffects(), for: id)
    }

    func setEffects(_ effects: MixEffects) {
        guard mixBlocker == nil else { return }
        hearInTalk(nil)
        let before = mixState
        defer { recordMix(from: before) }
        writingTake?.effects = effects
        guard let vi = currentIndex else { return }
        let old = project.versions[vi].snapshot.effects
        project.versions[vi].snapshot.effects = effects
        persist()
        if !changeIsComing { audio.apply(effects) }
        if old.wobble != effects.wobble || old.pump != effects.pump { scheduleTapeReload() }
    }

    @ObservationIgnored private var tapeReloadTask: Task<Void, Never>?

    /// Wobble and pump live in the song's MIDI, so changing them rebuilds the sequencer at the
    /// current position (as an edit does). Dragging a knob sends many values: only the last one
    /// in a short pause is loaded.
    private func scheduleTapeReload() {
        tapeReloadTask?.cancel()
        tapeReloadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self, let snapshot = self.displayedSnapshot else { return }
            self.loadIntoAudio(snapshot, resumeIfPlaying: self.isPlaying)
        }
    }

    var effectsAreAtStyleDefault: Bool {
        guard var e = project.currentSnapshot?.effects else { return true }
        e.background = BackgroundSound()   // not one of the style's effects
        return e == project.style.defaultEffects
    }

    func resetEffectsToStyleDefault() {
        var defaults = project.style.defaultEffects
        defaults.background = currentEffects.background   // Reset is about the style's effects
        setEffects(defaults)
    }

    /// The mix effects in use: the current version's, or (before the first take) the style's
    /// with the background picked for the project.
    var currentEffects: MixEffects {
        if let e = displayedSnapshot?.effects { return e }
        var e = project.startingEffects ?? project.style.defaultEffects
        e.background = project.startingBackground ?? BackgroundSound()
        return e
    }

    /// Before the first take the background is kept on the project; after, in the version.
    func setBackground(_ background: BackgroundSound) {
        if currentIndex == nil {
            project.startingBackground = background
            persist()
        } else {
            var e = project.currentSnapshot?.effects ?? currentEffects
            e.background = background
            setEffects(e)
        }
    }

    // MARK: The Mixer

    /// The Mixer shows under the song's rows, or on the iPhone in their place. It and the piano roll are never open together.
    private(set) var isMixerOpen = false
    /// The Mixer asked for the song's own mix: the Sound tab scrolls to it and turns this off.
    var wantsSongMix = false
    /// How many Mixers are on screen: while there is one, meters and waves are kept up to date.
    /// Two for a moment when the Duo opens or closes, as the new layout comes before the old goes.
    @ObservationIgnored private var mixersOnScreen = 0 { didSet { audio.isMetering = isMetering } }
    var isMetering: Bool { mixersOnScreen > 0 }
    func mixerAppeared() { mixersOnScreen += 1 }
    func mixerDisappeared() {
        mixersOnScreen = max(mixersOnScreen - 1, 0)
        if mixersOnScreen == 0 { stopListeningAside() }   // left for another screen: the whole song again
    }

    /// Not under the tutorial, whose steps point at the notes.
    var canOpenMixer: Bool { writingBlocker == nil }

    func openMixer() {
        guard canOpenMixer, !isMixerOpen else { return }
        if isPianoRollOpen { closeEditor() }
        sectionSelection = nil
        resetMixUndo()
        mixOnOpening = mixState
        isMixerOpen = true
        MixerInvitation.shared.answer()
    }

    func closeMixer() {
        guard isMixerOpen else { return }
        closeInstrument()
        endCompare()
        isMixerOpen = false
        resetMixUndo()
    }

    func showSongMix() {
        closeInstrument()   // the open Duo shows the song's mix in the page's place
        inspectorTab = .sound
        wantsSongMix = true
    }

    // MARK: One instrument's page

    /// The instrument whose page is open in the Mixer, nil on the channels (and when a version
    /// without it is shown).
    var mixerTrack: TrackID? {
        guard isMixerOpen, let id = openInstrumentID, displayedSnapshot?.hasTrack(id) == true else { return nil }
        return id
    }
    private var openInstrumentID: TrackID?
    /// The iPhone and the Duo show "Shape It Yourself" on a page after the instrument's.
    var isShapingSound = false
    /// The instruments as they sounded when the page opened, for Compare.
    private var tracksOnOpening: [TrackID: Track] = [:]
    /// The whole band as it was when the Mixer opened, for Compare on the channels.
    private var mixOnOpening: MixState?
    /// Compare: the instrument is heard as it was when its page opened or, on the channels, the
    /// whole band as it was when the Mixer did. Never saved or exported.
    private(set) var isComparing = false
    /// Hear Alone: only the open instrument is heard, whatever Mute and Solo say. Never saved.
    private(set) var isHearingAlone = false

    /// Opens an instrument's page, from the Mixer or straight from the notes.
    func openInstrument(_ id: TrackID) {
        guard displayedSnapshot?.hasTrack(id) == true else { return }
        openMixer()
        guard isMixerOpen, openInstrumentID != id else { return }
        if mixerTrack == nil {
            tracksOnOpening = [:]
            for var track in displayedSnapshot?.tracks ?? [] { track.notes = []; tracksOnOpening[track.id] = track }
        }
        stopPhrase()
        endCompare()
        openInstrumentID = id
        selectTrack(id)
        if isHearingAlone { pushMixToAudio() }   // it follows to the next instrument
    }

    func closeInstrument() {
        guard openInstrumentID != nil else { return }
        stopListeningAside()
        openInstrumentID = nil
        isShapingSound = false
    }

    private func stopListeningAside() {
        stopPhrase()
        guard isComparing || isHearingAlone else { return }
        isComparing = false
        isHearingAlone = false
        pushMixToAudio()
    }

    /// Whether there is a change to compare with.
    var canCompare: Bool {
        guard let snapshot = displayedSnapshot else { return false }
        if let id = mixerTrack { return tracksOnOpening[id].map { !Self.soundsLike($0, snapshot.track(id)) } ?? false }
        return isMixerOpen && mixBlocker == nil && snapshot.tracks.contains { now in
            trackOnOpening(now.id).map { !Self.soundsLike($0, now) || $0.volume != now.volume } ?? false
        }
    }
    private static func soundsLike(_ a: Track, _ b: Track) -> Bool { a.sound == b.sound && a.effects == b.effects }
    private func trackOnOpening(_ id: TrackID) -> Track? { mixOnOpening?.tracks.first { $0.id == id } }
    /// The track Compare plays in this one's place.
    private func comparedTrack(_ id: TrackID) -> Track? {
        guard isComparing else { return nil }
        guard let open = mixerTrack else { return trackOnOpening(id) }
        return id == open ? tracksOnOpening[id] : nil
    }
    func toggleCompare() {
        guard isComparing || canCompare else { return }
        isComparing.toggle()
        pushMixToAudio()
        if let id = mixerTrack { playPhrase(of: id) } else if !isPlaying { play() }
    }
    func toggleHearAlone() {
        guard mixerTrack != nil else { return }
        isHearingAlone.toggle()
        pushMixToAudio()
    }

    /// A mix Talk plays instead of the song's own: with or without an effect, before or after a
    /// plan. Never saved or exported; any change to the mix ends it.
    private(set) var talkMix: MixState?
    /// The instrument speaking in a Band Meeting: the other lanes step back.
    var spotlight: TrackID?
    func isAside(_ id: TrackID) -> Bool { spotlight != nil && spotlight != id }

    /// Plays the song with another mix; nil goes back to the song's own.
    func hearInTalk(_ mix: MixState?) {
        guard talkMix != mix else { return }
        guard let snapshot = displayedSnapshot else { talkMix = nil; return }
        let old = heard(snapshot).effects
        talkMix = mix
        let new = heard(snapshot).effects
        // Wobble and pump are written into the song as it is loaded.
        if old.wobble != new.wobble || old.pump != new.pump { loadIntoAudio(snapshot, resumeIfPlaying: isPlaying) }
        else { pushMixToAudio() }
    }

    // MARK: The tutorial's own ways of hearing a change

    /// In the tutorial, what Talk changes in the mix is heard from the next bar on.
    @ObservationIgnored var changesOnTheBar = false
    /// Such a change is made, and not heard yet.
    private(set) var changeIsComing = false
    @ObservationIgnored private var coming: Task<Void, Never>?
    /// The lanes that light up for a moment, because Talk changed them.
    private(set) var flashing: Set<TrackID> = []

    /// Makes Talk's changes: heard at once or, in the tutorial, from the next bar on. The lanes they
    /// are in light up as they are heard.
    func hearTalkChange(_ change: () -> ChatOutcome) -> ChatOutcome {
        let waits = changesOnTheBar && isPlaying
        if waits { changeIsComing = true }
        let outcome = change()
        let heard = outcome.realChanges.filter { $0.kind == .mix && $0.action != .rename && $0.asked == nil }   // a part has its mark
        let lanes = heard.contains { $0.track == nil } ? displayedSnapshot?.tracks.map(\.id) ?? [] : heard.compactMap(\.track)
        coming?.cancel()
        coming = Task { [weak self] in
            if waits, let self {
                let grid = self.displayedSnapshot?.beatGrid
                try? await Task.sleep(for: .seconds(CelebrationChime.untilNextBeat(at: self.audio.position, grid: grid.map { BeatGrid(bpm: $0.bpm / 4, offset: $0.offset) })))
            }
            guard !Task.isCancelled, let self else { return }
            if self.changeIsComing {
                self.changeIsComing = false
                self.pushMixToAudio()
            }
            self.flashing = Set(lanes)
            try? await Task.sleep(for: .milliseconds(180))
            if !Task.isCancelled { self.flashing = [] }
        }
        return outcome
    }

    /// The part of the song Talk changed last, framed on its lanes until something else happens.
    private(set) var talkMark: TalkMark?
    @ObservationIgnored private var unmarking: Task<Void, Never>?

    func markTalkChange(_ outcome: ChatOutcome?) {
        unmarking?.cancel()
        talkMark = nil
        let parts = outcome?.realChanges.filter { $0.kind == .mix && $0.asked?.part != nil } ?? []
        guard let first = parts.first, let range = first.asked?.part, let text = first.after, let song = displayedSnapshot else { return }
        // Several instruments in one message share the part; the words are said once per kind of change.
        let same = parts.filter { $0.asked?.part == range && $0.after == text }
        talkMark = TalkMark(tracks: same.contains { $0.track == nil } ? Set(song.tracks.filter { !$0.isMuted }.map(\.id)) : Set(same.compactMap(\.track)), range: range, text: text)
        let shown = timeline
        if range.lowerBound < shown.start || range.lowerBound >= shown.end(duration: duration) { scrollTimeline(by: range.lowerBound - shown.start) }
        unmarking = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { self?.talkMark = nil }
        }
    }

    /// The rest of the band while the tutorial's note is moved: at half, so the note is heard.
    private(set) var bandLevel = 1.0
    @ObservationIgnored private var stepping: Task<Void, Never>?

    private func stepBand(to level: Double, whenHeard note: Note? = nil) {
        stepping?.cancel()
        guard bandLevel != level || note != nil else { return }
        stepping = Task { [weak self] in
            // The note plays in its place once first.
            var last = self?.position ?? 0
            let start = ContinuousClock.now
            while let note, let self, self.isPlaying, ContinuousClock.now - start < .seconds(12) {
                let end = note.start + min(note.duration, 1), now = self.position
                if last < end, now >= end, now < end + 1 { break }
                last = now
                try? await Task.sleep(for: .milliseconds(30))
                guard !Task.isCancelled else { return }
            }
            let from = self?.bandLevel ?? 1
            for i in 1...6 {
                guard !Task.isCancelled, let self else { return }
                self.bandLevel = from + (level - from) * Double(i) / 6
                self.pushMixToAudio()
                try? await Task.sleep(for: .milliseconds(25))
            }
        }
    }
    private func letBandBack() { stepBand(to: 1) }

    /// The mix as it is heard now: the song's own, but for Compare, Hear Alone and Talk.
    func heard(_ snapshot: SongSnapshot) -> SongSnapshot {
        var snapshot = snapshot
        talkMix?.apply(to: &snapshot)
        if bandLevel < 1 {
            for i in snapshot.tracks.indices where snapshot.tracks[i].id != editingTrack { snapshot.tracks[i].volume *= bandLevel }
        }
        guard isComparing || isHearingAlone else { return snapshot }
        let open = mixerTrack
        for i in snapshot.tracks.indices {
            let id = snapshot.tracks[i].id
            if isHearingAlone, let open { snapshot.tracks[i].isSoloed = id == open }
            guard let before = comparedTrack(id) else { continue }
            snapshot.tracks[i].sound = before.sound
            snapshot.tracks[i].effects = before.effects
            if open == nil { snapshot.tracks[i].volume = before.volume }
        }
        return snapshot
    }

    /// The sound an instrument is heard with; nil: as recorded.
    func shownSound(_ id: TrackID) -> TrackSound? {
        shownTrack(id)?.sound
    }
    func shownEffects(_ id: TrackID) -> TrackEffects { shownTrack(id)?.effects ?? TrackEffects() }
    func shownVolume(_ id: TrackID) -> Double { shownTrack(id)?.volume ?? 1 }
    private func shownTrack(_ id: TrackID) -> Track? {
        comparedTrack(id) ?? displayedSnapshot?.track(id)
    }
    /// The saved sound an instrument has, if any.
    func savedSound(_ id: TrackID) -> SavedSound? {
        shownTrack(id).flatMap { track in store.savedSounds.first { $0.matches(track) } }
    }
    /// "Felt", the name it was saved under, or what it is made of: "Felt + Glass".
    func soundName(_ id: TrackID) -> String {
        if let saved = savedSound(id) { return saved.name }
        guard let sound = shownSound(id) else { return localizedName("Natural") }
        return sound.title(for: id)
    }
    /// The same with room for a few words: "Mostly Felt, a little Glass".
    func soundDescription(_ id: TrackID) -> String {
        savedSound(id)?.name ?? (shownSound(id) ?? TrackSound()).description(for: id)
    }

    /// A ready-made sound takes the place of everything set before. One step of undo.
    func pickSound(_ sound: ReadyMadeSound, for id: TrackID) {
        change(to: TrackSound(sound), for: id)
        playPhrase(of: id)
    }

    /// The next ready-made sound, or the one before; from anywhere else on the pad, from the nearest.
    func stepSound(_ way: Int, for id: TrackID) {
        let sounds = ReadyMadeSound.all(for: id), now = shownSound(id) ?? TrackSound()
        guard !sounds.isEmpty else { return }
        let weights = ReadyMadeSound.weights(at: now.pad)
        let nearest = weights.indices.max { weights[$0] < weights[$1] } ?? 0
        pickSound(sounds[(nearest + way + sounds.count) % sounds.count], for: id)
    }

    /// The band sound every instrument has, if they all have the same one.
    var bandSound: BandSound? {
        guard let tracks = displayedSnapshot?.tracks, !tracks.isEmpty else { return nil }
        return BandSound.all.first { band in tracks.allSatisfy { shownSound($0.id) == band.sound(for: $0.id) } }
    }
    /// Gives every instrument its sound of this kind, in place of any set before; levels and
    /// effects stay. One step of undo. A stopped song plays, so it is heard at once.
    func pickBandSound(_ band: BandSound) {
        guard mixBlocker == nil, displayedSnapshot != nil else { return }
        change(to: band)
        stopPhrase()
        if !isPlaying { play() }
    }
    func change(to band: BandSound) {
        guard mixBlocker == nil, let ids = displayedSnapshot?.trackIDs else { return }
        endCompare()
        endMixGesture()
        mutateCurrentTracks(Set(ids)) { $0.sound = band.sound(for: $0.id) }
        endMixGesture()
        soundFound()
    }
    /// The Explore card's mission: a sound changed in the Mixer, not only the Mixer opened.
    private func soundFound() { if isMixerOpen { explore.tick(.mixer) } }
    /// (A test has its own.)
    @ObservationIgnored var explore = Explore.shared

    /// Moves the instrument on its Character pad; what was set by hand stays. Between
    /// `beginMixGesture` and `endMixGesture` it is one step of undo. Near a ready-made sound it
    /// lands on it.
    func movePad(to place: TrackSound.Place, for id: TrackID) {
        guard mixBlocker == nil else { return }
        var sound = displayedSnapshot?.track(id).sound ?? TrackSound()
        sound.pad = ReadyMadeSound.settled(place, for: id)
        endCompare()
        setSound(sound == TrackSound() ? nil : sound, for: id)
        if !isHearingPhrase { playPhrase(of: id) }
    }

    /// Somewhere else on the pad, never at its edges. One step of undo.
    func surprise(_ id: TrackID) {
        let now = (displayedSnapshot?.track(id).sound ?? TrackSound()).pad
        var place = now
        while hypot(place.x - now.x, place.y - now.y) < 0.25 {
            place = TrackSound.Place(x: .random(in: 0.15...0.85), y: .random(in: 0.15...0.85))
        }
        change(to: TrackSound(pad: ReadyMadeSound.settled(place, for: id)), for: id)
        playPhrase(of: id)
    }

    // MARK: Shape It Yourself

    /// What a control is at, by hand or by the pad.
    func value(of control: SoundControl, for id: TrackID) -> Double {
        (shownSound(id) ?? TrackSound()).values(for: id)[control]
    }
    /// What the pad alone has it at.
    func padValue(of control: SoundControl, for id: TrackID) -> Double {
        TrackSound(pad: (shownSound(id) ?? TrackSound()).pad).values(for: id)[control]
    }
    func isSetByHand(_ control: SoundControl, for id: TrackID) -> Bool { shownSound(id)?[control] != nil }

    /// Sets controls by hand; nil, or the value the pad has anyway, gives one back to the pad.
    func setControls(_ values: [SoundControl: Double?], for id: TrackID) {
        guard mixBlocker == nil else { return }
        setSound(sound(of: id, setting: values), for: id)
        if !isHearingPhrase { playPhrase(of: id) }
    }
    /// The instrument's sound with these controls set, as `setSound` takes it.
    func sound(of id: TrackID, setting values: [SoundControl: Double?]) -> TrackSound? {
        var sound = displayedSnapshot?.track(id).sound ?? TrackSound()
        let pad = TrackSound(pad: sound.pad).values(for: id)
        for (control, value) in values {
            let value = value.map { min(max($0, control.range.lowerBound), control.range.upperBound) }
            sound[control] = value == pad[control] ? nil : value
        }
        return sound == TrackSound() ? nil : sound
    }

    /// Warmth, Grit, Echo, Reverb and Pan, heard like the controls above.
    func changeEffects(of id: TrackID, _ body: (inout TrackEffects) -> Void) {
        guard mixBlocker == nil, var effects = displayedSnapshot?.track(id).effects else { return }
        body(&effects)
        setTrackEffects(effects, for: id)
        if !isHearingPhrase { playPhrase(of: id) }
    }

    func defaultEffects(of id: TrackID) -> TrackEffects { project.style.defaultTrackEffects[id] ?? TrackEffects() }

    // MARK: My Sounds

    /// Whether there is something to save: not a ready-made sound, nor one saved already.
    func canSaveSound(_ id: TrackID) -> Bool {
        guard mixBlocker == nil, let track = displayedSnapshot?.track(id), savedSound(id) == nil else { return false }
        var effects = track.effects, usual = defaultEffects(of: id)
        effects.pan = 0; usual.pan = 0
        return effects != usual || (track.sound.map { $0.readyMade(for: id) == nil } ?? false)
    }
    /// "My Sound 2": the first of these names that isn't taken.
    func suggestedSoundName(_ id: TrackID) -> String {
        let taken = Set(store.savedSounds(for: id).map(\.name))
        return (1...).lazy.map { L("My Sound \($0)") }.first { !taken.contains($0) }!
    }
    func saveSound(_ id: TrackID, as name: String) {
        guard canSaveSound(id), let track = displayedSnapshot?.track(id) else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        store.add(SavedSound(name: name.isEmpty ? suggestedSoundName(id) : name, of: track))
    }
    func pick(_ saved: SavedSound) {
        change(to: saved)
        playPhrase(of: saved.track)
    }
    func change(to saved: SavedSound) {
        guard mixBlocker == nil else { return }
        endCompare()
        endMixGesture()
        mutateCurrentTrack(saved.track) {
            let pan = $0.effects.pan
            $0.sound = saved.sound
            $0.effects = saved.effects
            $0.effects.pan = pan
        }
        endMixGesture()
    }

    func change(to sound: TrackSound, for id: TrackID) {
        guard mixBlocker == nil else { return }
        endCompare()
        endMixGesture()   // however quickly they follow each other, each is a step
        setSound(sound == TrackSound() ? nil : sound, for: id)
        endMixGesture()
    }
    func endCompare() {
        guard isComparing else { return }
        isComparing = false
        pushMixToAudio()
    }

    /// While the song is stopped, a few of the part's own notes let a sound be heard.
    private(set) var isHearingPhrase = false
    @ObservationIgnored private var phrase: Task<Void, Never>?
    /// Something can be heard: the song, or a phrase of it.
    var isSounding: Bool { isPlaying || isHearingPhrase }

    private func playPhrase(of id: TrackID) {
        stopPhrase()
        guard !isPlaying, let track = displayedSnapshot?.track(id) else { return }   // playing, it is heard anyway
        let notes = Self.phrase(of: track.notes, from: position)
        guard !notes.isEmpty else { return }
        isHearingPhrase = true
        phrase = Task { [weak self] in
            var now = 0.0
            for note in notes {
                try? await Task.sleep(for: .seconds(note.start - now))
                guard !Task.isCancelled, let self else { return }
                now = note.start
                previewNote(pitch: note.pitch, velocity: note.velocity, track: id, length: min(max(note.duration, 0.15), 1.2))
            }
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { self?.isHearingPhrase = false }
        }
    }
    private func stopPhrase() {
        phrase?.cancel()
        phrase = nil
        if isHearingPhrase { isHearingPhrase = false }
    }

    /// About two seconds of a part from the playhead on (from the start past its last note), the
    /// first note at 0.
    nonisolated static func phrase(of notes: [Note], from position: Double) -> [Note] {
        let sorted = notes.sorted { $0.start < $1.start }
        guard let first = sorted.first(where: { $0.start >= position - 0.05 }) ?? sorted.first else { return [] }
        return sorted.filter { $0.start >= first.start && $0.start < first.start + 2 }.prefix(24).map {
            var note = $0
            note.start -= first.start
            return note
        }
    }

    // MARK: The Mixer's undo

    /// The changes made in the Mixer since it opened (most recent last), and the ones undone.
    /// They belong to the version they were made on: with another one current they don't apply.
    private(set) var mixUndoStack: [MixStep] = []
    private(set) var mixRedoStack: [MixStep] = []
    @ObservationIgnored private var mixStepsVersion: Version.ID?
    @ObservationIgnored private var isInMixGesture = false
    /// This drag has its step already: whatever else it moves belongs to it.
    @ObservationIgnored private var mixGestureHasStep = false
    /// Until when another change of the same kind belongs to the last step. (Sliders outside the
    /// Mixer don't say when a drag ends.)
    @ObservationIgnored private var mixStepGrowsUntil = Date.distantPast
    static let maxMixUndoSteps = 200

    var canUndoMix: Bool { isMixerOpen && mixBlocker == nil && !mixUndoStack.isEmpty && mixStepsVersion == project.currentVersionID }
    var canRedoMix: Bool { isMixerOpen && mixBlocker == nil && !mixRedoStack.isEmpty && mixStepsVersion == project.currentVersionID }

    private var mixState: MixState? { project.currentSnapshot.map(MixState.init) }

    /// Changes until `endMixGesture()` (one drag) undo as a single step.
    func beginMixGesture() { isInMixGesture = true; mixGestureHasStep = false; mixStepGrowsUntil = .distantPast }
    func endMixGesture() { isInMixGesture = false; mixStepGrowsUntil = .distantPast }

    private func recordMix(from before: MixState?) {
        guard isMixerOpen, let before, let after = mixState, let change = MixChange(from: before, to: after) else { return }
        if mixStepsVersion != project.currentVersionID {
            mixUndoStack = []; mixRedoStack = []
            mixGestureHasStep = false
            mixStepsVersion = project.currentVersionID
        }
        if isInMixGesture, mixGestureHasStep, let step = mixUndoStack.last {
            mixUndoStack[mixUndoStack.count - 1].change = MixChange(from: step.state, to: after) ?? step.change
            return
        }
        mixGestureHasStep = isInMixGesture
        let grows = change.isGradual && mixUndoStack.last?.change == change && mixRedoStack.isEmpty && mixStepGrowsUntil > .now
        if !grows {
            mixUndoStack.append(MixStep(state: before, change: change))
            if mixUndoStack.count > Self.maxMixUndoSteps { mixUndoStack.removeFirst() }
            mixRedoStack = []
        }
        mixStepGrowsUntil = isInMixGesture ? .distantFuture : .now.addingTimeInterval(0.8)
    }

    private func undoMix() {
        guard canUndoMix, let now = mixState, let step = mixUndoStack.popLast() else { return }
        mixRedoStack.append(MixStep(state: now, change: step.change))
        restore(step.state)
    }

    private func redoMix() {
        guard canRedoMix, let now = mixState, let step = mixRedoStack.popLast() else { return }
        mixUndoStack.append(MixStep(state: now, change: step.change))
        restore(step.state)
    }

    private func restore(_ mix: MixState) {
        guard let vi = currentIndex else { return }
        endCompare()
        endMixGesture()
        let old = project.versions[vi].snapshot.effects
        mix.apply(to: &project.versions[vi].snapshot)
        if var take = writingTake { mix.apply(to: &take); writingTake = take }
        persist()
        pushMixToAudio()
        if old.wobble != mix.effects.wobble || old.pump != mix.effects.pump { scheduleTapeReload() }
    }

    private func resetMixUndo() {
        mixUndoStack = []
        mixRedoStack = []
        endMixGesture()
    }

    private func pushMixToAudio() {
        guard !changeIsComing else { return }
        if let snapshot = displayedSnapshot { audio.applyMix(of: heard(snapshot)) }
    }

    // MARK: Project-level settings

    /// The model for a newly picked style starts loading at once (`prepare`), not inside Generate.
    func setStyle(_ style: MusicStyle) {
        if style != project.style {
            generator.prepare(style: style)
            project.startingEffects = nil   // it was the other style's mix
            project.mood = nil
        }
        project.style = style
        persist()
    }
    func setMood(_ mood: ScenePreset) { project.mood = mood.name; persist() }
    func setModel(_ model: NoteModel) { project.model = model; persist() }
    func setLength(_ seconds: Double) { project.lengthSeconds = seconds; persist() }
    func setBusyness(_ value: Double) { project.busyness = min(max(value, 0), 1); persist() }
    func setNoteLength(_ value: Double) { project.noteLength = min(max(value, 0), 1); persist() }
    /// `nil` (Auto) detects the key from the song; a name from `MusicKey.names` pins it.
    func setKey(_ name: String?) { project.key = name; persist() }
    func setStrictKey(_ strict: Bool) { project.strictKey = strict; persist() }
    /// nil (Auto) lets the server detect the tempo; a BPM in `Project.tempoRange` pins it.
    func setTempo(_ bpm: Double?) {
        project.tempo = bpm.map { min(max($0.rounded(), Project.tempoRange.lowerBound), Project.tempoRange.upperBound) }
        persist()
    }
    func setGroove(_ value: Double) { project.groove = min(max(value, 0), 1); persist() }
    func setDynamics(_ value: Double) { project.dynamics = min(max(value, 0), 1); persist() }

    /// The tempo to show: the chosen one, or on Auto the one detected for the current song.
    var displayedTempo: Double? { project.tempo ?? project.currentSnapshot?.tempo }

    /// What to show next to the Key menu: the detected key when Auto and there is a current
    /// song to have detected one from, otherwise nothing.
    var displayedKey: String? { project.key ?? project.currentSnapshot?.detectedKey }

    func pinSeed(_ seed: UInt32) { project.pinnedSeed = seed; persist() }
    func clearPinnedSeed() { project.pinnedSeed = nil; persist() }
    func copySeedToPasteboard() {
        guard let seed = displaySeed else { return }
        Pasteboard.copy(String(seed))
    }

    func rename(to name: String) {
        project.name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? project.name : name.trimmingCharacters(in: .whitespacesAndNewlines)
        persist()
    }

    private func persist() {
        guard !isDiscarded else { return }
        store.update(project)
    }

    // MARK: Changes made in the library

    /// Takes over what the library changed while the song is live: its name, its folder and
    /// whether it is deleted. Otherwise the next save here would put the old ones back.
    func adoptLibraryChanges(from stored: Project) {
        project.name = stored.name
        project.folderID = stored.folderID
        project.deletedAt = stored.deletedAt
        project.modifiedAt = stored.modifiedAt
    }

    /// The person is changing the notes, or the model is: a longer copy must not land under that.
    var isChangingNotes: Bool { isPianoRollOpen || isGeneratorBusy }

    /// The Radio wrote more of this song, saved while it was being written: `longer` is this
    /// project with only that added. Playback carries on where it is.
    func adoptLongerSong(_ longer: Project) {
        guard !isDiscarded else { return }
        project = longer
        persist()
        if let snapshot = project.currentSnapshot { loadIntoAudio(snapshot, resumeIfPlaying: true) }
    }

    /// The song was deleted: this view model stops for good and saves nothing more, even if a
    /// write it cancelled still answers. Opening the song again makes a new one from the library.
    func discard() {
        teardown()
        isDiscarded = true
    }
    @ObservationIgnored private var isDiscarded = false

    // MARK: Pictures (not versioned)

    /// The song's sleeve picture or cover photo, decoded (nil = none).
    func image(_ role: ProjectImageRole) -> CGImage? { store.image(project.image(role), of: project.id) }

    /// Sets the sleeve picture or cover photo from image data (any format the system reads).
    func setImage(_ data: Data, for role: ProjectImageRole) throws {
        let file = try store.saveImage(data, role: role, for: project.id)
        let old = project.image(role)
        project.setImage(file, for: role)
        persist()
        if let old { store.deleteImage(old, of: project.id) }
    }

    /// The song's one picture (on its sleeve and its library card): its own, else its mood's.
    var picture: CGImage? { store.cover(of: project) }

    /// Sets the song's picture from image data. An older cover photo goes with it, so only the
    /// new picture is shown.
    func setPicture(_ data: Data) throws {
        try setImage(data, for: .sleeve)
        removeImage(.cover)
    }

    /// Back to the mood's picture, or the style's art.
    func removePicture() {
        removeImage(.sleeve)
        removeImage(.cover)
    }

    func removeImage(_ role: ProjectImageRole) {
        guard let old = project.image(role) else { return }
        project.setImage(nil, for: role)
        persist()
        store.deleteImage(old, of: project.id)
    }

    // MARK: Piano-roll editing session

    /// Sounds a note through the track's instrument and effects, for auditioning while editing.
    func previewNote(pitch: Int, velocity: Int, track: TrackID, length: Double = 0.35) {
        if !audio.engine.isRunning { try? takeAudioSession() }
        audio.preview(pitch: pitch, velocity: velocity, track: track, length: length)
        lastPreview = (pitch, velocity, track, length, .now.addingTimeInterval(length))
    }
    /// The note sounded last, and until when.
    @ObservationIgnored private var lastPreview: (pitch: Int, velocity: Int, track: TrackID, length: Double, until: Date)?

    func openEditor(for track: TrackID) {
        guard writingTake == nil else { return }   // a take still being written isn't edited
        guard noteEditBlocker(for: track) == nil else { return }
        if isPianoRollOpen {
            if editingTrack == track { return }   // already editing it: keep the session and its undo steps
            closeEditor()                         // another track: that session becomes its version first
        }
        closeMixer()
        editingTrack = track
        editingSnapshotBeforeSession = project.currentSnapshot
        isPianoRollOpen = true
        selectedTrack = track
        selectedNoteIDs = []
        resetNoteUndo()
    }

    func closeEditor() {
        commitEditingSession()
        isPianoRollOpen = false; editingTrack = nil; selectedNoteIDs = []; editingSnapshotBeforeSession = nil
        resetNoteUndo()
    }

    /// Makes the open roll's edits so far a version (nothing without any). The roll stays open,
    /// with its undo steps.
    func commitEditingSession() {
        guard let track = editingTrack, let before = editingSnapshotBeforeSession,
              let after = project.currentSnapshot, before.track(track).notes != after.track(track).notes else { return }
        // The notes were edited in place on the current version's snapshot as the user worked;
        // put that version back as it was, and add the edited song as one new version on top,
        // so Undo after closing steps back to the notes from before the session.
        if let vi = currentIndex, let ti = project.versions[vi].snapshot.tracks.firstIndex(where: { $0.id == track }) {
            project.versions[vi].snapshot.tracks[ti].notes = before.track(track).notes
        }
        appendVersion(kind: .noteEdit(track), changed: [track], snapshot: after)
    }

    /// Replaces one track's notes during an editing session, without creating a version yet
    /// (that happens once, in `closeEditor()`). Each call is one step on the session's undo
    /// stack, unless it falls inside `beginNoteGesture()` … `endNoteGesture()`: then only the
    /// drawing follows, and the player gets the notes once, when the gesture ends.
    func updateEditingNotes(_ notes: [Note], for track: TrackID) {
        let notes = inTutorialKey(notes)
        guard noteEditBlocker(for: track) == nil, let vi = currentIndex else { return }
        guard let ti = project.versions[vi].snapshot.tracks.firstIndex(where: { $0.id == track }) else { return }
        let before = project.versions[vi].snapshot.tracks[ti].notes
        guard before != notes else { return }
        if isPianoRollOpen, track == editingTrack, !(isInNoteGesture && gestureRecorded) {
            recordNoteUndo(NoteEditStep(notes: before, selection: selectedNoteIDs))
            gestureRecorded = isInNoteGesture
        }
        setEditingNotes(notes, vi: vi, ti: ti)
        if isPianoRollOpen, track == editingTrack { nameUndoAction() }
        if !isInNoteGesture { onNoteEdit?() }
    }

    /// `notes` with the tutorial's note moved on to the nearest note of the song's key. During a
    /// drag it goes by where the drag began, so holding still never makes it jump back and forth.
    func inTutorialKey(_ notes: [Note]) -> [Note] {
        guard let id = tutorialNoteID, let key = tutorialKeyNotes, let i = notes.firstIndex(where: { $0.id == id }),
              let from = (isInNoteGesture ? tutorialPitchBeforeGesture : nil) ?? editingNotes.first(where: { $0.id == id })?.pitch
        else { return notes }
        var notes = notes
        notes[i].pitch = TutorialNote.inKey(notes[i].pitch, from: from, of: key)
        return notes
    }

    private func setEditingNotes(_ notes: [Note], vi: Int, ti: Int) {
        project.versions[vi].snapshot.tracks[ti].notes = notes
        persist()
        if isInNoteGesture { needsAudioLoad = true; return }
        loadIntoAudio(project.versions[vi].snapshot, resumeIfPlaying: isPlaying)
    }

    /// Notes changed during a gesture and the player still has the old ones. (Each load stops the
    /// engine and rebuilds every track, far too much for every step of a drag.)
    @ObservationIgnored private var needsAudioLoad = false

    /// Gives the player the notes of the gesture that just ended.
    private func loadGestureEdits() {
        guard needsAudioLoad, let snapshot = displayedSnapshot else { return }
        loadIntoAudio(snapshot, resumeIfPlaying: isPlaying)
        // The load cut off a note still being auditioned (a quick drag): sound it again.
        if let p = lastPreview, p.until > .now {
            previewNote(pitch: p.pitch, velocity: p.velocity, track: p.track, length: p.length)
        }
    }

    // MARK: Note-level undo (inside one piano-roll session)

    /// The notes of the track being edited, and which were selected, at one point in the session.
    struct NoteEditStep: Equatable {
        var notes: [Note]
        var selection: Set<Note.ID>
    }

    /// Before-states of the edits made since the roll opened (most recent last), and the ones
    /// undone since the last edit. Both are cleared when the roll opens or closes: once closed,
    /// the whole session is one version and Undo steps through versions again.
    private(set) var noteUndoStack: [NoteEditStep] = []
    private(set) var noteRedoStack: [NoteEditStep] = []
    private(set) var isInNoteGesture = false
    private var gestureRecorded = false
    static let maxNoteUndoSteps = 200

    /// The window's undo manager, while a roll is open, so the Edit menu, the iPad hardware
    /// keyboard and the iPhone's shake / three-finger undo walk this same stack.
    @ObservationIgnored private weak var undoManager: UndoManager?

    var canUndoNoteEdit: Bool { isPianoRollOpen && !noteUndoStack.isEmpty }
    var canRedoNoteEdit: Bool { isPianoRollOpen && !noteRedoStack.isEmpty }
    var noteUndoTitle: String? {
        guard canUndoNoteEdit, let step = noteUndoStack.last else { return nil }
        return Self.describeNoteChange(from: step.notes, to: editingNotes)
    }
    var noteRedoTitle: String? {
        guard canRedoNoteEdit, let step = noteRedoStack.last else { return nil }
        return Self.describeNoteChange(from: editingNotes, to: step.notes)
    }

    private var editingNotes: [Note] {
        guard let track = editingTrack else { return [] }
        return project.currentSnapshot?.track(track).notes ?? []
    }

    /// Edits until `endNoteGesture()` (one drag, one slider pull) undo as a single step.
    /// Calling it again inside the same gesture (a drawn note that is then stretched) keeps it one step.
    func beginNoteGesture() {
        guard !isInNoteGesture else { return }
        isInNoteGesture = true; gestureRecorded = false
        tutorialPitchBeforeGesture = editingNotes.first { $0.id == tutorialNoteID }?.pitch
        if tutorialNoteID != nil { stepBand(to: 0.5) }
    }
    func endNoteGesture() {
        let changed = isInNoteGesture && gestureRecorded
        isInNoteGesture = false; gestureRecorded = false
        loadGestureEdits()
        if let id = tutorialNoteID { stepBand(to: 1, whenHeard: changed ? editingNotes.first { $0.id == id } : nil) }
        if changed { onNoteEdit?() }
    }

    /// Hands the window's undo manager to the open roll's undo stack (the roll views call this
    /// when they appear). Steps already made are registered with it, so the menu can undo them.
    func attachUndoManager(_ manager: UndoManager?) {
        guard manager !== undoManager else { return }
        undoManager?.removeAllActions(withTarget: undoTarget)
        undoManager = manager
        guard let manager, isPianoRollOpen else { return }
        for _ in noteUndoStack { registerUndoAction(with: manager) }
        nameUndoAction()
    }

    func undoNoteEdit() {
        guard canUndoNoteEdit else { return }
        // Through the undo manager when there is one, so it stays in step for the Edit menu and
        // shake-to-undo; it calls back into `applyNoteUndo()`.
        if let undoManager, undoManager.canUndo, !undoManager.isUndoing, !undoManager.isRedoing {
            undoManager.undo()
        } else {
            applyNoteUndo()
        }
    }

    func redoNoteEdit() {
        guard canRedoNoteEdit else { return }
        if let undoManager, undoManager.canRedo, !undoManager.isUndoing, !undoManager.isRedoing {
            undoManager.redo()
        } else {
            applyNoteRedo()
        }
    }

    private func recordNoteUndo(_ step: NoteEditStep) {
        noteUndoStack.append(step)
        if noteUndoStack.count > Self.maxNoteUndoSteps { noteUndoStack.removeFirst() }
        noteRedoStack.removeAll()
        if let undoManager { registerUndoAction(with: undoManager) }
    }

    /// The undo manager's target (it calls back by selector and doesn't retain it, so the model does).
    @ObservationIgnored private lazy var undoTarget = NoteUndoTarget(model: self)

    /// Names the top undo step for the Edit menu ("Undo Move Notes"). Only when the manager has
    /// one: naming with nothing to undo raises an Objective-C exception.
    private func nameUndoAction() {
        guard let undoManager, undoManager.canUndo, !undoManager.isUndoing, !undoManager.isRedoing,
              let title = noteUndoTitle else { return }
        undoManager.setActionName(title)
    }

    private func registerUndoAction(with manager: UndoManager) {
        manager.registerUndo(withTarget: undoTarget, selector: #selector(NoteUndoTarget.undoNoteEdit), object: nil)
    }
    private func registerRedoAction(with manager: UndoManager) {
        manager.registerUndo(withTarget: undoTarget, selector: #selector(NoteUndoTarget.redoNoteEdit), object: nil)
    }

    fileprivate func performNoteUndoFromManager() { applyNoteUndo() }
    fileprivate func performNoteRedoFromManager() { applyNoteRedo() }

    private func applyNoteUndo() {
        guard isPianoRollOpen, let step = noteUndoStack.popLast() else { return }
        endNoteGesture()
        let title = Self.describeNoteChange(from: step.notes, to: editingNotes)
        noteRedoStack.append(NoteEditStep(notes: editingNotes, selection: selectedNoteIDs))
        restore(step)
        if let undoManager {   // registered while undoing, so it lands on the redo stack
            registerRedoAction(with: undoManager)
            undoManager.setActionName(title)
        }
    }

    private func applyNoteRedo() {
        guard isPianoRollOpen, let step = noteRedoStack.popLast() else { return }
        endNoteGesture()
        let title = Self.describeNoteChange(from: editingNotes, to: step.notes)
        noteUndoStack.append(NoteEditStep(notes: editingNotes, selection: selectedNoteIDs))
        restore(step)
        if let undoManager {   // registered while redoing, so it lands on the undo stack
            registerUndoAction(with: undoManager)
            undoManager.setActionName(title)
        }
    }

    private func restore(_ step: NoteEditStep) {
        guard let track = editingTrack, let vi = currentIndex,
              let ti = project.versions[vi].snapshot.tracks.firstIndex(where: { $0.id == track }) else { return }
        var notes = step.notes
        // Stepping back or forward to a moment when the tutorial's note was deleted keeps the
        // note, or the step that asks for it could not be done.
        if let id = tutorialNoteID, !notes.contains(where: { $0.id == id }),
           let kept = editingNotes.first(where: { $0.id == id }) {
            notes = NoteEditing.sorted(notes + [kept])
        }
        setEditingNotes(notes, vi: vi, ti: ti)
        let ids = Set(notes.map(\.id))
        selectedNoteIDs = step.selection.intersection(ids)
    }

    private func resetNoteUndo() {
        noteUndoStack.removeAll()
        noteRedoStack.removeAll()
        endNoteGesture()
        undoManager?.removeAllActions(withTarget: undoTarget)
    }

    /// What an edit did, for the Edit menu ("Undo Move Notes").
    nonisolated static func describeNoteChange(from before: [Note], to after: [Note]) -> String {
        let old = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let new = Dictionary(after.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let added = after.filter { old[$0.id] == nil }.count
        let removed = before.filter { new[$0.id] == nil }.count
        if added > 0 && removed == 0 { return added == 1 ? L("Add Note") : L("Add Notes") }
        if removed > 0 && added == 0 { return removed == 1 ? L("Delete Note") : L("Delete Notes") }
        if added > 0 || removed > 0 { return String(localized: "Note Edit") }
        let changed = after.compactMap { n in old[n.id].flatMap { $0 != n ? ($0, n) : nil } }
        guard !changed.isEmpty else { return String(localized: "Note Edit") }
        if changed.allSatisfy({ $0.0.velocity != $0.1.velocity && $0.0.start == $0.1.start && $0.0.pitch == $0.1.pitch && $0.0.duration == $0.1.duration }) {
            return String(localized: "Change Loudness")
        }
        if changed.allSatisfy({ $0.0.duration != $0.1.duration && $0.0.start == $0.1.start && $0.0.pitch == $0.1.pitch }) {
            return changed.count == 1 ? L("Resize Note") : L("Resize Notes")
        }
        if changed.allSatisfy({ $0.0.duration == $0.1.duration && $0.0.velocity == $0.1.velocity }) {
            return changed.count == 1 ? L("Move Note") : L("Move Notes")
        }
        return String(localized: "Note Edit")
    }

    // MARK: Transport

    /// How often the song was loaded into the audio engine, for tests.
    @ObservationIgnored private(set) var audioLoadCount = 0

    private func loadIntoAudio(_ snapshot: SongSnapshot, resumeIfPlaying: Bool = false) {
        audioLoadCount += 1
        needsAudioLoad = false
        let wasPlaying = resumeIfPlaying && isPlaying
        let savedPosition = position
        audio.load(talkMix == nil ? snapshot : heard(snapshot))
        pushMixToAudio()
        position = min(savedPosition, snapshot.lengthSeconds)
        audio.position = position
        if wasPlaying { play() }
    }

    /// The tutorial's phrase changes with what is chosen: from its start, playing on if it was.
    func replacePhrase(_ snapshot: SongSnapshot) {
        guard let vi = currentIndex else { return }
        stopPhrase()
        project.style = snapshot.style
        project.versions[vi].snapshot = snapshot
        position = 0
        persist()
        loadIntoAudio(snapshot, resumeIfPlaying: true)
    }
    /// Starts the sound engine, silent, so that `play` is heard at once.
    func warmUp() {
        guard (try? takeAudioSession()) != nil else { return }
        try? audio.start()
    }

    func togglePlay() { isPlaying ? pause() : play() }

    func play() {
        guard let snapshot = displayedSnapshot else { return }
        stopPhrase()
        if needsAudioLoad { loadIntoAudio(snapshot) }   // Play in the middle of a drag
        onWillPlay?()
        recovery?.cancel()
        do {
            try takeAudioSession()
            try audio.play()
            isPlaying = true
            ticker?.invalidate()
            ticker = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
        } catch {
            if isPlaying { pause() }   // it was playing (a reload): it isn't any more
            fail(.play, L("Couldn't start audio."), error)
        }
    }

    /// On iPhone and iPad a call or another app may have ended the audio session.
    private func takeAudioSession() throws {
        #if os(iOS)
        try AudioSessionController.shared.reactivate()
        #endif
    }

    // MARK: When the sound stops by itself

    @ObservationIgnored private var recovery: Task<Void, Never>?
    /// How often the sound was started again after an output change, for tests.
    @ObservationIgnored private(set) var recoveryCount = 0

    private func listenToAudio() {
        audio.observe(onStop: { [weak self] in Task { @MainActor in self?.outputChanged() } },
                      onReset: { [weak self] in Task { @MainActor in self?.rebuildAudio() } })
    }

    /// The output changed and the engine stopped: the song carries on from where it was. A short
    /// wait first, as in `RadioPlayer`: a change often comes as several in a row, and when
    /// headphones come out on iPhone or iPad the song is about to be paused, not to go on aloud.
    /// (A paused song needs nothing: Play starts the engine again.)
    private func outputChanged() {
        guard isPlaying else { return }
        recovery?.cancel()
        recovery = Task { [weak self] in
            var failure: Error?
            for wait in [150, 500, 1000] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !Task.isCancelled, let self, self.isPlaying, self.audio.hasStoppedByItself else { return }
                if self.position >= self.audio.seconds {   // only the last notes were ringing out
                    self.pause()
                    self.seek(to: 0)
                    return
                }
                do {
                    try self.takeAudioSession()
                    try self.audio.restart(at: self.position)
                    self.recoveryCount += 1
                    return
                } catch { failure = error }
            }
            guard let self, let failure else { return }
            self.pause()
            self.fail(.play, L("Couldn't start audio."), failure)
        }
    }

    /// The system's audio service restarted (iPhone and iPad), which leaves every audio object dead:
    /// makes them again, with the song paused where it was. Playing again is up to the person.
    func rebuildAudio() {
        pause()
        audio = AudioEngine()
        audio.isMetering = isMetering
        listenToAudio()
        if let snapshot = displayedSnapshot { loadIntoAudio(snapshot) }
    }

    func pause() {
        recovery?.cancel()
        audio.stop()
        ticker?.invalidate(); ticker = nil
        isPlaying = false
        waitingForMore = false   // paused at the end of what is written: the next part stays quiet
    }

    func seek(to time: Double) {
        audio.position = time
        position = audio.position
    }

    func toggleLoop() { isLoopEnabled.toggle() }

    /// A click on the ruler moves the playhead; a click inside the loop that's set also removes
    /// that loop (the way to get rid of it without hunting for its ✕).
    func tapRuler(at time: Double) {
        clearSectionSelection()
        if let range = loopRange, range.contains(time) { clearLoop() }
        seek(to: time)
    }

    // MARK: Menu commands (Edit / Transport / Track menus)

    /// "New take · seed 5", the version Undo would step back from, or "Move Notes" while a roll
    /// is open; nil when there is nothing to undo.
    var undoTitle: String? {
        if isPianoRollOpen { return noteUndoTitle }
        if isMixerOpen { return canUndoMix ? mixUndoStack.last?.change.title : nil }
        return canUndoVersion ? currentIndex.map { project.versions[$0].kind.title } : nil
    }
    /// The version Redo would step forward to, or the note edit it would bring back.
    var redoTitle: String? {
        if isPianoRollOpen { return noteRedoTitle }
        if isMixerOpen { return canRedoMix ? mixRedoStack.last?.change.title : nil }
        return redoVersionIndex.map { project.versions[$0].kind.title }
    }

    func nudgePlayhead(by seconds: Double) { seek(to: min(max(position + seconds, 0), duration)) }

    func selectTrack(_ id: TrackID) { selectedTrack = id }
    func toggleLockOfSelectedTrack() {
        guard let id = selectedTrack, let track = displayedSnapshot?.track(id) else { return }
        setLocked(!track.isLocked, for: id)
    }

    func toggleMuteOfSelectedTrack() {
        guard let id = selectedTrack, let track = displayedSnapshot?.track(id) else { return }
        setMuted(!track.isMuted, for: id)
    }
    func toggleSoloOfSelectedTrack() {
        guard let id = selectedTrack, let track = displayedSnapshot?.track(id) else { return }
        setSoloed(!track.isSoloed, for: id)
    }
    func rewriteSelectedTrack() { if let id = selectedTrack { rewrite(id) } }
    func openEditorForSelectedTrack() { if let id = selectedTrack { openEditor(for: id) } }
    func setLoopRange(_ range: ClosedRange<Double>?) {
        loopRange = range
        isLoopEnabled = range != nil
    }
    func clearLoop() { loopRange = nil; isLoopEnabled = false }

    private func tick() {
        position = audio.position
        if timelineState.isZoomed { timelineState.follow(position, duration: duration) }
        if isLoopEnabled, let range = loopRange, position >= range.upperBound {
            seek(to: range.lowerBound)
            return
        }
        if writingTake != nil, position >= audio.seconds {
            // The end of what's written so far: wait there for the next part.
            pause()
            waitingForMore = true
            return
        }
        if position >= audio.seconds + 1.5 {   // let the last notes ring out
            if startsOver() { seek(to: 0); return }
            pause()
            seek(to: 0)
        }
    }

    // MARK: Timeline zoom (the stage's lanes)

    /// What the lanes show, kept inside the song shown now.
    var timeline: TimelineWindow { timelineState.clamped(duration: duration) }
    var canZoomTimelineIn: Bool { displayedSnapshot != nil && timeline.zoom < TimelineWindow.maxZoom(duration: duration) - 0.001 }
    var canZoomTimelineOut: Bool { displayedSnapshot != nil && timeline.isZoomed }

    func zoomTimelineIn() { zoomTimeline(to: timeline.zoom * TimelineWindow.step) }
    func zoomTimelineOut() { zoomTimeline(to: timeline.zoom / TimelineWindow.step) }
    func zoomTimelineToFit() { timelineState = TimelineWindow() }

    /// Zooms the lanes, keeping `anchor` (a time, e.g. under the pinch) in place; by default the
    /// playhead when it is in view, otherwise the middle.
    func zoomTimeline(to zoom: Double, anchor: Double? = nil) {
        var w = timeline
        let inView = position >= w.start && position <= w.end(duration: duration)
        w.setZoom(zoom, anchor: anchor ?? (inView ? position : nil), duration: duration)
        timelineState = w
    }

    func scrollTimeline(by seconds: Double) {
        var w = timeline
        w.scroll(by: seconds, duration: duration)
        timelineState = w
    }

    // MARK: Export

    enum ExportFormat: String, CaseIterable, Identifiable {
        case m4a = "M4A", wav = "WAV", midi = "MIDI", stems = "Stems"
        var id: String { rawValue }
        var type: UTType {
            switch self {
            case .stems: .zip
            case .wav: .wav
            case .m4a: .mpeg4Audio
            case .midi: .midi
            }
        }
        var note: String {
            switch self {
            case .m4a: L("Compressed audio, smaller file. The mix and effects exactly as heard.")
            case .wav: L("Uncompressed audio, larger file. The mix and effects exactly as heard.")
            case .midi: L("Notes only. Effects and instruments are not included.")
            case .stems: L("A ZIP with one WAV per track, plus the MIDI. For mixing in an editor.")
            }
        }
    }
    enum ExportRange: String, CaseIterable, Identifiable {
        case whole = "Whole song", loop = "Loop range"
        var id: String { rawValue }
    }

    /// Fades and loop folding, set in the export sheets (see ExportOptionsSection).
    var exportOptions = ExportOptions()
    /// The export sheet's choices, kept for the next export (and for Try Again).
    var exportFormat: ExportFormat = .m4a
    var exportRange: ExportRange = .whole
    private(set) var isExporting = false
    private(set) var exportProgress: Double = 0
    private(set) var exportResult: (url: URL, seconds: Double, bytes: Int64)?

    @ObservationIgnored private var exportTask: Task<Void, Never>?
    /// The export running now: one that was cancelled reports nothing more.
    @ObservationIgnored private var exportID: UUID?

    /// The export sheet opened, or Export Another: back to the form.
    func beginExport() {
        guard !isExporting else { return }
        exportResult = nil
        if !canExport(range: exportRange) { exportRange = .whole }
    }

    /// Renders the sheet's choices to `url`, until it is done or `cancelExport()`.
    func startExport(to url: URL) {
        cancelExport()
        exportTask = Task { await export(format: exportFormat, range: exportRange, to: url) }
    }

    func cancelExport() {
        exportTask?.cancel()
        exportTask = nil
        exportID = nil
        isExporting = false
    }

    func canExport(range: ExportRange) -> Bool { range == .whole || loopRange != nil }

    func chooseExportDestination(format: ExportFormat) -> URL? {
        #if os(iOS)
        // No save panel on iOS: export to a temporary file, then Share / Save to Files (HANDOFF §8).
        let seedPart = displaySeed.map { "-\($0)" } ?? ""
        // Spelled out: deriving it from the UTType gave ".mp4" for M4A.
        let ext = switch format { case .m4a: "m4a"; case .wav: "wav"; case .midi: "mid"; case .stems: "zip" }
        return FileManager.default.temporaryDirectory
            .appendingPathComponent("\(project.name)\(seedPart)").appendingPathExtension(ext)
        #else
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format.type]
        let seedPart = displaySeed.map { "-\($0)" } ?? ""
        panel.nameFieldStringValue = "\(project.name)\(seedPart)"
        guard panel.runModal() == .OK else { return nil }
        return panel.url
        #endif
    }

    /// The whole song as a WAV for the video soundtrack. Not the Export sheet's result.
    func renderMusicForVideo(to url: URL) throws {
        guard let snapshot = project.currentSnapshot else { return }
        let wasPlaying = isPlaying
        defer { loadIntoAudio(snapshot, resumeIfPlaying: wasPlaying) }
        try audio.export(to: url, format: .wav, tail: 0)
    }

    /// Renders the current version to a file. It has an audio engine of its own, so the song can
    /// play on and the window answers meanwhile.
    func export(format: ExportFormat, range: ExportRange, to url: URL) async {
        guard let snapshot = project.currentSnapshot else { return }
        let id = UUID()
        exportID = id
        isExporting = true
        exportProgress = 0
        exportResult = nil
        let bounds: ClosedRange<Double>? = range == .loop ? loopRange : nil
        let job = SongExport(snapshot: snapshot, name: project.name, format: format, range: bounds,
                             options: exportOptions, url: url)
        do {
            try await job.run { [weak self] progress in
                Task { @MainActor in
                    guard let self, self.exportID == id else { return }
                    self.exportProgress = max(self.exportProgress, progress)
                }
            }
            guard exportID == id else { return }
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? nil
            let seconds = (bounds.map { $0.upperBound - $0.lowerBound }) ?? snapshot.lengthSeconds
            exportProgress = 1
            exportResult = (url, seconds, size ?? 0)
            Explore.shared.tick(.share)
        } catch {
            guard exportID == id else { return }
            if !(error is CancellationError) { fail(.export, L("Export failed."), error) }
        }
        exportID = nil
        isExporting = false
    }
}

/// What the window's `UndoManager` calls for a note edit; it forwards to the open roll's stack.
@MainActor
final class NoteUndoTarget: NSObject {
    private weak var model: ProjectViewModel?
    init(model: ProjectViewModel) { self.model = model }
    @objc func undoNoteEdit() { model?.performNoteUndoFromManager() }
    @objc func redoNoteEdit() { model?.performNoteRedoFromManager() }
}
