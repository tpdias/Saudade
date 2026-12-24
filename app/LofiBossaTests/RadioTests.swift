import XCTest
@testable import LofiBossa

/// The Radio engine (R2): buffer, songs and crossfades, pacing, never silent, overlap-add.
/// The station runs against `FakeGeneratorClient`, a fake renderer at 100 frames a second (so
/// hours of station time cost nothing) and a fake output whose clock the test moves.
@MainActor
final class RadioTests: XCTestCase {

    // MARK: Fakes

    /// Plays nothing; its clock moves when the test says so. Time that passes while playing with
    /// nothing queued counts as silence.
    final class ManualOutput: RadioOutput {
        let sampleRate: Double
        private(set) var segments: [RadioSegment] = []
        private(set) var scheduledSeconds = 0.0
        private(set) var playedSeconds = 0.0
        private(set) var isPlaying = false
        private(set) var silentSeconds = 0.0
        private var segmentEnds: [Double] = []

        init(sampleRate: Double) { self.sampleRate = sampleRate }

        func schedule(_ segment: RadioSegment) {
            segments.append(segment)
            scheduledSeconds += segment.seconds(at: sampleRate)
            segmentEnds.append(scheduledSeconds)
        }
        /// A segment stays in memory until it has been played to its end.
        var secondsInMemory: Double {
            zip(segments, segmentEnds).filter { $0.1 > playedSeconds }.reduce(0) { $0 + $1.0.seconds(at: sampleRate) }
        }
        var playFailure: Error?
        var onStop: ((Error?) -> Void)?
        func play() throws {
            if let playFailure { throw playFailure }
            isPlaying = true
        }
        func pause() { isPlaying = false }
        func stop() { isPlaying = false; playedSeconds = 0; scheduledSeconds = 0; segments = []; segmentEnds = [] }
        func setBackground(_ background: BackgroundSound) {}
        var level: Float = 1
        private(set) var changeOvers = 0
        /// The old music's fade isn't kept: only the new one counts from here.
        func changeOver(fade seconds: Double) {
            changeOvers += 1
            playedSeconds = 0; scheduledSeconds = 0; segments = []; segmentEnds = []
        }

        func advance(_ seconds: Double) {
            guard isPlaying else { return }
            let step = min(seconds, max(0, scheduledSeconds - playedSeconds))
            playedSeconds += step
            silentSeconds += seconds - step
        }

        /// Every sample scheduled so far, left channel.
        var stream: [Float] { segments.flatMap { $0.channels[0] } }
    }

    /// A stretch becomes a flat 0.5 for its length, with a tail decaying to 0.
    final class FakeRenderer: RadioRendering {
        let sampleRate = 100.0
        private(set) var renders = 0
        private(set) var renderedLengths: [Double] = []
        func render(_ song: SongSnapshot, tail: Double) async throws -> [[Float]] {
            renders += 1
            renderedLengths.append(song.lengthSeconds)
            let body = Int(song.lengthSeconds * sampleRate), tailFrames = Int(tail * sampleRate)
            let channel = [Float](repeating: 0.5, count: body)
                + (0..<tailFrames).map { 0.5 * Float(tailFrames - $0) / Float(tailFrames) }
            return [channel, channel]
        }
    }

    private var testTiming: RadioStation.Timing {
        var t = RadioStation.Timing()
        t.tick = nil
        t.wait = .milliseconds(1)
        t.retry = .milliseconds(5)
        return t
    }

    private func makeStation(budget: RadioBudget, delay: Duration = .zero,
                             conditions: RadioConditions = RadioConditions(),
                             demo: @escaping (MusicStyle) -> SongSnapshot? = { _ in nil },
                             renderer: FakeRenderer = FakeRenderer())
        -> (RadioStation, ManualOutput, FakeGeneratorClient) {
        let fake = FakeGeneratorClient()
        fake.delay = delay
        let output = ManualOutput(sampleRate: renderer.sampleRate)
        let station = RadioStation(generator: fake, settings: RadioSettings(mood: ScenePreset.all[0], budget: budget),
                                   output: output, renderer: renderer, conditions: { conditions },
                                   timing: testTiming, seed: 7, demo: demo)
        return (station, output, fake)
    }

    /// Lets the writer task run, then pumps.
    private func settle(_ station: RadioStation, ms: Int = 4) async {
        try? await Task.sleep(for: .milliseconds(ms))
        await station.pump()
    }

