import Foundation
import Observation

/// The endless Radio: songs written live by the generator, rendered a stretch at a time and
/// played back to back, a new song crossfading in every 2–3 minutes.
///
/// Two loops run while it is on:
/// - the **writer** (one background task, utility priority) writes the music: a 12 s intro
///   first (later songs a 30 s opening) with `generate`, then `extend(by: 30)` until the song's
///   length, then the next song with a new seed and a small drift (`RadioDrift`). It only
///   writes while less than the budget's "ahead" time is buffered, and otherwise waits.
/// - the **pump** (every `Timing.tick`) follows playback, renders the next written stretch to
///   PCM when less than `renderAhead` is queued (so at most ~3 stretches of audio exist at
///   once), and, if the music runs dry, keeps it going with a filler (see `scheduleFiller`).
///
/// On `start` it first queues the style's bundled demo song (`DemoSongs`), so it is heard at
/// once, before the model has even loaded: the first written song is then written at full speed
/// and crossfades in when the demo ends. If it isn't written by then (the model takes long, or
/// can't be used: see `cantWriteReason`), the demo loops.
///
/// Next, or a new mood or style, never stops the music: what plays goes on while the next song's
/// short intro is written at full speed (`isNextComing`), and once that is rendered the output
/// changes over to it with a short crossfade (see `changeOver`).
///
/// It only uses `GeneratorClient.generate` / `.extend`, so it works with every client; with
/// the on-device one (`PacedGenerating`) its jobs also keep to the budget's busy share and
/// compute unit.
@MainActor @Observable
final class RadioStation {
    enum State: Equatable {
        case idle, tuningIn, playing, paused, fallingBehind
    }

    /// The pacing knobs; tests shrink the waits.
    struct Timing {
        var intro = 12.0
        var opening = 30.0
        var stretch = 30.0
        /// The first stretches of the demo, and of a song Next goes to, before the `stretch`-long
        /// ones: short, so the first sound needs only a quick render (about 1/20 of real time)
        /// and the next is ready before the first has played (the mixer holds back the last
        /// `crossfade` seconds of each).
        var demoOpening: [Double] = [6, 8]
        var songLength: ClosedRange<Double> = 120...180
        var crossfade = 4.0
        /// The crossfade when Next or a new mood changes the song.
        var changeFade = 2.0
        /// How long the sleep timer takes to fade the music out.
        var sleepFade = 8.0
        /// Render the next stretch when less than this much audio is queued. Low, so only about
        /// three 30 s stretches of PCM (~10 MB each) exist at once; a render takes about a second.
        var renderAhead = 12.0
        /// Start a filler when less than this much audio is queued and nothing is written.
        var dryAt = 6.0
        /// How often the pump runs on its own; nil = only when `pump()` is called (tests).
        var tick: Duration? = .milliseconds(250)
        /// How often the writer checks whether there is room to write.
        var wait: Duration = .milliseconds(250)
        /// Wait after a failed job before trying again.
        var retry: Duration = .seconds(2)
        /// The station's own model is freed this long after it stops.
        var releaseModelAfter: Duration = .seconds(60)
    }

    private(set) var state: State = .idle
    /// The song playing now (nil until the first one starts).
    private(set) var currentSong: RadioSong?
    var settings: RadioSettings {
        didSet {
            if settings.background != oldValue.background { output.setBackground(settings.background) }
            if settings.mood != oldValue.mood || settings.style != oldValue.style { retune() }
            // Picked in the Radio's settings: its model loads now (iPhone/iPad keep one), so a
            // song made in it next is written without waiting for a load.
            if settings.style != oldValue.style { generator.prepare(style: settings.style) }
        }
    }
    /// True from a mood or style change until a song in the new one plays: the screen shows the
    /// new mood meanwhile, while the old music plays on until the new song crossfades in.
    private(set) var isRetuning = false
    /// Set by Next and by a new mood or style, until the change: the first song written after this
    /// one (by id) takes over as soon as it can be heard.
    private var leavingID: Int?
    /// The next song was asked for and is on its way, while what plays goes on.
    var isNextComing: Bool { leavingID != nil && cantWriteReason == nil }
    /// Seconds of music written or rendered but not yet heard.
    private(set) var secondsAhead: Double = 0
    /// The budget as it applies now (lower when the device is hot or in Low Power Mode).
    private(set) var pacing: RadioPacing
    private(set) var songsWritten = 0
    private(set) var fillerCount = 0
    private(set) var lastError: String?
    /// Why nothing new can be written, once that is certain (it failed twice in a row).
    private(set) var writingProblem: String?
    /// Failed jobs since the last one that worked.
    @ObservationIgnored private var failures = 0
    /// Set by `tryAgain`: no more waiting before the next try.
    @ObservationIgnored private var retriesNow = false
    /// Why it is Paused when nobody paused it: the sound couldn't start. nil once it plays again.
    private(set) var soundProblem: String?
    /// The songs finished so far, oldest first (the last 50).
    private(set) var songLog: [RadioSongSummary] = []
    /// The last songs heard, newest first, whole (their notes, to save one later). At most
    /// `historyLimit`, so memory stays bounded; kept when the Radio is turned off.
    private(set) var history: [RadioSong] = []
    static let historyLimit = 5
    /// 👍 / 👎 on the songs in `history` and the one playing, by song id.
    private(set) var ratings: [Int: RadioRating] = [:]
    /// What 👍 / 👎 taught the station, per mood name.
    private(set) var tastes: [String: RadioTaste]
    /// Where `tastes` are kept (nil: not kept, as in tests).
    @ObservationIgnored private let tasteDefaults: UserDefaults?
    /// True while `currentSong` is showing because a filler of it plays, not the song itself.
    @ObservationIgnored private var currentIsFiller = false
    /// Names songs (the on-device model in the app); nil: only the offline names.
    @ObservationIgnored private let namer: (any RadioSongNaming)?
    /// The next song's name, asked of `namer` while this one plays, with the mood it is for.
    @ObservationIgnored private var nextTitle: (mood: String, title: String)?
    @ObservationIgnored private var naming: Task<Void, Never>?
    /// The last titles given, so names don't repeat soon.
    @ObservationIgnored private var recentTitles: [String] = []
    /// Names draw from their own generator, so naming never changes the music a seed writes.
    @ObservationIgnored private var nameRNG: SeededGenerator

