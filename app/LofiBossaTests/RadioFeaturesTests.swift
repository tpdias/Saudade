import AVFoundation
import XCTest
@testable import LofiBossa

/// Next without a gap, the sleep timer, and the Radio in the mini player.
@MainActor
final class RadioFeaturesTests: XCTestCase {
    typealias ManualOutput = RadioTests.ManualOutput

    /// The sleep timer's clock, moved by the test.
    private final class Clock {
        private let start = ContinuousClock.now
        var seconds = 0.0
        var now: ContinuousClock.Instant { start + .milliseconds(Int(seconds * 1000)) }
    }

    private var clock: Clock!
    private var folder: URL!

    override func setUp() async throws {
        clock = Clock()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-radiofeatures-\(UUID().uuidString)")
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    // MARK: Helpers

    private func makeStation(budget: RadioBudget = .eco, demoSeconds: Double? = nil)
        -> (RadioStation, ManualOutput, FakeGeneratorClient) {
        var timing = RadioStation.Timing()
        timing.tick = nil
        timing.wait = .milliseconds(1)
        timing.retry = .milliseconds(1)
        let output = ManualOutput(sampleRate: 100), fake = FakeGeneratorClient(), clock = clock!
        let station = RadioStation(generator: fake, settings: RadioSettings(mood: ScenePreset.all[0], budget: budget),
                                   output: output, renderer: RadioTests.FakeRenderer(), conditions: { RadioConditions() },
                                   timing: timing, seed: 7,
                                   demo: { style in demoSeconds.map { FakeGeneratorClient.song(style: style, length: $0, seed: 99) } },
                                   now: { clock.now })
        return (station, output, fake)
    }

    private func pump(_ station: RadioStation, until done: () -> Bool, _ what: String, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(10)
        while !done() {
            if Date() > deadline { return XCTFail("never: \(what)", line: line) }
            await station.pump()
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    /// On, with the first song playing and as much written as the budget allows.
    private func tuneIn(_ station: RadioStation) async {
        station.start()
        await pump(station, until: { station.state == .playing && station.isWriterWaitingForRoom }, "tuned in")
    }

    private let coffee = ScenePreset.all.first { $0.name == "Morning coffee" }!

    // MARK: Next

    func testTheMusicPlaysOnUntilTheNextSongIsWritten() async throws {
        let (station, output, fake) = makeStation()
        await tuneIn(station)
        let first = try XCTUnwrap(station.currentSong), written = fake.generateCalls
        fake.currentStatus = .starting   // nothing can be written for now
        await station.skip()
        XCTAssertTrue(station.isNextComing)
        XCTAssertFalse(station.canSkip)
        for _ in 0..<60 {
            output.advance(1)
            await station.pump()
            await station.skip()   // again and again: nothing stacks up
            XCTAssertTrue(output.isPlaying)
            XCTAssertTrue(station.isSounding)
        }
        XCTAssertEqual(station.currentSong?.id, first.id)
        XCTAssertEqual(output.silentSeconds, 0)
        XCTAssertEqual(output.changeOvers, 0)

        fake.currentStatus = .ready
        await pump(station, until: { station.currentSong?.id != first.id }, "the next song plays")
        XCTAssertFalse(station.isNextComing)
        XCTAssertEqual(station.state, .playing)
        XCTAssertEqual(output.changeOvers, 1, "one crossfade, however often Next was pressed")
        XCTAssertEqual(fake.lastGenerateLength, 12, "a short intro")
        XCTAssertEqual(fake.generateCalls, written + 1)
        XCTAssertEqual(station.songPosition() ?? -1, 0, accuracy: 0.1)
        XCTAssertEqual(station.recentlyPlayed.first?.id, first.id)
        XCTAssertTrue(station.canSkip)
        station.stop()
    }

    func testASongAlreadyWrittenTakesOverAtOnceFromItsStart() async throws {
        let (station, output, fake) = makeStation(budget: .fast)
        await tuneIn(station)
        let first = try XCTUnwrap(station.currentSong)
        // Until some of the next song is not only written but rendered.
        await pump(station, until: {
            if output.segments.flatMap(\.marks).contains(where: { $0.songID == first.id + 1 }) { return true }
            output.advance(1)
            return false
        }, "the next song is queued")
        XCTAssertEqual(station.currentSong?.id, first.id, "not heard yet")
        let written = fake.generateCalls
        await station.skip()
        XCTAssertEqual(station.currentSong?.id, first.id + 1, "at once")
        XCTAssertEqual(output.changeOvers, 1)
        XCTAssertEqual(output.segments.first?.marks.first?.songTime, 0, "from its beginning")
        XCTAssertLessThanOrEqual(fake.generateCalls, written + 1, "nothing is written again for it")
        // Its stretches follow one another without a hole or a repeat.
        for _ in 0..<60 { output.advance(1); await station.pump() }
        let times = output.segments.flatMap(\.marks).filter { $0.songID == first.id + 1 && $0.crossfadeFrames == 0 }.map(\.songTime)
        XCTAssertEqual(times, times.sorted())
        XCTAssertEqual(output.silentSeconds, 0)
        station.stop()
    }

    func testPauseWhileTheNextSongIsComing() async throws {
        let (station, output, fake) = makeStation()
        await tuneIn(station)
        let first = station.currentSong?.id
        fake.currentStatus = .starting
        await station.skip()
        station.pause()
        XCTAssertEqual(station.state, .paused)
        XCTAssertFalse(output.isPlaying)
        fake.currentStatus = .ready
        await pump(station, until: { station.currentSong?.id != first }, "the next song is there")
        XCTAssertEqual(station.state, .paused, "it doesn't start by itself")
        XCTAssertFalse(output.isPlaying)
        station.resume()
        XCTAssertEqual(station.state, .playing)
        XCTAssertTrue(output.isPlaying)
        station.stop()
    }

    func testTurnOffWhileTheNextSongIsComing() async throws {
        let (station, output, fake) = makeStation()
        await tuneIn(station)
        fake.currentStatus = .starting
        await station.skip()
        let written = fake.generateCalls
        station.stop()
        XCTAssertEqual(station.state, .idle)
        XCTAssertFalse(station.isNextComing)
        fake.currentStatus = .ready
        for _ in 0..<20 { await station.pump(); try? await Task.sleep(for: .milliseconds(1)) }
        XCTAssertFalse(output.isPlaying)
        XCTAssertEqual(fake.generateCalls, written)
    }

    func testNextWhilePausedTunesInToTheNextSong() async throws {
        let (station, output, _) = makeStation()
        await tuneIn(station)
        let first = station.currentSong?.id
        station.pause()
        await station.skip()
        await pump(station, until: { station.state == .playing }, "it plays")
        XCTAssertNotEqual(station.currentSong?.id, first)
        XCTAssertTrue(output.isPlaying)
        station.stop()
    }

    func testANewMoodTakesOverWithoutWaitingForWhatWasRendered() async throws {
        let (station, output, _) = makeStation(budget: .balanced)
        await tuneIn(station)
        XCTAssertGreaterThan(output.scheduledSeconds - output.playedSeconds, 5)
        station.settings.choose(coffee)
        XCTAssertTrue(station.isNextComing)
        XCTAssertTrue(output.isPlaying)
        // The output's clock stands still: only the writing is waited for.
        await pump(station, until: { station.currentSong?.moodName == "Morning coffee" }, "the new mood plays")
        XCTAssertEqual(output.changeOvers, 1)
        XCTAssertFalse(station.isNextComing)
        XCTAssertFalse(station.isRetuning)
        station.stop()
    }

    func testANewMoodWhileTheNextSongIsComing() async throws {
        let (station, output, fake) = makeStation()
        await tuneIn(station)
        let first = station.currentSong?.id
        fake.currentStatus = .starting
        await station.skip()
        station.settings.choose(coffee)
        fake.currentStatus = .ready
        await pump(station, until: { station.currentSong?.id != first }, "the next song plays")
        XCTAssertEqual(station.currentSong?.moodName, "Morning coffee")
        XCTAssertEqual(output.changeOvers, 1)
        station.stop()
    }

    func testNextIsOffWhenNothingCanBeWritten() async throws {
        let (station, output, fake) = makeStation()
        await tuneIn(station)
        await fakeSkipThenLoseTheModel(station, fake)
        XCTAssertFalse(station.isNextComing, "it says why it can't, not that a song is coming")
        XCTAssertFalse(station.canSkip)
        for _ in 0..<120 { output.advance(1); await station.pump() }
        XCTAssertTrue(station.isSounding)
        XCTAssertEqual(output.silentSeconds, 0)
        station.stop()
    }

    private func fakeSkipThenLoseTheModel(_ station: RadioStation, _ fake: FakeGeneratorClient) async {
        fake.currentStatus = .starting
        await station.skip()
        fake.currentStatus = .offline(reason: "No model")
    }

    /// The real player: the clock starts again for the new song, and Pause ends the crossfade.
    func testThePlayerChangesOver() async throws {
        let player = RadioPlayer()
        func quiet(_ seconds: Double) -> RadioSegment {
            let channel = [Float](repeating: 0.001, count: Int(seconds * player.sampleRate))
            return RadioSegment(channels: [channel, channel], marks: [])
        }
        player.schedule(quiet(3))
        try player.play()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertGreaterThan(player.playedSeconds, 0.1)
        for _ in 0..<2 {   // the second one interrupts the first one's crossfade
            player.changeOver(fade: 0.3)
            player.schedule(quiet(2))
            try player.play()
            XCTAssertLessThan(player.playedSeconds, 0.1)
            XCTAssertEqual(player.secondsInMemory, 2, accuracy: 0.01)
            try await Task.sleep(for: .milliseconds(200))
        }
        player.pause()
        let paused = player.playedSeconds
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(player.playedSeconds, paused)
        try player.play()
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertGreaterThan(player.playedSeconds, paused)
        player.stop()
        XCTAssertEqual(player.playedSeconds, 0)
    }

    // MARK: Sleep timer

    /// The background sound dies away for a moment after a pause: at full volume it would swell.
    func testTheVolumeComesBackOnlyWithPlay() throws {
        let player = RadioPlayer()
        let channel = [Float](repeating: 0.001, count: Int(player.sampleRate))
        player.schedule(RadioSegment(channels: [channel, channel], marks: []))
        try player.play()
        player.level = 0
        player.pause()
        player.level = 1
        XCTAssertEqual(player.engine.mainMixerNode.outputVolume, 0)
        try player.play()
        XCTAssertEqual(player.engine.mainMixerNode.outputVolume, 1)
        XCTAssertEqual(player.engine.deviceVolume, 0, "the tests are heard through the speakers")
        player.stop()
    }

    func testTheSleepTimerFadesOutAndPauses() async throws {
        let (station, output, _) = makeStation()
        await tuneIn(station)
        station.setSleepTimer(.minutes15)
        XCTAssertEqual(station.sleepSecondsLeft, 900)
        clock.seconds = 600
        await station.pump()
        XCTAssertEqual(station.sleepSecondsLeft, 300)
        clock.seconds = 899
        await station.pump()
        XCTAssertEqual(output.level, 1)
        var levels: [Float] = []
        for second in stride(from: 900.0, to: 908, by: 1) {
            clock.seconds = second
            await station.pump()
            levels.append(output.level)
            XCTAssertEqual(station.state, .playing, "still fading")
        }
        XCTAssertEqual(levels, levels.sorted(by: >))
        XCTAssertLessThan(try XCTUnwrap(levels.last), 0.05)
        clock.seconds = 908
        await station.pump()
        XCTAssertEqual(station.state, .paused)
        XCTAssertFalse(output.isPlaying)
        XCTAssertEqual(station.sleepTimer, .off)
        XCTAssertNil(station.sleepSecondsLeft)
        XCTAssertEqual(output.level, 1, "Play is heard again")
        station.resume()
        await station.pump()
        XCTAssertEqual(station.state, .playing)
        station.stop()
    }

    func testTheSleepTimerCountsWhilePausedAndTurnOffCancelsIt() async throws {
        let (station, _, _) = makeStation()
        station.setSleepTimer(.minutes30)
        XCTAssertEqual(station.sleepTimer, .off, "only while the Radio is on")
        await tuneIn(station)
        station.setSleepTimer(.minutes30)
        station.pause()
        clock.seconds = 60
        await station.pump()
        XCTAssertEqual(station.sleepSecondsLeft, 29 * 60, "real time")
        station.resume()
        XCTAssertEqual(station.sleepTimer, .minutes30)
        station.stop()
        XCTAssertEqual(station.sleepTimer, .off)
        station.start()
        XCTAssertEqual(station.sleepTimer, .off)
        XCTAssertNil(station.sleepSecondsLeft)
        station.stop()
    }

    func testUsingTheControlsDuringTheFadeKeepsTheRadioOn() async throws {
        let (station, output, _) = makeStation()
        await tuneIn(station)
        func startFading() async {
            station.setSleepTimer(.minutes15)
            clock.seconds += 904
            await station.pump()   // it is noticed four seconds in
            clock.seconds += 2
            await station.pump()
            XCTAssertLessThan(output.level, 1)
        }
        await startFading()
        station.setSleepTimer(.off)
        XCTAssertEqual(output.level, 1)
        await startFading()
        await station.skip()
        XCTAssertEqual(output.level, 1)
        XCTAssertEqual(station.sleepTimer, .off)
        await pump(station, until: { station.state == .playing && !station.isNextComing }, "the next song plays")
        await startFading()
        station.pause()
        station.resume()
        clock.seconds += 60
        await station.pump()
        XCTAssertEqual(output.level, 1)
        XCTAssertEqual(station.state, .playing)
        station.stop()
    }

    func testTheSleepTimerEndsWithTheSong() async throws {
        let (station, output, _) = makeStation()
        await tuneIn(station)
        station.setSleepTimer(.endOfSong)
        let first = try XCTUnwrap(station.currentSong)
        XCTAssertEqual(Double(station.sleepSecondsLeft ?? 0), first.plannedLength - 4, accuracy: 2)
        var lowest: Float = 1, waited = 0
        while station.state != .paused, waited < 300 {
            output.advance(1)
            waited += 1
            await station.pump()
            await pump(station, until: { station.isWriterWaitingForRoom || station.state == .paused }, "the writer settles")
            if station.state != .paused { lowest = min(lowest, output.level) }
        }
        XCTAssertEqual(station.state, .paused)
        XCTAssertEqual(Double(waited), first.plannedLength - 4, accuracy: 2, "where the next song would come in")
        XCTAssertLessThan(lowest, 0.1, "it faded out")
        XCTAssertEqual(output.level, 1)
        XCTAssertEqual(station.sleepTimer, .off)
        XCTAssertEqual(output.silentSeconds, 0)
        station.resume()
        output.advance(3)
        await station.pump()
        XCTAssertEqual(station.state, .playing)
        XCTAssertEqual(station.currentSong?.id, first.id + 1, "Play goes on with the next song")
        station.stop()
    }

    func testEndOfSongAfterNextIsTheNewSong() async throws {
        let (station, _, _) = makeStation()
        await tuneIn(station)
        let first = station.currentSong?.id
        station.setSleepTimer(.endOfSong)
        await station.skip()
        await pump(station, until: { station.currentSong?.id != first }, "the next song plays")
        await station.pump()
        XCTAssertEqual(station.state, .playing)
        XCTAssertEqual(station.sleepTimer, .endOfSong)
        XCTAssertGreaterThan(station.sleepSecondsLeft ?? 0, 60)
        station.stop()
    }

    // MARK: Mini player

    private func isRadio(_ content: AppSession.MiniPlayerContent?) -> Bool {
        if case .radio? = content { true } else { false }
    }

    func testTheRadioGoesToTheMiniPlayerWhenItsPageIsLeft() async throws {
        let (station, output, _) = makeStation()
        let session = AppSession(store: ProjectStore(root: folder), generator: FakeGeneratorClient(), radio: station)
        session.openRadio()
        XCTAssertNil(session.miniPlayer)
        session.playRadio()
        await pump(station, until: { station.state == .playing }, "tuned in")
        XCTAssertNil(session.miniPlayer, "its page has the controls")
        station.setSleepTimer(.minutes60)

        session.selection = .allProjects
        XCTAssertTrue(output.isPlaying, "leaving doesn't stop it")
        XCTAssertEqual(station.state, .playing)
        XCTAssertEqual(station.sleepTimer, .minutes60)
        XCTAssertTrue(isRadio(session.miniPlayer))
        XCTAssertEqual(MiniPlayer.status(of: station), L("Playing · Radio"))
        session.toggleRadio()
        XCTAssertTrue(isRadio(session.miniPlayer), "paused, it stays")
        XCTAssertEqual(MiniPlayer.status(of: station), L("Paused · Radio"))
        session.openRadio()
        XCTAssertNil(session.miniPlayer)
        session.selection = .allProjects
        station.stop()
        XCTAssertNil(session.miniPlayer)
    }

    func testTheMiniPlayerShowsASongOrTheRadioNeverBoth() async throws {
        let (station, output, _) = makeStation()
        let store = ProjectStore(root: folder)
        let session = AppSession(store: store, generator: FakeGeneratorClient(), radio: station)
        session.playRadio()
        await pump(station, until: { station.state == .playing }, "tuned in")
        let project = try XCTUnwrap(session.saveRadioSong())
        XCTAssertTrue(isRadio(session.miniPlayer))

        session.togglePlayInBackground(project)
        XCTAssertEqual(station.state, .paused)
        XCTAssertFalse(output.isPlaying)
        guard case .song(let model)? = session.miniPlayer else { return XCTFail("the song is what plays") }
        XCTAssertEqual(model.project.id, project.id)

        session.playRadio()
        XCTAssertTrue(isRadio(session.miniPlayer))
        XCTAssertFalse(model.isPlaying)
        XCTAssertNil(session.backgroundModel)
        station.stop()
    }
}