    /// Pumps until the writer has written all it may and is waiting for playback to move on:
    /// a condition rather than a fixed sleep, so a loaded machine (the suite in parallel) can't
    /// make the buffer look short.
    private func settleUntilWriterWaits(_ station: RadioStation, timeout: Double = 5) async {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            await station.pump()
            if station.isWriterWaitingForRoom || station.state == .idle { return }
            if Date() > deadline { return XCTFail("the writer never settled") }
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    private func tuneIn(_ station: RadioStation, timeout: Double = 5) async throws {
        station.start()
        let deadline = Date().addingTimeInterval(timeout)
        while station.state == .tuningIn {
            XCTAssertLessThan(Date(), deadline, "never tuned in")
            if Date() > deadline { throw XCTSkip("timed out") }
            await settle(station)
        }
    }

    // MARK: Buffer

    func testTheBufferStaysWithinTheBudget() async throws {
        for budget in [RadioBudget.eco, .balanced] {
            let (station, output, _) = makeStation(budget: budget)
            try await tuneIn(station)
            XCTAssertEqual(station.state, .playing)
            var lowest = Double.infinity, highest = 0.0, mostInMemory = 0.0
            for second in 0..<420 {
                output.advance(1)
                await settleUntilWriterWaits(station)
                highest = max(highest, station.secondsAhead)
                if second > 20 { lowest = min(lowest, station.secondsAhead) }
                mostInMemory = max(mostInMemory, station.audioSecondsInMemory)
                XCTAssertNotEqual(station.state, .fallingBehind, "\(budget) fell behind at \(second) s")
            }
            XCTAssertLessThanOrEqual(highest, budget.aheadSeconds + 0.01, "\(budget) wrote past its budget")
            XCTAssertGreaterThanOrEqual(lowest, budget.aheadSeconds - 30 - 3, "\(budget) let the buffer run down")
            XCTAssertLessThanOrEqual(mostInMemory, 3 * 30, "at most three 30 s stretches of audio in memory")
            XCTAssertEqual(output.silentSeconds, 0)
            XCTAssertGreaterThanOrEqual(station.songLog.count, 2, "\(budget): 7 minutes hold at least two songs")
            station.stop()
            XCTAssertEqual(station.state, .idle)
        }
    }

    func testAHotDeviceDropsOneLevelAndWritesSparser() {
        let hot = RadioConditions(thermalState: .serious, isLowPowerMode: false)
        let saving = RadioConditions(thermalState: .nominal, isLowPowerMode: true)
        XCTAssertEqual(RadioBudget.fast.effective(under: hot).budget, .balanced)
        XCTAssertEqual(RadioBudget.balanced.effective(under: saving).budget, .eco)
        XCTAssertEqual(RadioBudget.eco.effective(under: hot).budget, .eco)
        XCTAssertEqual(RadioBudget.fast.effective(under: hot).busynessOffset, -0.15)
        XCTAssertEqual(RadioBudget.fast.effective(under: RadioConditions()).busyShare, 1)
        XCTAssertEqual(RadioBudget.fast.effective(under: RadioConditions()).computeUnit, .fastest)
        XCTAssertEqual(RadioBudget.eco.effective(under: RadioConditions()).computeUnit, .neuralEngine)
    }

    func testAHotDeviceGetsSparserSongs() async throws {
        let (station, _, fake) = makeStation(budget: .fast, conditions: RadioConditions(thermalState: .critical))
        try await tuneIn(station)
        XCTAssertEqual(station.pacing.budget, .balanced)
        let mood = ScenePreset.all[0]
        XCTAssertEqual(fake.lastGenerateBusyness[.piano] ?? -1, mood.busyness - 0.15, accuracy: 1e-9)
        station.stop()
    }

    // MARK: Songs

    func testSongsLastTwoToThreeMinutesAndTheNextCrossfadesIn() async throws {
        let (station, output, fake) = makeStation(budget: .fast)
        try await tuneIn(station)
        let deadline = Date().addingTimeInterval(20)
        while station.songLog.count < 4, Date() < deadline {
            output.advance(5)
            await settle(station)
        }
        let songs = station.songLog
        XCTAssertGreaterThanOrEqual(songs.count, 4)
        for song in songs {
            XCTAssert((120...180).contains(song.length), "song \(song.id) is \(song.length) s")
        }
        // Small drift between songs: tempo within 6 BPM, key the same or a neighbour.
        for (a, b) in zip(songs, songs.dropFirst()) {
            XCTAssertLessThanOrEqual(abs(a.tempo - b.tempo), 6)
            XCTAssert(a.key == b.key || RadioDrift.neighbours(of: a.key).contains(b.key), "\(a.key) -> \(b.key)")
        }
        // The writer goes straight on to the next song, and the fake counts a `generate` when it
        // is called while the station counts the song only once it returns. Count once the writer
        // is waiting for room: then no `generate` is in flight.
        await settleUntilWriterWaits(station)
        XCTAssertEqual(fake.generateCalls, station.songsWritten, "one generate per song, the rest is extend")
        XCTAssert(fake.extendCalls.allSatisfy { $0 <= 30 })

        // Every song after the first starts with a 4 s crossfade, and only there.
        let marks = output.segments.flatMap(\.marks)
        let starts = marks.filter { $0.crossfadeFrames > 0 }
        XCTAssertFalse(starts.contains { $0.isFiller }, "no fillers when the generator keeps up")
        XCTAssertTrue(starts.allSatisfy { $0.crossfadeFrames == 400 && $0.songTime == 0 })
        for id in songs.dropFirst().map(\.id) {
            XCTAssert(starts.contains { $0.songID == id }, "song \(id) didn't crossfade in")
        }
        // The music never drops out at a song change (the fake's stretches are a flat 0.5).
        let stream = output.stream
        XCTAssertGreaterThan(stream.min() ?? 0, 0.4)
        XCTAssertEqual(output.silentSeconds, 0)
        station.stop()
    }

    func testTheFirstSongStartsWithATwelveSecondIntro() async throws {
        let (station, _, fake) = makeStation(budget: .eco)
        try await tuneIn(station)
        XCTAssertEqual(fake.generateCalls, 1)
        XCTAssertEqual(fake.lastGenerateMusic.tempo, ScenePreset.all[0].tempo, "the first song is the mood as it is")
        XCTAssertEqual(station.currentSong?.id, 1)
        XCTAssertGreaterThanOrEqual(station.currentSong?.writtenSeconds ?? 0, 12)
        station.stop()
    }

    // MARK: Demo first

    /// A 60 s demo song, as `DemoSongs` would give for the style.
    private func demoSong(_ style: MusicStyle) -> SongSnapshot {
        var song = FakeGeneratorClient.song(style: style, length: 60, seed: 99)
        song.detectedKey = "G minor"
        song.tempo = 70
        return song
    }

    func testTheDemoPlaysAtOnceWhileTheModelLoads() async throws {
        let renderer = FakeRenderer()
        let (station, output, fake) = makeStation(budget: .eco, demo: { self.demoSong($0) }, renderer: renderer)
        fake.currentStatus = .starting   // the model is still loading
        station.start()
        await station.pump()   // one pump: no waiting for the writer or the model
        XCTAssertEqual(station.state, .playing, "the demo is heard before the model has loaded")
        XCTAssertTrue(output.isPlaying)
        XCTAssertEqual(renderer.renderedLengths.prefix(3), [6, 8, 30], "short first stretches, so the first render is quick")
        let demo = try XCTUnwrap(station.currentSong)
        XCTAssertEqual(demo.id, 1)
        XCTAssertEqual(demo.moodName, ScenePreset.all[0].name, "it plays as the station's mood (no retuning shown)")
        XCTAssertEqual(demo.key, "G minor")
        XCTAssertEqual(demo.tempo, 70)
        XCTAssertEqual(demo.snapshot.effects.warmth, ScenePreset.all[0].effects.warmth, "with the mood's mix")
        XCTAssertFalse(station.isRetuning)
        XCTAssertEqual(station.secondsAhead, 60, accuracy: 0.01, "the whole demo is queued")
        XCTAssertEqual(fake.generateCalls, 0)
        for _ in 0..<5 {
            output.advance(1)
            await settle(station)
        }
        XCTAssertEqual(fake.generateCalls, 0, "nothing is written until the model is ready")
        XCTAssertEqual(output.silentSeconds, 0)
        station.stop()
    }

    func testTheFirstWrittenSongCrossfadesInAfterTheDemo() async throws {
        let (station, output, fake) = makeStation(budget: .eco, demo: { self.demoSong($0) })
        fake.currentStatus = .starting
        station.start()
        await station.pump()
        output.advance(3)
        fake.currentStatus = .ready   // the model has loaded
        // 57 s of the demo are still queued, more than Eco waits for: the first song is written
        // anyway, at once, as the short intro.
        let deadline = Date().addingTimeInterval(5)
        while fake.generateCalls == 0, Date() < deadline { await settle(station) }
        XCTAssertEqual(fake.generateCalls, 1, "the first song is written while the demo plays")
        XCTAssertEqual(fake.lastGenerateLength, 12)
        XCTAssertEqual(fake.lastGenerateMusic.tempo, ScenePreset.all[0].tempo, "in the mood as it is, not the demo's")
        XCTAssertEqual(station.currentSong?.id, 1, "the demo plays on")

        var waited = 0.0
        while station.currentSong?.id != 2, waited < 120 {
            output.advance(1)
            waited += 1
            await settleUntilWriterWaits(station)
        }
        XCTAssertEqual(station.currentSong?.id, 2, "the written song follows the demo")
        XCTAssertEqual(waited, 57 - 4, accuracy: 1.5, "when the demo ends (less its 4 s crossfade)")
        let marks = output.segments.flatMap(\.marks)
        let start = try XCTUnwrap(marks.first { $0.songID == 2 && $0.songTime == 0 })
        XCTAssertEqual(start.crossfadeFrames, 400, "with the usual 4 s crossfade")
        XCTAssertFalse(marks.contains { $0.isFiller }, "no fillers")
        XCTAssertEqual(output.silentSeconds, 0, "never silent")
        XCTAssertEqual(station.songsWritten, 1, "the demo doesn't count as written")
        station.stop()
    }

    func testSkippingTheDemoKeepsTheFirstSongComing() async throws {
        let (station, output, fake) = makeStation(budget: .eco, delay: .milliseconds(30), demo: { self.demoSong($0) })
        station.start()
        await station.pump()
        output.advance(2)
        await settle(station, ms: 5)   // the writer is now on its first song
        XCTAssertEqual(fake.generateCalls, 1)
        await station.skip()
        let deadline = Date().addingTimeInterval(5)
        while station.currentSong?.id != 2, Date() < deadline { await settle(station) }
        XCTAssertEqual(station.currentSong?.id, 2)
        XCTAssertEqual(fake.generateCalls, 1, "skipping the demo doesn't cancel the song being written")
        XCTAssertFalse(output.segments.flatMap(\.marks).contains { $0.songID == 1 }, "nothing of the demo is left")
        station.stop()
    }

    func testWithoutADemoTheStationTunesInAsBefore() async throws {
        let (station, _, fake) = makeStation(budget: .eco, demo: { _ in nil })
        fake.currentStatus = .starting
        station.start()
        await station.pump()
        XCTAssertEqual(station.state, .tuningIn)
        station.stop()
    }

    func testEveryStyleHasABundledDemo() throws {
        for style in MusicStyle.allCases {
            let song = try XCTUnwrap(DemoSongs.song(for: style), "no demo for \(style)")
            XCTAssertEqual(song.style, style)
            XCTAssertGreaterThanOrEqual(song.lengthSeconds, 60, "long enough to cover a cold model load")
            XCTAssertEqual(Set(song.trackIDs), Set(TrackID.core))
            for id in [TrackID.drums, .bass, .piano] {
                XCTAssertFalse(song.track(id).notes.isEmpty, "\(style) demo has no \(id)")
            }
            XCTAssertNotNil(song.tempo)
        }
    }

    func testTheSessionsRadioPlaysTheBundledDemo() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-demo-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = FakeGeneratorClient()
        fake.currentStatus = .starting
        let session = AppSession(store: ProjectStore(root: folder), generator: fake)
        let station = session.radio
        XCTAssertNotNil(DemoSongs.song(for: station.settings.style))
        station.start()
        XCTAssertGreaterThan(station.secondsAhead, 30, "the demo is queued the moment the Radio starts")
        station.stop()
    }