    /// When the Radio pauses by itself; `setSleepTimer` changes it. Off once it has, and when the
    /// Radio is turned off.
    private(set) var sleepTimer = RadioSleepTimer.off
    /// Whole seconds until it starts to fade, or until the song ends.
    private(set) var sleepSecondsLeft: Int?
    /// When it ends, on a clock that also runs while the device sleeps.
    @ObservationIgnored private var sleepAt: ContinuousClock.Instant?
    /// The song it ends with (nil until one plays), and where in the timeline that was settled.
    @ObservationIgnored private var sleepSong: (id: Int, since: Double)?
    /// How long the fade under way takes in all (nil: not fading).
    @ObservationIgnored private var sleepFadeSeconds: Double?
    @ObservationIgnored private var sleepFadeTicker: Task<Void, Never>?
    @ObservationIgnored private let now: () -> ContinuousClock.Instant

    let generator: any GeneratorClient
    @ObservationIgnored private let output: any RadioOutput
    @ObservationIgnored private let renderer: any RadioRendering
    @ObservationIgnored private let conditions: () -> RadioConditions
    @ObservationIgnored let timing: Timing
    /// The style's ready-made song for the first seconds (nil when there is none).
    @ObservationIgnored private let demo: (MusicStyle) -> SongSnapshot?
    /// The demo queued at `start`, until the first written song has its opening: that one is
    /// written at once and at full speed, without waiting for room.
    @ObservationIgnored private var demoSongID: Int?
    /// Where in the demo its loop goes on, while nothing is written yet.
    @ObservationIgnored private var demoLoopTime = 0.0
    /// The demo's first stretch, already rendering: started by `start` itself, off the main
    /// actor, so the first sound doesn't wait for the first pump.
    @ObservationIgnored private var earlyRender: (songID: Int, songTime: Double, pcm: Task<[[Float]], Error>)?
    @ObservationIgnored private var rng: SeededGenerator
    @ObservationIgnored private var mixer: RadioMixer

    /// Written, not yet rendered.
    @ObservationIgnored private var queue: [RadioStretch] = []
    /// Songs still being written, queued, playing, or kept for fillers (the last few).
    @ObservationIgnored private var songs: [Int: RadioSong] = [:]
    @ObservationIgnored private var finished: [Int] = []
    /// Where songs begin in the station's timeline (seconds of scheduled audio).
    @ObservationIgnored private var marks: [(time: Double, mark: RadioSegment.Mark)] = []
    @ObservationIgnored private var scheduledSeconds: Double = 0
    /// The written stretch being rendered right now (in neither the queue nor the output).
    @ObservationIgnored private var renderingSeconds: Double = 0
    @ObservationIgnored private var lastRealStretch: RadioStretch?
    @ObservationIgnored private var lastAppendWasFiller = false
    @ObservationIgnored private var fillersInARow = 0
    @ObservationIgnored private var nextSongID = 1
    @ObservationIgnored private var writer: Task<Void, Never>?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var releaseTask: Task<Void, Never>?
    @ObservationIgnored private var isPumping = false
    /// Bumped by `stop`, so work started before it is dropped when it finishes.
    @ObservationIgnored private var generation = 0
    /// Bumped by `stop` and `dropAudio`, so a render started before them is dropped.
    @ObservationIgnored private var outputGeneration = 0
    /// The song `skip` cut short; the writer stops extending it.
    @ObservationIgnored private var skippedSongID: Int?
    /// The song the writer is on (nil between songs).
    @ObservationIgnored private var writingSongID: Int?
    /// Set by `keepWriting`: this song is written to its end without waiting for room.
    @ObservationIgnored private var keptSongID: Int?
    /// Songs that Next or a new mood ended early, by id, with what is needed to go on with them.
    @ObservationIgnored private var cutShort: [Int: Plan] = [:]
    /// Those of them that were saved: the writer finishes them while enough is written ahead.
    @ObservationIgnored private var toFinish: [Plan] = []
    @ObservationIgnored private var isFinishingSaved = false
    /// More of a song was written (the whole of it so far). Returns whether a saved copy took it.
    @ObservationIgnored var onSongGrew: ((RadioSong) -> Bool)?
    /// The generate or extend job running now, so `skip` can cancel it.
    @ObservationIgnored private var job: Task<SongSnapshot, Error>?
    /// The pace of that job, changed while it runs (see `busyShareNow`).
    @ObservationIgnored private var pace: RadioPace?
    /// Set by `retune` and `skip`: the writer's next song starts with a short intro, written at full speed.
    @ObservationIgnored private var quickStartNext = false
    /// The seconds the writer is waiting to fit within the budget, while it waits (tests).
    @ObservationIgnored private var roomWanted: Double?