    // MARK: Getting a model ready early

    func testPickingAnotherStyleInTheRadioPreparesItsModel() {
        let (station, _, fake) = makeStation(budget: .eco)
        let coffee = ScenePreset.all.first { $0.style == .bossa }!
        let otherLofi = ScenePreset.all.last { $0.style == .lofi }!
        station.settings.choose(otherLofi)
        XCTAssertEqual(fake.preparedStyles, [], "same style: nothing to load")
        station.settings.choose(coffee)
        XCTAssertEqual(fake.preparedStyles, [.bossa])
        station.settings.style = .lofi
        XCTAssertEqual(fake.preparedStyles, [.bossa, .lofi])
    }

    func testCrossfadeIsEqualPower() {
        var mixer = RadioMixer(sampleRate: 100, crossfade: 4)
        let old = [[Float]](repeating: [Float](repeating: 0.6, count: 1000), count: 2)
        let new = [[Float]](repeating: [Float](repeating: 0.25, count: 1000), count: 2)
        let first = mixer.append(old, bodyFrames: 1000, startsNewSong: true, songID: 1, songTime: 0)
        XCTAssertEqual(first?.frameCount, 600, "the last 4 s are held back to crossfade")
        let second = mixer.append(new, bodyFrames: 1000, startsNewSong: true, songID: 2, songTime: 0)
        let joined = try! XCTUnwrap(second)
        XCTAssertEqual(joined.marks.last?.crossfadeFrames, 400)
        for i in stride(from: 0, to: 400, by: 50) {
            let x = Double(i) / 400 * .pi / 2
            XCTAssertEqual(Double(joined.channels[0][i]), 0.6 * cos(x) + 0.25 * sin(x), accuracy: 1e-5)
        }
        XCTAssertEqual(joined.channels[0][500], 0.25, accuracy: 1e-6)
    }