    init(generator: any GeneratorClient, settings: RadioSettings = RadioSettings(),
         output: (any RadioOutput)? = nil, renderer: (any RadioRendering)? = nil,
         conditions: @escaping () -> RadioConditions = { .current }, timing: Timing = Timing(), seed: UInt64? = nil,
         tasteDefaults: UserDefaults? = nil, namer: (any RadioSongNaming)? = nil,
         demo: @escaping (MusicStyle) -> SongSnapshot? = { _ in nil },
         now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now }) {
        self.now = now
        self.namer = namer
        self.generator = generator
        self.demo = demo
        self.tasteDefaults = tasteDefaults
        tastes = tasteDefaults.map(RadioTaste.saved(in:)) ?? [:]
        self.settings = settings
        let renderer = renderer ?? RadioRenderer()
        self.renderer = renderer
        self.output = output ?? RadioPlayer()
        self.conditions = conditions
        self.timing = timing
        let seed = seed ?? UInt64.random(in: 0...UInt64.max)
        rng = SeededGenerator(seed: seed)
        nameRNG = SeededGenerator(seed: seed &+ 0x5A0D)
        mixer = RadioMixer(sampleRate: renderer.sampleRate, crossfade: timing.crossfade)
        pacing = settings.budget.effective(under: conditions())
        self.output.onStop = { [weak self] in self?.soundStopped($0) }
    }

    // MARK: Transport

    var isOn: Bool { state != .idle }

    func start() {
        guard state == .idle else { return }
        releaseTask?.cancel()
        releaseTask = nil
        state = .tuningIn
        lastError = nil
        soundProblem = nil
        output.setBackground(settings.background)
        if let song = demo(settings.style), song.style == settings.style {
            queueDemo(song)
            if let first = queue.first {
                let renderer = renderer
                earlyRender = (first.songID, first.songTime,
                               Task.detached(priority: .userInitiated) { try await renderer.render(first.notes, tail: first.tail) })
            }
        }
        let generation = generation
        writer = Task(priority: .utility) { [weak self] in await self?.writeLoop(generation) }
        if let tick = timing.tick {
            ticker = Task { [weak self] in
                while !Task.isCancelled {
                    await self?.pump()
                    try? await Task.sleep(for: tick)
                }
            }
        }
    }

    /// Queues `snapshot` as the first song, in stretches: a short first one, then `stretch`-long
    /// ones. It plays with the mood's mix and counts as finished (fillers may reuse it).
    private func queueDemo(_ snapshot: SongSnapshot) {
        let mood = settings.mood, id = nextSongID
        nextSongID += 1
        var notes = snapshot
        notes.effects = mood.effects.withoutBackground
        let song = RadioSong(id: id, title: title(for: mood), moodName: mood.name, style: settings.style,
                             key: snapshot.detectedKey ?? mood.key, tempo: snapshot.tempo ?? mood.tempo,
                             plannedLength: snapshot.lengthSeconds, snapshot: notes)
        songs[id] = song
        finished.append(id)
        demoSongID = id
        demoLoopTime = 0
        queue += stretches(of: song)
        secondsAhead = aheadNow()
    }

    func pause() {
        switch state {
        case .playing, .fallingBehind: output.pause()
        case .tuningIn: break
        default: return
        }
        state = .paused
        cancelSleepFade()
    }

    func resume() {
        guard state == .paused else { return }
        soundProblem = nil
        guard scheduledSeconds > 0 else { state = .tuningIn; return }
        do {
            try output.play()
            state = .playing
        } catch {
            soundStopped(error)
        }
    }

    /// The sound couldn't start, or stopped by itself: Paused, saying so, until Play is pressed.
    private func soundStopped(_ error: Error?) {
        guard state != .idle else { return }
        state = .paused
        if error != nil { soundProblem = L("Couldn't start the sound. Press Play to try again.") }
    }

    /// Stops everything and forgets what was written; the next `start` begins with a new intro.
    func stop() {
        guard state != .idle else { return }
        generation += 1
        outputGeneration += 1
        writer?.cancel()
        ticker?.cancel()
        writer = nil
        ticker = nil
        writingSongID = nil
        keptSongID = nil
        cutShort = [:]
        toFinish = []
        if let current = currentSong { remember(current) }
        output.stop()
        setSleepTimer(.off)
        mixer.reset()
        queue = []
        songs = [:]
        finished = []
        marks = []
        scheduledSeconds = 0
        renderingSeconds = 0
        lastRealStretch = nil
        lastAppendWasFiller = false
        fillersInARow = 0
        currentSong = nil
        currentIsFiller = false
        secondsAhead = 0
        isRetuning = false
        leavingID = nil
        quickStartNext = false
        soundProblem = nil
        writingProblem = nil
        failures = 0
        demoSongID = nil
        earlyRender?.pcm.cancel()
        earlyRender = nil
        state = .idle
        let generator = generator, delay = timing.releaseModelAfter
        releaseTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, self?.state == .idle else { return }
            (generator as? PacedGenerating)?.releasePacedModel()
        }
    }

    /// Goes to the next song. If it is written already it takes over at once; otherwise the
    /// writer leaves the song it is on (cancelling its job) and writes a short intro at full
    /// speed, and the music goes on until that is ready. Paused, there is no music to keep: the
    /// station tunes in to the next song.
    func skip() async {
        guard canSkip, let leaving = songToLeave else { return }
        cancelSleepFade()
        leavingID = leaving
        if songAfter(leaving) != nil {
            if isFinishingSaved { job?.cancel() }   // the new music comes first; it goes on with that later
        } else if leaving != demoSongID {   // (after the demo, the first song is on its way already)
            skippedSongID = leaving
            quickStartNext = true
            job?.cancel()
        }
        if state == .paused {
            if let current = currentSong { remember(current) }
            output.stop()
            dropAudio()
            queue.removeAll { $0.songID <= leaving }
            state = .tuningIn
        }
        await pump()
    }

    /// Something plays, and another song can follow it: not while one is on its way already, nor
    /// when nothing can be written and no song is waiting (the demo stands in then).
    var canSkip: Bool {
        guard currentSong != nil, state != .idle, state != .tuningIn, leavingID == nil else { return false }
        return cantWriteReason == nil || songToLeave.flatMap(songAfter) != nil
    }

    /// The song Next leaves: the one playing or, under a filler, the one the filler stands in for.
    private var songToLeave: Int? {
        guard let current = currentSong?.id else { return nil }
        return currentIsFiller ? max(current, lastRealStretch?.songID ?? 0) : current
    }

    /// The first song written after `id`, once there is enough of it to be heard.
    private func songAfter(_ id: Int) -> RadioSong? {
        songs.values.filter { $0.id > id && $0.writtenSeconds > timing.crossfade + 1 }.min { $0.id < $1.id }
    }

    /// Takes the station to `song` from its start: its first seconds are rendered while the old
    /// music plays, then they crossfade in and all that was queued before is dropped. Paused, it
    /// changes silently and Play starts it.
    private func changeOver(to song: RadioSong) async {
        let generation = generation, leaving = leavingID
        guard let first = stretches(of: song).first else { return }
        let pcm: [[Float]]
        do {
            pcm = try await renderer.render(first.notes, tail: first.tail)
        } catch {
            guard generation == self.generation, leavingID == leaving else { return }
            lastError = error.localizedDescription
            leavingID = nil   // it is in the queue: it follows what plays
            return
        }
        // Turned off, or another mood chosen, while that was rendered.
        guard generation == self.generation, leavingID == leaving, let song = songs[song.id] else { return }
        if let old = currentSong, !currentIsFiller || !history.contains(where: { $0.id == old.id }) { remember(old) }
        let sounded = isSounding
        if sounded { output.changeOver(fade: timing.changeFade) } else { output.stop() }
        dropAudio()
        queue = stretches(of: song, from: first.duration) + queue.filter { $0.songID > song.id }
        leavingID = nil
        if sounded { state = .tuningIn }   // `add` plays it, in this same moment
        add(pcm, of: first)
    }

    /// Forgets what was rendered and queued to be heard; a render under way is dropped too.
    private func dropAudio() {
        outputGeneration += 1
        mixer.reset()
        marks = []
        scheduledSeconds = 0
        renderingSeconds = 0
        earlyRender = nil
        lastRealStretch = nil
        lastAppendWasFiller = false
        fillersInARow = 0
        currentSong = nil
        currentIsFiller = false
        sleepSong = nil   // End of Song: the one that comes
        secondsAhead = aheadNow()
    }

    /// What is written of `song` from `start` on, cut for rendering. From its beginning, short
    /// stretches come first, so it is heard soon.
    private func stretches(of song: RadioSong, from start: Double = 0) -> [RadioStretch] {
        var result: [RadioStretch] = [], start = start
        var opening = start == 0 ? timing.demoOpening[...] : timing.demoOpening.dropFirst()
        while song.writtenSeconds - start > 0.01 {
            let end = min(start + (opening.popFirst() ?? timing.stretch), song.writtenSeconds)
            result.append(.cut(song.snapshot, songID: song.id, from: start, to: end, startsSong: start == 0))
            start = end
        }
        return result
    }

    // MARK: Sleep timer

    /// Starts the timer again from `timer`, or turns it off. Only while the Radio is on.
    func setSleepTimer(_ timer: RadioSleepTimer) {
        if sleepFadeSeconds != nil { output.level = 1 }
        sleepFadeSeconds = nil
        sleepFadeTicker?.cancel()
        sleepFadeTicker = nil
        sleepSong = nil
        sleepTimer = isOn ? timer : .off
        sleepAt = sleepTimer.duration.map { now() + $0 }
        sleepSecondsLeft = nil
        followSleepTimer()
    }

    /// Someone used the controls while it was fading out: they are awake.
    private func cancelSleepFade() {
        if sleepFadeSeconds != nil { setSleepTimer(.off) }
    }

    /// Counts down, fades out at the end and pauses. The pump calls it and, during the fade, its own ticker.
    private func followSleepTimer() {
        guard sleepTimer != .off else { return }
        let silentIn: Double?   // seconds until the music has faded out (nil: not known yet)
        let left: Double?
        if let sleepAt {
            let seconds = (sleepAt - now()).seconds
            left = seconds
            silentIn = seconds + timing.sleepFade
        } else {
            if sleepSong == nil, let song = currentSong, !currentIsFiller { sleepSong = (song.id, playedSeconds) }
            silentIn = songEndsIn()
            left = silentIn ?? expectedSongLeft()
        }
        let shown = left.map { max(0, Int($0.rounded(.up))) }
        if shown != sleepSecondsLeft { sleepSecondsLeft = shown }
        guard let silentIn, silentIn <= timing.sleepFade else { return }
        if silentIn <= 0 || !isSounding {
            pause()   // (with a fade under way this turns the timer off too)
            setSleepTimer(.off)
            return
        }
        if sleepFadeSeconds == nil {
            sleepFadeSeconds = silentIn
            if timing.tick != nil {
                sleepFadeTicker = Task { [weak self] in
                    while !Task.isCancelled {
                        self?.followSleepTimer()
                        try? await Task.sleep(for: .milliseconds(40))
                    }
                }
            }
        }
        let share = min(silentIn / (sleepFadeSeconds ?? silentIn), 1)
        output.level = Float(share * share)   // evenly quieter to the ear
    }

    /// Seconds until the song the timer waits for gives way to other music, once that is queued.
    /// Not while Next or a new mood is about to replace it.
    private func songEndsIn() -> Double? {
        guard let sleepSong, leavingID == nil else { return nil }
        let isWritten = finished.contains(sleepSong.id)
        let end = marks.first {
            $0.time > sleepSong.since
                && ($0.mark.songID != sleepSong.id || $0.mark.isFiller && $0.mark.crossfadeFrames > 0 && isWritten)
        }
        return end.map { $0.time - playedSeconds }
    }

    /// About how much of the song playing is left, by its planned length.
    private func expectedSongLeft() -> Double? {
        guard let song = currentSong, let position = songPosition() else { return nil }
        let length = finished.contains(song.id) ? song.writtenSeconds : song.plannedLength
        return max(0, length - timing.crossfade - position)
    }

    // MARK: When nothing can be written

    /// Why the Radio has no new music, in words for the person: no model, or it keeps failing.
    /// nil while it can write.
    var cantWriteReason: String? {
        if case .offline(let reason) = generator.currentStatus { return reason ?? L("Your songs still play and edit.") }
        return writingProblem
    }

    /// Try Again: starts the generator again if it is off, and writes without waiting any longer.
    func tryAgain() {
        failures = 0
        writingProblem = nil
        lastError = nil
        retriesNow = true
        guard case .offline = generator.currentStatus else { return }
        Task { try? await generator.restart() }
    }

    /// The mood or style changed: the writer stops the song it is on (cancelling its job) and
    /// starts one in the new mood with a short intro at full speed. The song playing goes on (then
    /// a filler if needed) and the new one crossfades in as soon as its intro is ready, like Next.
    private func retune() {
        guard state != .idle else { return }
        cancelSleepFade()
        if let current = currentSong { queue.removeAll { $0.songID > current.id } }   // written in the old mood
        quickStartNext = true
        if let newest = songs.keys.max() {   // the song the writer is on, or just finished
            skippedSongID = newest
            leavingID = newest
        }
        job?.cancel()
        isRetuning = !currentMatchesSettings
        secondsAhead = aheadNow()
    }

    private var currentMatchesSettings: Bool {
        guard let song = currentSong else { return false }
        return song.moodName == settings.mood.name && song.style == settings.style
    }

    /// Where in the current song playback is now (nil before the first song). Cheap: for
    /// drawing the lanes every frame.
    func songPosition() -> Double? {
        let played = playedSeconds
        guard let mark = marks.last(where: { $0.time <= played }) else { return nil }
        return max(0, played - mark.time + mark.mark.songTime)
    }

    /// The song playing now with everything written of it so far (it may still be growing).
    var songToSave: RadioSong? {
        guard let current = currentSong else { return nil }
        return songs[current.id] ?? current
    }

    /// `song` with everything written of it by now.
    func latest(_ song: RadioSong) -> RadioSong { songs[song.id] ?? history.first { $0.id == song.id } ?? song }

    /// A song was saved: it is written to its end, even while the Radio is paused, and
    /// `onSongGrew` tells of each new part. One that Next or a new mood ended early is finished
    /// while enough of the Radio is written ahead. Only Turn Off leaves it as it is. False if
    /// nothing more is coming.
    func keepWriting(_ id: Int) -> Bool {
        if let plan = cutShort.removeValue(forKey: id) { toFinish.append(plan) }
        if writingSongID == id { keptSongID = id }
        return isWriting(id)
    }

    /// Whether more of this song is coming, if it is kept.
    func isWriting(_ id: Int) -> Bool { writingSongID == id || toFinish.contains { $0.song.id == id } }

    // MARK: History

    /// The songs heard lately, newest first, without the one playing now.
    var recentlyPlayed: [RadioSong] { history.filter { $0.id != currentSong?.id } }

    /// Puts a song that was heard at the top of `history`, with everything written of it.
    private func remember(_ song: RadioSong) {
        let whole = songs[song.id] ?? song
        guard whole.writtenSeconds > 0 else { return }
        history.removeAll { $0.id == song.id }
        history.insert(whole, at: 0)
        if history.count > Self.historyLimit { history.removeLast(history.count - Self.historyLimit) }
        let oldest = history.map(\.id).min() ?? 0   // ids only grow: older ratings are for songs gone
        ratings = ratings.filter { $0.key >= oldest }
    }

    // MARK: Steering

    /// What 👍 / 👎 taught the station about a mood.
    func taste(for mood: String) -> RadioTaste { tastes[mood] ?? RadioTaste() }

    /// The chosen mood's taste.
    var taste: RadioTaste { taste(for: settings.mood.name) }

    /// 👍 or 👎 on a song (the one playing if none is given): nudges the songs written after now
    /// in its mood (`RadioDrift.nudge`). Rating a song the same way twice changes nothing.
    func rate(_ rating: RadioRating, _ song: RadioSong? = nil) {
        guard let song = song ?? currentSong, ratings[song.id] != rating else { return }
        ratings[song.id] = rating
        let others = (history + [currentSong].compactMap { $0 })
            .filter { $0.id != song.id && $0.moodName == song.moodName && $0.writtenSeconds > 0 }
        let reference = others.isEmpty ? nil : others.map(\.notesPerSecond).reduce(0, +) / Double(others.count)
        let base = song.mood?.tempo ?? settings.mood.tempo
        tastes[song.moodName] = RadioDrift.nudge(taste(for: song.moodName), rating, for: song, around: base,
                                                 reference: reference)
        saveTastes()
    }

    /// Forgets what 👍 / 👎 taught about the chosen mood.
    func resetTaste() {
        tastes[settings.mood.name] = nil
        saveTastes()
    }

    private func saveTastes() {
        if let tasteDefaults { RadioTaste.save(tastes, in: tasteDefaults) }
    }

    // MARK: Names

    /// A name for the song about to be written: the one the namer wrote ahead for this mood, or
    /// an offline one. Then asks the namer for the next song's, in the background.
    private func title(for mood: ScenePreset) -> String {
        var title = RadioSongNames.offline(for: mood, avoiding: recentTitles, using: &nameRNG)
        if let ahead = nextTitle, ahead.mood == mood.name,
           !recentTitles.contains(where: { $0.caseInsensitiveCompare(ahead.title) == .orderedSame }) {
            title = ahead.title
        }
        nextTitle = nil
        recentTitles.append(title)
        if recentTitles.count > 30 { recentTitles.removeFirst(recentTitles.count - 30) }
        nameNext(in: mood)
        return title
    }

    private func nameNext(in mood: ScenePreset) {
        guard let namer else { return }
        naming?.cancel()
        let avoiding = recentTitles, key = mood.key, tempo = mood.tempo
        naming = Task { [weak self] in
            let title = await namer.name(mood: mood, key: key, tempo: tempo, avoiding: avoiding)
            guard let self, !Task.isCancelled, let title else { return }
            self.nextTitle = (mood.name, title)
        }
    }

    // MARK: Buffer

    private var playedSeconds: Double { output.playedSeconds }
    private var audioAhead: Double { max(0, scheduledSeconds - playedSeconds) }
    private var writtenAhead: Double { queue.reduce(0) { $0 + $1.duration } }

    /// Seconds of music not yet heard: queued audio, the mixer's held-back end, the stretch
    /// being rendered and the written notes.
    private func aheadNow() -> Double { audioAhead + mixer.carrySeconds + renderingSeconds + writtenAhead }

    /// Seconds of PCM held in memory: the output's queued buffers (whole, until played) plus
    /// the mixer's held-back end and tail. About 10 MB per 30 s.
    var audioSecondsInMemory: Double {
        output.secondsInMemory + Double(mixer.carry[0].count) / renderer.sampleRate
    }

    // MARK: Pump

    /// Follows playback, renders and schedules what is due, and keeps the music from running dry.
    func pump() async {
        followSleepTimer()
        guard state != .idle, !isPumping else { return }
        isPumping = true
        defer { isPumping = false }
        let station = self.generation
        followPlayback()
        if let leaving = leavingID, let next = songAfter(leaving) {
            await changeOver(to: next)
            guard station == self.generation, leavingID == nil else { return }
        }
        let generation = outputGeneration
        while audioAhead < timing.renderAhead, !queue.isEmpty {
            let stretch = queue.removeFirst()
            guard await renderAndSchedule(stretch, isFiller: false, generation: generation) else { return }
        }
        if queue.isEmpty, state == .playing || state == .fallingBehind, scheduledSeconds > 0,
           audioAhead < timing.dryAt {
            await scheduleFiller(generation: generation)
        }
        guard generation == outputGeneration else { return }
        followPlayback()
    }

    private func followPlayback() {
        let played = playedSeconds
        while marks.count > 1, marks[1].time <= played { marks.removeFirst() }
        if let first = marks.first, first.time <= played, let song = songs[first.mark.songID], currentSong != song {
            if let old = currentSong, old.id != song.id, !currentIsFiller { remember(old) }
            if currentSong?.id != song.id { currentIsFiller = first.mark.isFiller }
            currentSong = song
        }
        // (The next song came by itself, before the change: nothing is left to wait for.)
        if let leaving = leavingID, let current = currentSong, current.id > leaving {
            leavingID = nil
            sleepSong = nil
        }
        if isRetuning, currentMatchesSettings { isRetuning = false }
        secondsAhead = aheadNow()
        pacing = settings.budget.effective(under: conditions())
        pace?.share = busyShareNow()
        pruneSongs()
    }

    /// Keeps the songs something still refers to, plus the last few finished ones for fillers.
    private func pruneSongs() {
        var keep = Set(queue.map(\.songID))
        keep.formUnion(marks.map(\.mark.songID))
        if let current = currentSong?.id { keep.insert(current) }
        if let last = lastRealStretch?.songID { keep.insert(last) }
        keep.formUnion(finished.suffix(4))
        if let newest = songs.keys.max() { keep.insert(newest) }   // the one being written
        for id in songs.keys where !keep.contains(id) { songs[id] = nil }
        finished.removeAll { songs[$0] == nil }
    }

    /// Returns false if the station was stopped meanwhile.
    private func renderAndSchedule(_ stretch: RadioStretch, isFiller: Bool, continues: Bool = false, generation: Int) async -> Bool {
        let pcm: [[Float]]
        if !isFiller { renderingSeconds = stretch.duration }
        defer { if !isFiller, generation == outputGeneration { renderingSeconds = 0 } }
        do {
            if !isFiller, let early = earlyRender, early.songID == stretch.songID, early.songTime == stretch.songTime {
                earlyRender = nil
                pcm = try await early.pcm.value
            } else {
                pcm = try await renderer.render(stretch.notes, tail: stretch.tail)
            }
        } catch {
            guard generation == outputGeneration else { return false }
            lastError = error.localizedDescription
            return true
        }
        guard generation == outputGeneration else { return false }
        add(pcm, of: stretch, isFiller: isFiller, continues: continues)
        return true
    }

    /// Joins a rendered stretch to what is queued, and schedules what can be heard of it.
    private func add(_ pcm: [[Float]], of stretch: RadioStretch, isFiller: Bool = false, continues: Bool = false) {
        let body = Int(stretch.duration * renderer.sampleRate)
        let segment = mixer.append(pcm, bodyFrames: body,
                                   startsNewSong: stretch.startsSong || !continues && (isFiller || lastAppendWasFiller),
                                   songID: stretch.songID, songTime: stretch.songTime, isFiller: isFiller)
        lastAppendWasFiller = isFiller
        if !isFiller {
            lastRealStretch = stretch
            fillersInARow = 0
            if state == .fallingBehind { state = .playing }
        }
        if let segment {
            schedule(segment)
            followPlayback()   // show the new song now, not after the next render (slow devices)
        }
    }

    private func schedule(_ segment: RadioSegment) {
        for mark in segment.marks {
            marks.append((scheduledSeconds + Double(mark.frame) / renderer.sampleRate, mark))
        }
        output.schedule(segment)
        scheduledSeconds += segment.seconds(at: renderer.sampleRate)
        if state == .tuningIn {
            do {
                try output.play()
                state = .playing
            } catch {
                soundStopped(error)
            }
        }
    }

    /// Never silent: when the written music has run out, crossfade into the last stretch again
    /// (first time), or into a stretch of an earlier song (after that, when there is one). The
    /// real music crossfades back in as soon as it is written. While the demo is all there is, it
    /// plays again from its beginning, whole.
    private func scheduleFiller(generation: Int) async {
        let demoPart = nextOfDemoLoop()
        guard let source = demoPart ?? fillerSource() else { return }
        fillerCount += 1
        fillersInARow += 1
        state = .fallingBehind
        _ = await renderAndSchedule(source, isFiller: true, continues: demoPart?.startsSong == false, generation: generation)
    }

    /// The next stretch of the demo's loop (nil once a song has been written). A short end joins
    /// the stretch before it.
    private func nextOfDemoLoop() -> RadioStretch? {
        guard let demoSongID, let song = songs[demoSongID] else { return nil }
        let start = demoLoopTime, length = song.writtenSeconds
        let end = length - start < timing.stretch * 1.5 ? length : start + timing.stretch
        demoLoopTime = end < length ? end : 0
        return .cut(song.snapshot, songID: song.id, from: start, to: end, startsSong: start == 0)
    }

    private func fillerSource() -> RadioStretch? {
        let current = lastRealStretch?.songID
        let earlier = finished.filter { $0 != current }.compactMap { songs[$0] }
        if fillersInARow >= 1, let song = earlier.randomElement(using: &rng), song.writtenSeconds > timing.stretch {
            let start = Double.random(in: 0...(song.writtenSeconds - timing.stretch), using: &rng).rounded(.down)
            return RadioStretch.cut(song.snapshot, songID: song.id, from: start, to: start + timing.stretch, startsSong: true)
        }
        return lastRealStretch
    }

    // MARK: Writer

    private struct Plan {
        var song: RadioSong
        var model: NoteModel
        var busyness: [TrackID: Double]
        var noteLength: [TrackID: Double]
        var music: MusicSettings
        var isIntro: Bool
    }

    private func writeLoop(_ generation: Int) async {
        var previous: RadioSong?
        while !Task.isCancelled, generation == self.generation {
            do {
                try await waitUntilReady()
                let wasSkipped = previous != nil && previous?.id == skippedSongID
                let afterDemo = previous == nil && demoSongID != nil   // the demo plays meanwhile
                let isAwaited = leavingID.map { songAfter($0) == nil } ?? false   // also after a failed try
                let quick = wasSkipped || quickStartNext || afterDemo || isAwaited
                quickStartNext = false
                previous = try await writeSong(after: previous, quickStart: quick, generation: generation)
            } catch {
                if Task.isCancelled || generation != self.generation { return }
                if error is CancellationError { continue }   // a skip cancelled the job: go straight on
                lastError = error.localizedDescription
                failures += 1
                if failures > 1 { writingProblem = lastError }
                await waitToRetry()
            }
        }
    }

    /// Longer after each failure in a row (at most a minute): every try may load the model again.
    private func waitToRetry() async {
        retriesNow = false
        let wait = min(timing.retry * (1 << min(max(failures, 1) - 1, 5)), .seconds(60))
        let end = ContinuousClock.now + wait
        while !retriesNow, !Task.isCancelled, ContinuousClock.now < end { try? await Task.sleep(for: min(timing.wait, wait)) }
    }

    private func waitUntilReady() async throws {
        while true {
            switch generator.currentStatus {
            case .ready, .loadingModel: return   // the station loads its own model
            case .offline: break   // `cantWriteReason` says why; the person can try again
            case .starting: break
            }
            try await Task.sleep(for: timing.wait)
        }
    }

    /// Waits until `seconds` more fit within the budget's ahead time.
    private func waitForRoom(_ seconds: Double, of songID: Int? = nil) async throws {
        roomWanted = seconds
        defer { roomWanted = nil }
        // Next and a retune don't wait, and nor does the rest of a song that was saved.
        while hasNoRoom(for: seconds), !quickStartNext, songID == nil || songID != keptSongID {
            if toFinish.isEmpty { try await Task.sleep(for: timing.wait) } else { await finishSavedSong() }
            try Task.checkCancellation()
        }
        try Task.checkCancellation()
    }

    /// Writes the next part of a saved song that was ended early.
    private func finishSavedSong() async {
        guard var plan = toFinish.first else { return }
        let generation = generation, before = plan.song.writtenSeconds
        let step = min(timing.stretch, plan.song.plannedLength - before)
        isFinishingSaved = true
        defer { isFinishingSaved = false }
        var goesOn = false
        do {
            let current = plan.song.snapshot, asked = plan
            let longer = try await interruptible { try await self.extend(current, by: step, asked) }
            guard generation == self.generation else { return }
            if longer.lengthSeconds > before + 0.5 {
                plan.song.snapshot = keepingMix(longer, of: plan.song.snapshot)
                let song = plan.song
                if songs[song.id] != nil { songs[song.id] = song }
                if let i = history.firstIndex(where: { $0.id == song.id }) { history[i] = song }
                goesOn = onSongGrew?(song) == true && song.plannedLength - song.writtenSeconds >= 1
            }
        } catch {
            guard generation == self.generation else { return }
            goesOn = error is CancellationError   // the Radio needed the model: later
        }
        toFinish.removeFirst()
        if goesOn { toFinish.insert(plan, at: 0) }
    }

    private func hasNoRoom(for seconds: Double) -> Bool {
        aheadNow() + seconds > pacing.budget.aheadSeconds + 0.001
    }

    /// True while the writer is waiting for the buffer to drain and there is still no room:
    /// nothing will happen until playback moves on. Lets tests wait for the writer to settle
    /// instead of sleeping a fixed time.
    var isWriterWaitingForRoom: Bool {
        guard let roomWanted, leavingID == nil else { return false }
        return hasNoRoom(for: roomWanted)
    }

    private func plan(after previous: RadioSong?, quickStart: Bool) -> Plan {
        pacing = settings.budget.effective(under: conditions())
        let mood = settings.mood
        let sameMood = previous?.moodName == mood.name && previous?.style == settings.style
        let taste = taste(for: mood.name)
        let key = sameMood ? RadioDrift.nextKey(after: previous!.key, taste: taste, using: &rng)
            : RadioDrift.firstKey(mood.key, taste: taste)
        let tempo = sameMood ? RadioDrift.nextTempo(after: previous!.tempo, around: mood.tempo, taste: taste, using: &rng)
            : RadioDrift.firstTempo(around: mood.tempo, taste: taste)
        let id = nextSongID
        nextSongID += 1
        let length = Double.random(in: timing.songLength, using: &rng).rounded()
        let busy = min(max(mood.busyness + pacing.busynessOffset + taste.busyness, 0.05), 1)
        let tracks = TrackID.core
        var snapshot = SongSnapshot.empty(style: settings.style, length: 0, tracks: tracks)
        snapshot.effects = mood.effects.withoutBackground
        let song = RadioSong(id: id, title: title(for: mood), moodName: mood.name, style: settings.style,
                             key: key, tempo: tempo, plannedLength: length, snapshot: snapshot)
        return Plan(song: song,
                    model: generator.finetunedStyles.contains(settings.style) ? .fineTuned : .pretrained,
                    busyness: Dictionary(uniqueKeysWithValues: tracks.map { ($0, busy) }),
                    noteLength: Dictionary(uniqueKeysWithValues: tracks.map { ($0, mood.noteLength) }),
                    music: MusicSettings(key: key, strictKey: false, tempo: tempo, groove: mood.groove, dynamics: mood.dynamics),
                    isIntro: previous == nil || quickStart)
    }

    private func writeSong(after previous: RadioSong?, quickStart: Bool = false, generation: Int) async throws -> RadioSong {
        let opening = previous == nil || quickStart ? timing.intro : timing.opening
        if !quickStart {   // someone is waiting for a quick start: no waiting for room
            try await waitForRoom(opening)
            if quickStartNext { throw CancellationError() }   // retuned meanwhile: start over quickly
        }
        // Planned only now, after any wait, so it takes the mood chosen meanwhile.
        let plan = plan(after: previous, quickStart: quickStart)
        var song = plan.song
        let first = try await interruptible { try await self.generate(plan, length: opening) }
        guard generation == self.generation else { throw CancellationError() }
        // Another mood was chosen just as this was done: it is not the song to play.
        guard song.moodName == settings.mood.name, song.style == settings.style else { throw CancellationError() }
        quickStartNext = false
        demoSongID = nil
        song.snapshot = keepingMix(first, of: song.snapshot)
        songs[song.id] = song
        writingSongID = song.id
        defer { if writingSongID == song.id { writingSongID = nil } }
        songsWritten += 1
        lastError = nil
        writingProblem = nil
        failures = 0
        queue.append(.cut(song.snapshot, songID: song.id, from: 0, to: song.writtenSeconds, startsSong: true))

        while song.plannedLength - song.writtenSeconds >= 1, skippedSongID != song.id {
            let step = min(timing.stretch, song.plannedLength - song.writtenSeconds)
            try await waitForRoom(step, of: song.id)
            if skippedSongID == song.id { break }
            let before = song.writtenSeconds
            let longer: SongSnapshot
            do {
                let current = song.snapshot
                longer = try await interruptible { try await self.extend(current, by: step, plan) }
            } catch where skippedSongID == song.id && generation == self.generation {
                break   // skipped while it was being extended
            }
            guard generation == self.generation else { throw CancellationError() }
            if skippedSongID == song.id { break }
            guard longer.lengthSeconds > before + 0.5 else { break }   // the model can't go further
            song.snapshot = keepingMix(longer, of: song.snapshot)
            songs[song.id] = song
            queue.append(.cut(song.snapshot, songID: song.id, from: before, to: song.writtenSeconds, startsSong: false))
            if onSongGrew?(song) != true, keptSongID == song.id { keptSongID = nil }   // changed or deleted: no hurry
        }
        if skippedSongID == song.id, song.plannedLength - song.writtenSeconds >= 1 {
            var rest = plan
            rest.song = song
            if keptSongID == song.id { toFinish.append(rest) } else { cutShort[song.id] = rest }
            cutShort = cutShort.filter { $0.key > song.id - Self.historyLimit }
        }
        finished.append(song.id)
        songLog.append(RadioSongSummary(id: song.id, key: song.key, tempo: song.tempo, length: song.writtenSeconds))
        if songLog.count > 50 { songLog.removeFirst(songLog.count - 50) }
        return song
    }

    /// Runs a generator job so that `skip` (through `job`) or stopping the writer can cancel it.
    private func interruptible(_ work: @escaping @MainActor () async throws -> SongSnapshot) async throws -> SongSnapshot {
        let task = Task { @MainActor in try await work() }
        job = task
        defer { if job == task { job = nil } }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    /// The generator's notes with the station's mix (the mood's warmth, reverb and vinyl).
    private func keepingMix(_ written: SongSnapshot, of song: SongSnapshot) -> SongSnapshot {
        var result = written
        result.effects = song.effects
        return result
    }

    /// How much of the time the job running now may keep the model busy: the budget's share, or no
    /// resting at all when someone is waiting for the music (first tune-in, a skip, a new mood) or
    /// it is about to run out. A hot device keeps resting then, and may repeat a little.
    private func busyShareNow() -> Double {
        if state == .tuningIn || isRetuning || leavingID != nil || demoSongID != nil { return 1 }
        if state != .paused, !conditions().isHot,
           state == .fallingBehind || aheadNow() < RadioBudget.lowWater { return 1 }
        return pacing.busyShare
    }

    private func newPace() -> RadioPace {
        let new = RadioPace(share: busyShareNow())
        pace = new
        return new
    }

    private func generate(_ plan: Plan, length: Double) async throws -> SongSnapshot {
        let seed = UInt32.random(in: 0...UInt32.max, using: &rng)
        let tracks = plan.song.snapshot.trackIDs
        if let paced = generator as? PacedGenerating {
            return try await paced.pacedGenerate(style: plan.song.style, length: length, seed: seed, tracks: tracks,
                                                 busyness: plan.busyness, noteLength: plan.noteLength,
                                                 music: plan.music, pacing: pacing, pace: newPace())
        }
        for try await event in generator.generate(style: plan.song.style, model: plan.model, length: length, seed: seed,
                                                  tracks: tracks, busyness: plan.busyness, noteLength: plan.noteLength,
                                                  music: plan.music, keeping: nil, locked: []) {
            if case .finished(let song) = event { return song }
        }
        try Task.checkCancellation()
        throw RadioError.noSong
    }

    private func extend(_ song: SongSnapshot, by seconds: Double, _ plan: Plan) async throws -> SongSnapshot {
        let seed = UInt32.random(in: 0...UInt32.max, using: &rng)
        pacing = settings.budget.effective(under: conditions())
        if let paced = generator as? PacedGenerating {
            return try await paced.pacedExtend(song, by: seconds, seed: seed, busyness: plan.busyness,
                                               noteLength: plan.noteLength, music: plan.music, pacing: pacing, pace: newPace())
        }
        return try await generator.extend(song, by: seconds, model: plan.model, seed: seed, busyness: plan.busyness,
                                          noteLength: plan.noteLength, music: plan.music)
    }

    struct RadioError: LocalizedError {
        let errorDescription: String?
        static let noSong = RadioError(errorDescription: "The generator finished without a song.")
    }
}