    // MARK: Pacing

    final class SlowModel: LogitsModel, @unchecked Sendable {
        func feed(_ tokens: [Int32], at start: Int) async throws -> [Float] {
            usleep(4000)   // stands in for the model computing
            return [0]
        }
    }

    func testPacedModelKeepsTheBusyShareUnderTheCap() async throws {
        for share in [0.35, 0.6] {
            let paced = PacedModel(SlowModel(), share: share)
            let clock = ContinuousClock()
            let began = clock.now
            for i in 0..<25 { _ = try await paced.feed([1], at: i) }
            let wall = (clock.now - began).seconds
            let measured = paced.busyTime.seconds / wall
            XCTAssertLessThanOrEqual(measured, share + 0.03, "busy \(measured) of the time, cap \(share)")
            XCTAssertGreaterThan(measured, share - 0.2, "it shouldn't rest far more than it needs to")
            XCTAssertLessThanOrEqual(paced.measuredShare, share + 0.03)
        }
        let unpaced = PacedModel(SlowModel(), share: 1)
        for i in 0..<5 { _ = try await unpaced.feed([1], at: i) }
        XCTAssertEqual(unpaced.restTime, .zero)
    }

    // MARK: Never silent

    func testFallingBehindRepeatsInsteadOfGoingSilent() async throws {
        let (station, output, _) = makeStation(budget: .balanced, delay: .milliseconds(400))
        try await tuneIn(station)
        var fellBehind = false
        for _ in 0..<240 {   // 4 minutes, at 1 s per 4 ms: far faster than the generator writes
            output.advance(1)
            await settle(station)
            if station.state == .fallingBehind { fellBehind = true }
        }
        XCTAssertTrue(fellBehind)
        XCTAssertGreaterThan(station.fillerCount, 0)
        XCTAssertEqual(output.silentSeconds, 0, "the station went silent")
        XCTAssertGreaterThan(output.stream.min() ?? 0, 0.4, "a filler joined with a gap")
        // Each filler starts with a crossfade (the other filler marks just continue one).
        let fillerStarts = output.segments.flatMap(\.marks).filter { $0.isFiller && $0.crossfadeFrames > 0 }
        XCTAssertEqual(fillerStarts.count, station.fillerCount, "fillers crossfade in")
        XCTAssertLessThanOrEqual(station.audioSecondsInMemory, 3 * 30)
        station.stop()
    }

    func testPausingHoldsTheBufferAndResumes() async throws {
        let (station, output, _) = makeStation(budget: .eco)
        try await tuneIn(station)
        station.pause()
        XCTAssertEqual(station.state, .paused)
        for _ in 0..<50 { output.advance(1); await settle(station) }
        XCTAssertEqual(output.playedSeconds, 0)
        XCTAssertLessThanOrEqual(station.secondsAhead, RadioBudget.eco.aheadSeconds + 0.01)
        XCTAssertEqual(station.fillerCount, 0)
        station.resume()
        XCTAssertEqual(station.state, .playing)
        station.stop()
    }

    // MARK: Rendering

    /// A note held across a stretch boundary keeps ringing into the next stretch: its release
    /// is rendered in the first stretch's tail and overlap-added onto the second.
    func testALongNoteAcrossAStretchBoundaryKeepsRinging() async throws {
        var song = SongSnapshot.empty(style: .bossa, length: 10, tracks: [.piano])
        song.effects = MixEffects(warmth: 0, reverb: 0, vinyl: 0)
        song.tracks[0].effects = TrackEffects()
        song.tracks[0].notes = [Note(pitch: 60, start: 4, duration: 3, velocity: 110)]
        let a = RadioStretch.cut(song, songID: 1, from: 0, to: 5, startsSong: true)
        let b = RadioStretch.cut(song, songID: 1, from: 5, to: 10, startsSong: false)
        XCTAssertEqual(a.notes.tracks[0].notes.count, 1)
        XCTAssertTrue(b.notes.tracks[0].notes.isEmpty, "the note belongs to the stretch it starts in")
        XCTAssertGreaterThanOrEqual(a.tail, 4, "the tail covers the note's 2 s overhang and its release")

        let renderer = RadioRenderer()
        let pcmA = try await renderer.render(a.notes, tail: a.tail)
        let pcmB = try await renderer.render(b.notes, tail: b.tail)
        let rate = renderer.sampleRate
        XCTAssertEqual(pcmA[0].count, Int(5 * rate) + Int(a.tail * rate))

        var mixer = RadioMixer(sampleRate: rate, crossfade: 1)
        var stream: [Float] = []
        for (stretch, pcm) in [(a, pcmA), (b, pcmB)] {
            if let segment = mixer.append(pcm, bodyFrames: Int(stretch.duration * rate), startsNewSong: stretch.startsSong,
                                          songID: 1, songTime: stretch.songTime) {
                stream += segment.channels[0]
            }
        }
        stream += mixer.flush()?.channels[0] ?? []

        func rms(_ samples: ArraySlice<Float>) -> Float {
            (samples.reduce(0) { $0 + $1 * $1 } / Float(max(samples.count, 1))).squareRoot()
        }
        let window = Int(5.2 * rate)..<Int(6.5 * rate)          // just after the boundary
        let stretchBAlone = Int(0.2 * rate)..<Int(1.5 * rate)   // the same moment, in B's own render
        XCTAssertGreaterThan(rms(stream[window]), 0.003, "the note stopped at the stretch boundary")
        XCTAssertLessThan(rms(pcmB[0][stretchBAlone]), 0.0005, "stretch B alone is silent there")
        XCTAssertGreaterThan(rms(stream[Int(4.2 * rate)..<Int(4.9 * rate)]), 0.003, "the note sounds before the boundary")
    }

    /// The real player: queued audio plays, its clock moves, and played buffers are freed.
    func testThePlayerPlaysQueuedAudioAndFreesIt() async throws {
        let player = RadioPlayer()
        let rate = player.sampleRate
        let tone = (0..<Int(0.6 * rate)).map { Float(0.1 * sin(Double($0) * 2 * .pi * 440 / rate)) }
        player.schedule(RadioSegment(channels: [tone, tone], marks: []))
        player.schedule(RadioSegment(channels: [tone, tone], marks: []))
        XCTAssertEqual(player.secondsInMemory, 1.2, accuracy: 0.01)
        try player.play()
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertGreaterThan(player.playedSeconds, 0.5)
        XCTAssertLessThan(player.secondsInMemory, 1.2, "the first segment was played and freed")
        player.stop()
        XCTAssertEqual(player.playedSeconds, 0)
    }

    // MARK: Session

    func testTheSessionMakesTheRadioOnlyWhenAsked() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let session = AppSession(store: ProjectStore(root: dir), generator: FakeGeneratorClient())
        XCTAssertNil(session.radioIfCreated)
        let radio = session.radio
        XCTAssertTrue(session.radio === radio)
        XCTAssertEqual(radio.state, .idle)
    }

    // MARK: The Radio screen's actions (R3)

    func testSkipStartsTheNextSongWithAShortIntro() async throws {
        let (station, output, fake) = makeStation(budget: .eco)
        try await tuneIn(station)
        output.advance(5)
        await settle(station)
        let first = try XCTUnwrap(station.currentSong)
        let positionBefore = try XCTUnwrap(station.songPosition())
        XCTAssertEqual(positionBefore, 5, accuracy: 0.5, "the position follows playback")

        await station.skip()
        let deadline = Date().addingTimeInterval(5)
        while station.currentSong == nil || station.currentSong?.id == first.id {
            XCTAssertLessThan(Date(), deadline, "the next song never came")
            if Date() > deadline { break }
            await settle(station)
        }
        XCTAssertEqual(station.state, .playing)
        XCTAssertGreaterThan(station.currentSong?.id ?? 0, first.id)
        XCTAssertEqual(station.songPosition() ?? -1, 0, accuracy: 0.5, "the new song plays from its start")
        XCTAssertEqual(fake.lastGenerateLength, 12, "after a skip the next song opens with the short intro")
        XCTAssertTrue(station.songLog.contains { $0.id == first.id }, "the skipped song is logged as finished")
        // Nothing of the skipped song is left to play.
        XCTAssertFalse(output.segments.flatMap(\.marks).contains { $0.songID == first.id })
        station.stop()
    }

    func testChangingTheMoodRetunesSoonWithoutSilence() async throws {
        let (station, output, fake) = makeStation(budget: .balanced)
        try await tuneIn(station)
        await settleUntilWriterWaits(station)   // 90 s of the first mood written ahead
        let first = try XCTUnwrap(station.currentSong)
        XCTAssertEqual(first.moodName, "Rainy study")

        let coffee = try XCTUnwrap(ScenePreset.all.first { $0.name == "Morning coffee" })
        station.settings.choose(coffee)
        // The screen follows the new mood at once, while the old music plays on.
        XCTAssertTrue(station.isRetuning)
        XCTAssertEqual(station.shownStyle, .bossa)
        XCTAssertEqual(station.shownTitle, "Morning coffee")
        XCTAssertNil(station.shownSong)
        XCTAssertEqual(station.shownState, .tuningIn)
        XCTAssertEqual(station.state, .playing)

        // The new mood plays within what was already rendered (not the 90 s written ahead).
        var waited = 0.0
        while station.currentSong?.moodName != "Morning coffee" {
            XCTAssertLessThan(waited, 50, "the new mood never came")
            if waited >= 50 { break }
            output.advance(1)
            waited += 1
            await settle(station)
        }
        XCTAssertFalse(station.isRetuning)
        XCTAssertEqual(station.currentSong?.style, .bossa)
        XCTAssertEqual(station.shownTitle, station.currentSong?.title)
        XCTAssertEqual(fake.lastGenerateLength, 12, "the new mood opens with the short intro")
        XCTAssertEqual(output.silentSeconds, 0, "the music never stops")
        station.stop()
    }

    func testSaveSongMakesAProjectWithItsNotes() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-radio-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(root: folder)
        let (station, _, _) = makeStation(budget: .eco)
        try await tuneIn(station)
        let song = try XCTUnwrap(station.songToSave)
        let background = BackgroundSound(ambience: .rain, level: 0.3)
        let project = store.save(song, mood: station.settings.mood, background: background)
        XCTAssertEqual(project.name, song.title)
        XCTAssertEqual(project.versions.count, 1)
        XCTAssertEqual(project.currentSnapshot?.tracks.flatMap(\.notes).count, song.snapshot.tracks.flatMap(\.notes).count)
        XCTAssertGreaterThan(project.currentSnapshot?.tracks.flatMap(\.notes).count ?? 0, 0)
        XCTAssertEqual(project.currentSnapshot?.effects.background, background)
        XCTAssertEqual(project.key, song.key)
        XCTAssertEqual(project.tempo, song.tempo)
        XCTAssertEqual(store.projects.first?.id, project.id)
        if case .fromRadio(let title) = project.versions[0].kind { XCTAssertEqual(title, song.title) } else { XCTFail() }
        station.stop()
    }

    func testRadioSettingsAreRemembered() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "lfb-radio-\(UUID().uuidString)"))
        XCTAssertEqual(RadioSettings.saved(in: defaults), RadioSettings(), "first run: the first mood, Balanced")
        var settings = RadioSettings()
        settings.choose(ScenePreset.all[2])
        settings.budget = .eco
        settings.background.level = 0.8
        settings.save(in: defaults)
        let back = RadioSettings.saved(in: defaults)
        XCTAssertEqual(back, settings)
        XCTAssertEqual(back.style, ScenePreset.all[2].style, "choosing a mood brings its style")
        XCTAssertEqual(back.background.ambience, ScenePreset.all[2].effects.background.ambience)
    }

    func testPlayingAProjectPausesTheRadioAndTheRadioPausesTheProject() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-owner-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(root: folder)
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        var draft = ProjectDraft()
        draft.length = 15
        session.createProject(from: draft, generate: true)
        let model = try XCTUnwrap(session.activeModel)
        defer { model.teardown() }
        for _ in 0..<400 where model.project.versions.isEmpty || model.isGeneratorBusy {
            try? await Task.sleep(for: .milliseconds(10))
        }
        model.play()
        XCTAssertTrue(model.isPlaying)
        session.playRadio()
        XCTAssertFalse(model.isPlaying, "the Radio stops the project")
        XCTAssertNotEqual(session.radio.state, .idle)
        model.play()
        XCTAssertEqual(session.radio.state, .paused, "the project pauses the Radio")
        session.radio.stop()
        model.pause()
    }

    // MARK: History and steering

    /// Skips until a song newer than `after` plays.
    private func waitForNextSong(_ station: RadioStation, after id: Int, timeout: Double = 5) async {
        let deadline = Date().addingTimeInterval(timeout)
        while station.currentSong == nil || station.currentSong!.id <= id || station.state != .playing {
            if Date() > deadline { return XCTFail("the next song never came") }
            await settle(station)
        }
    }

    func testHistoryKeepsTheLastFiveSongsHeardWhole() async throws {
        let (station, output, _) = makeStation(budget: .eco)
        try await tuneIn(station)
        XCTAssertTrue(station.history.isEmpty)
        var heard: [Int] = []
        for _ in 0..<7 {
            output.advance(3)
            await settle(station)
            let song = try XCTUnwrap(station.currentSong)
            heard.append(song.id)
            await station.skip()
            await waitForNextSong(station, after: song.id)
        }
        XCTAssertEqual(station.history.count, RadioStation.historyLimit, "bounded at five")
        XCTAssertEqual(station.history.map(\.id), Array(heard.suffix(5).reversed()), "newest first")
        for song in station.history {
            XCTAssertGreaterThan(song.snapshot.tracks.flatMap(\.notes).count, 0, "kept whole: its notes")
        }
        let playing = try XCTUnwrap(station.currentSong)
        XCTAssertFalse(station.recentlyPlayed.contains { $0.id == playing.id })
        station.stop()
        XCTAssertEqual(station.history.first?.id, playing.id, "turning off keeps the song that was playing")
        XCTAssertEqual(station.history.count, RadioStation.historyLimit)
    }

    func testASongFromHistoryCanBeSavedInItsOwnMood() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-history-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let (station, output, _) = makeStation(budget: .eco)
        try await tuneIn(station)
        output.advance(2)
        await settle(station)
        let first = try XCTUnwrap(station.currentSong)
        await station.skip()
        await waitForNextSong(station, after: first.id)
        let coffee = try XCTUnwrap(ScenePreset.all.first { $0.name == "Morning coffee" })
        station.settings.choose(coffee)
        let old = try XCTUnwrap(station.recentlyPlayed.first)
        XCTAssertEqual(old.id, first.id)
        station.stop()

        let session = AppSession(store: ProjectStore(root: folder), generator: FakeGeneratorClient())
        _ = session.radio
        let project = try XCTUnwrap(session.saveRadioSong(old))
        XCTAssertEqual(project.name, old.title)
        let rainy = try XCTUnwrap(old.mood)
        XCTAssertEqual(project.style, .lofi)
        XCTAssertEqual(project.busyness, rainy.busyness, "saved in the mood it was written in, not the one chosen now")
        XCTAssertNotEqual(rainy.busyness, coffee.busyness)
        XCTAssertEqual(project.key, old.key)
        XCTAssertEqual(project.tempo, old.tempo)
        XCTAssertEqual(project.currentSnapshot?.tracks.flatMap(\.notes).count, old.snapshot.tracks.flatMap(\.notes).count)
        XCTAssertEqual(session.savedRadioSongs[old.id], project.id)
        XCTAssertNil(session.saveRadioSong(), "nothing playing: nothing to save")
    }

    private func song(tempo: Double, key: String = "A minor", notes: Int = 40, mood: ScenePreset = ScenePreset.all[0]) -> RadioSong {
        var snapshot = SongSnapshot.empty(style: mood.style, length: 20)
        snapshot.tracks[0].notes = (0..<notes).map { Note(pitch: 60, start: Double($0) * 0.4, duration: 0.3, velocity: 80) }
        return RadioSong(id: 1, title: "\(mood.name) · 1", moodName: mood.name, style: mood.style, key: key,
                         tempo: tempo, plannedLength: 150, snapshot: snapshot)
    }

    func testLikesAndDislikesNudgeTempoBusynessAndKeys() {
        let base = 72.0
        // 👎 on a faster song: slower, sparser (nothing to compare with), and away from its key.
        var taste = RadioDrift.nudge(RadioTaste(), .dislike, for: song(tempo: 78, key: "E minor"), around: base, reference: nil)
        XCTAssertEqual(taste.tempo, -4)
        XCTAssertEqual(taste.busyness, -0.08, accuracy: 1e-9)
        XCTAssertEqual(taste.avoidedKeys, ["E minor"])
        XCTAssertEqual(taste.readout, "Leaning slower and sparser")
        // 👍 on a slow, busier-than-usual song: tempo halfway toward it, busier, its key favoured.
        taste = RadioDrift.nudge(taste, .like, for: song(tempo: 62, key: "D minor", notes: 40), around: base, reference: 1)
        XCTAssertEqual(taste.tempo, -7)
        XCTAssertEqual(taste.busyness, 0, accuracy: 1e-9)
        XCTAssertEqual(taste.likedKeys, ["D minor"])
        XCTAssertEqual(taste.readout, "Leaning slower")
        // Bounded however many times it is pressed.
        var loud = RadioTaste()
        for _ in 0..<20 { loud = RadioDrift.nudge(loud, .dislike, for: song(tempo: 90), around: base, reference: nil) }
        XCTAssertEqual(loud.tempo, -RadioTaste.tempoLimit)
        XCTAssertEqual(loud.busyness, -RadioTaste.busynessLimit, accuracy: 1e-9)
        XCTAssertTrue(RadioTaste().isNeutral)
        XCTAssertNil(RadioTaste().readout)
    }

    func testTheDriftFollowsTheTaste() {
        var rng = SeededGenerator(seed: 3)
        // Avoided keys are never drifted into; liked neighbours come up more often.
        let avoid = RadioTaste(avoidedKeys: ["E minor"])
        for _ in 0..<300 { XCTAssertNotEqual(RadioDrift.nextKey(after: "A minor", taste: avoid, using: &rng), "E minor") }
        func share(of key: String, _ taste: RadioTaste) -> Double {
            var hits = 0
            for _ in 0..<2000 where RadioDrift.nextKey(after: "A minor", taste: taste, using: &rng) == key { hits += 1 }
            return Double(hits) / 2000
        }
        XCTAssertGreaterThan(share(of: "D minor", RadioTaste(likedKeys: ["D minor"])), share(of: "D minor", RadioTaste()) + 0.08)
        XCTAssertEqual(RadioDrift.firstKey("A minor", taste: RadioTaste(likedKeys: ["C major"], avoidedKeys: ["A minor"])), "C major")

        // A slower lean pulls the tempo down, still at most 6 BPM a song and within ±12 of the mood.
        let base = 80.0, slower = RadioTaste(tempo: -12)
        var tempo = base, sum = 0.0
        for _ in 0..<200 {
            let next = RadioDrift.nextTempo(after: tempo, around: base, taste: slower, using: &rng)
            XCTAssertLessThanOrEqual(abs(next - tempo), RadioDrift.tempoStep)
            XCTAssert((base - 12...base + 12).contains(next))
            sum += next
            tempo = next
        }
        XCTAssertLessThan(sum / 200, base - 5, "leans slower on average")
        XCTAssertEqual(RadioDrift.firstTempo(around: base, taste: slower), 68)
    }

    func testRatingASongSteersTheNextSongAndIsRemembered() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "lfb-taste-\(UUID().uuidString)"))
        let fake = FakeGeneratorClient()
        let renderer = FakeRenderer()
        let output = ManualOutput(sampleRate: renderer.sampleRate)
        let mood = ScenePreset.all[0]
        let station = RadioStation(generator: fake, settings: RadioSettings(mood: mood, budget: .eco), output: output,
                                   renderer: renderer, conditions: { RadioConditions() }, timing: testTiming, seed: 7,
                                   tasteDefaults: defaults)
        try await tuneIn(station)
        let first = try XCTUnwrap(station.currentSong)
        station.rate(.dislike)
        station.rate(.dislike)   // the same rating twice nudges once
        XCTAssertEqual(station.ratings[first.id], .dislike)
        XCTAssertEqual(station.taste.busyness, -0.08, accuracy: 1e-9)
        XCTAssertEqual(station.taste.avoidedKeys, [first.key])
        XCTAssertNotNil(station.taste.readout)

        await station.skip()
        await waitForNextSong(station, after: first.id)
        XCTAssertEqual(fake.lastGenerateBusyness[.piano] ?? -1, mood.busyness - 0.08, accuracy: 1e-9,
                       "the song written after the 👎 is sparser")
        station.stop()

        let again = RadioStation(generator: fake, settings: RadioSettings(mood: mood), output: output,
                                 renderer: renderer, timing: testTiming, tasteDefaults: defaults)
        XCTAssertEqual(again.taste, station.taste, "remembered per mood")
        XCTAssertTrue(again.taste(for: ScenePreset.all[1].name).isNeutral, "other moods untouched")
        again.resetTaste()
        XCTAssertTrue(RadioTaste.saved(in: defaults).isEmpty)
    }

    // MARK: Song names

    /// Names every song "Named N" for the given mood, counting.
    final class CountingNamer: RadioSongNaming {
        private(set) var asked = 0
        func name(mood: ScenePreset, key: String, tempo: Double, avoiding: [String]) async -> String? {
            asked += 1
            return "Named \(asked)"
        }
    }

    func testOfflineNamesComeFromTheMoodAndDontRepeat() {
        var rng = SeededGenerator(seed: 11)
        for mood in ScenePreset.all {
            XCTAssertNotNil(RadioSongNames.vocabulary[mood.name], "\(mood.name) has its own words")
            var given: [String] = []
            for _ in 0..<20 {
                let title = RadioSongNames.offline(for: mood, avoiding: given, using: &rng)
                XCTAssertFalse(given.contains(title), "\(title) repeated")
                XCTAssertFalse(title.contains(mood.name), "not the mood with a number")
                XCTAssertNotNil(RadioSongNames.clean(title), "\(title) is a fit title")
                given.append(title)
            }
        }
    }

    func testModelTitlesAreCleanedOrRefused() {
        XCTAssertEqual(RadioSongNames.clean("  “Velvet Overpass.”\n"), "Velvet Overpass")
        XCTAssertEqual(RadioSongNames.clean("Chuva na Janela"), "Chuva na Janela")
        XCTAssertNil(RadioSongNames.clean(""))
        XCTAssertNil(RadioSongNames.clean("Title: Rain"))
        XCTAssertNil(RadioSongNames.clean("A very long title that just keeps going and going on"))
        XCTAssertNil(RadioSongNames.clean("A Minor Echo"), "no key")
        XCTAssertNil(RadioSongNames.clean("GoldenHorizonBossa"), "no run-together words")
        XCTAssertEqual(RadioSongNames.clean("muted grooves"), "Muted Grooves")
    }

    func testTheNamerNamesTheNextSongAndTheFirstHasAnOfflineName() async throws {
        let namer = CountingNamer()
        let renderer = FakeRenderer()
        let output = ManualOutput(sampleRate: renderer.sampleRate)
        let station = RadioStation(generator: FakeGeneratorClient(), settings: RadioSettings(mood: ScenePreset.all[0], budget: .eco),
                                   output: output, renderer: renderer, conditions: { RadioConditions() },
                                   timing: testTiming, seed: 7, namer: namer)
        try await tuneIn(station)
        let first = try XCTUnwrap(station.currentSong)
        XCTAssertFalse(first.title.hasPrefix("Named"), "the first song can't wait for the model")
        XCTAssertFalse(first.title.contains("·"))
        XCTAssertEqual(namer.asked, 1, "the next song's name is asked for while this one plays")
        await station.skip()
        await waitForNextSong(station, after: first.id)
        XCTAssertEqual(station.currentSong?.title, "Named 1")
        station.stop()
    }
}
