import AVFoundation
import MediaPlayer
import XCTest
@testable import LofiBossa

/// The Radio when things aren't perfect: a model that takes time, or can't write at all, sound
/// that stops underneath it, and songs saved while they are still being written.
@MainActor
final class RadioFixesTests: XCTestCase {
    typealias ManualOutput = RadioTests.ManualOutput

    private var folder: URL!
    private var store: ProjectStore!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-radiofix-\(UUID().uuidString)")
        store = ProjectStore(root: folder)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    // MARK: Helpers

    private var timing: RadioStation.Timing {
        var t = RadioStation.Timing()
        t.tick = nil
        t.wait = .milliseconds(1)
        t.retry = .milliseconds(1)
        return t
    }

    private func makeStation(_ generator: any GeneratorClient, budget: RadioBudget = .eco,
                             conditions: RadioConditions = RadioConditions(), demoSeconds: Double? = nil)
        -> (RadioStation, ManualOutput) {
        let output = ManualOutput(sampleRate: 100)
        let station = RadioStation(generator: generator, settings: RadioSettings(mood: ScenePreset.all[0], budget: budget),
                                   output: output, renderer: RadioTests.FakeRenderer(), conditions: { conditions },
                                   timing: timing, seed: 7,
                                   demo: { style in demoSeconds.map { FakeGeneratorClient.song(style: style, length: $0, seed: 99) } })
        return (station, output)
    }

    /// Pumps until `done`.
    private func pump(_ station: RadioStation, until done: () -> Bool, _ what: String, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(5)
        while !done() {
            if Date() > deadline { return XCTFail("never: \(what)", line: line) }
            await station.pump()
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    // MARK: 1. Start Radio

    func testStartRadioOpensItAndPlaysWhileOpeningOnlyOpens() async throws {
        let (station, output) = makeStation(FakeGeneratorClient())
        let session = AppSession(store: store, generator: FakeGeneratorClient(), radio: station)
        session.openRadio()
        XCTAssertEqual(session.selection, .radio)
        XCTAssertEqual(station.state, .idle)
        session.selection = .allProjects
        session.startRadio()
        XCTAssertEqual(session.selection, .radio)
        XCTAssertTrue(station.isOn)
        await pump(station, until: { station.state == .playing }, "tuned in")
        session.startRadio()   // already on: it plays on
        XCTAssertEqual(station.state, .playing)
        XCTAssertTrue(output.isPlaying)
        station.stop()
    }

    // MARK: 7. One model for every budget on iPhone and iPad

    func testFastAndBalancedUseTheSameModelWhereTheUnitIsFixed() {
        func unit(_ budget: RadioBudget, fixed: Bool) -> RadioComputeUnit {
            OnDeviceGeneratorClient.radioUnit(budget.computeUnit, hasFixedUnit: fixed)
        }
        XCTAssertEqual(unit(.fast, fixed: true), unit(.balanced, fixed: true))
        XCTAssertEqual(unit(.eco, fixed: true), .fastest, "the projects' unit: never the Neural Engine's GPU fallback")
        XCTAssertNotEqual(unit(.fast, fixed: false), unit(.balanced, fixed: false), "the Mac has a faster one")
    }

    // MARK: 2. No repeats while writing takes time

    /// Plays `minutes` of the Radio with a model that needs `work` seconds at full speed for a
    /// second of music, and returns how many repeats were heard.
    private func repeats(_ budget: RadioBudget, _ conditions: RadioConditions = RadioConditions(),
                         work: Double, minutes: Int = 8) async -> Int {
        let generator = ClockedGenerator(work: work)
        let (station, output) = makeStation(generator, budget: budget, conditions: conditions, demoSeconds: 60)
        station.start()
        await station.pump()
        for _ in 0..<(minutes * 60) {
            await pump(station, until: { generator.isBusy || station.isWriterWaitingForRoom }, "the writer settles")
            output.advance(1)
            generator.advance(1)
            await station.pump()
        }
        XCTAssertGreaterThan(station.songLog.count, 1)
        XCTAssertEqual(output.silentSeconds, 0)
        let count = station.fillerCount
        station.stop()
        generator.cancel()
        return count
    }

    func testEcoDoesntRepeatWithAModelThatTakesTime() async {
        let count = await repeats(.eco, work: 0.5)
        XCTAssertEqual(count, 0)
    }

    func testBalancedInLowPowerModeDoesntRepeat() async {
        let count = await repeats(.balanced, RadioConditions(isLowPowerMode: true), work: 0.5)
        XCTAssertEqual(count, 0)
    }

    func testAHotDeviceDoesntRepeatWithAFastModel() async {
        let count = await repeats(.balanced, RadioConditions(thermalState: .serious), work: 0.25)
        XCTAssertEqual(count, 0)
    }

    // MARK: 3. Sound that stops underneath

    func testAFailedResumeStaysPaused() async throws {
        let (station, output) = makeStation(FakeGeneratorClient())
        station.start()
        await pump(station, until: { station.state == .playing }, "tuned in")
        station.pause()
        output.playFailure = FakeGeneratorClient.Failure()
        station.resume()
        XCTAssertEqual(station.state, .paused)
        XCTAssertNotNil(station.soundProblem)
        output.playFailure = nil
        station.resume()
        XCTAssertEqual(station.state, .playing)
        XCTAssertNil(station.soundProblem)
        output.onStop?(FakeGeneratorClient.Failure())   // an output change it couldn't recover from
        XCTAssertEqual(station.state, .paused)
        XCTAssertNotNil(station.soundProblem)
        station.stop()
        XCTAssertNil(station.soundProblem)
    }

    func testAFirstPlayThatFailsIsPausedAndPlayTriesAgain() async throws {
        let (station, output) = makeStation(FakeGeneratorClient())
        output.playFailure = FakeGeneratorClient.Failure()
        station.start()
        await pump(station, until: { station.state != .tuningIn }, "it gave up tuning in")
        XCTAssertEqual(station.state, .paused)
        XCTAssertNotNil(station.soundProblem)
        output.playFailure = nil
        station.resume()
        XCTAssertEqual(station.state, .playing)
        XCTAssertTrue(output.isPlaying)
        station.stop()
    }

    func testPausingAndADeviceChangeKeepsTheMusicForPlay() async throws {
        let player = RadioPlayer()
        let quiet = [Float](repeating: 0.001, count: Int(player.sampleRate))
        player.schedule(RadioSegment(channels: [quiet, quiet], marks: []))
        try player.play()
        try await Task.sleep(for: .milliseconds(300))
        player.pause()
        let before = player.playedSeconds
        AudioGraphLock.run { player.engine.stop() }
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: player.engine)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(player.playedSeconds, before, "it stays paused")
        XCTAssertFalse(player.engine.isRunning)
        XCTAssertEqual(player.secondsInMemory, 1, accuracy: 0.01)
        try player.play()
        for _ in 0..<200 where player.secondsInMemory > 0 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(player.secondsInMemory, 0)
        player.stop()
    }

    /// What an audio device change does: the engine stops by itself and says so.
    func testThePlayerCarriesOnAfterADeviceChange() async throws {
        let player = RadioPlayer()
        let rate = player.sampleRate
        let quiet = [Float](repeating: 0.001, count: Int(1.0 * rate))
        for _ in 0..<2 { player.schedule(RadioSegment(channels: [quiet, quiet], marks: [])) }
        try player.play()
        try await Task.sleep(for: .milliseconds(500))
        let before = player.playedSeconds
        XCTAssertGreaterThan(before, 0.1)
        AudioGraphLock.run { player.engine.stop() }
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: player.engine)
        XCTAssertLessThan(player.playedSeconds, 1)
        for _ in 0..<300 where player.secondsInMemory > 0 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(player.secondsInMemory, 0, "what was left was played")
        XCTAssertEqual(player.playedSeconds, 2, accuracy: 0.5, "the clock carries on from where it was")
        player.stop()
    }

    // MARK: 4. Now Playing

    func testNowPlayingFollowsTheSongThatPausedTheRadio() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let model = try await openSong(in: session)
        session.playRadio()
        for _ in 0..<500 where !session.radio.isSounding { try await Task.sleep(for: .milliseconds(10)) }
        model.play()
        XCTAssertEqual(session.radio.state, .paused)
        try await Task.sleep(for: .milliseconds(300))
        let title = MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyTitle] as? String
        XCTAssertEqual(title, "My song")
        model.pause()
        session.radio.stop()
    }

    /// The media keys act on what sounds or sounded last, whatever else is paused.
    func testTheMediaKeysControlWhatPlayedLast() async throws {
        let (station, _) = makeStation(FakeGeneratorClient())
        let session = AppSession(store: store, generator: FakeGeneratorClient(), radio: station)
        let keys = try XCTUnwrap(session.nowPlaying)
        XCTAssertNil(keys.source)
        keys.togglePlay()
        XCTAssertFalse(station.isOn, "nothing has played: the keys do nothing")

        let model = try await openSong(in: session)
        session.playRadio()
        await pump(station, until: { station.state == .playing }, "the Radio plays")
        model.play()
        XCTAssertEqual(station.state, .paused)
        keys.togglePlay()
        XCTAssertFalse(model.isPlaying, "the key pauses the song")
        XCTAssertEqual(station.state, .paused, "and leaves the Radio alone")
        keys.togglePlay()
        XCTAssertTrue(model.isPlaying)
        keys.pause()

        session.playRadio()
        keys.togglePlay()
        XCTAssertEqual(station.state, .paused)
        XCTAssertFalse(model.isPlaying)
        keys.togglePlay()
        XCTAssertEqual(station.state, .playing)

        station.stop()
        keys.togglePlay()
        XCTAssertFalse(station.isOn, "turned off: the keys don't start it")
    }

    func testTheMediaKeysFollowASongIntoTheLibraryAndForgetADeletedOne() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let keys = try XCTUnwrap(session.nowPlaying)
        let model = try await openSong(in: session)
        let id = model.project.id
        model.play()
        keys.pause()
        session.selection = .allProjects
        XCTAssertNil(session.liveModel(for: id), "paused and left: only the library has it")
        keys.play()
        XCTAssertTrue(session.isPlayingInBackground(id))
        keys.togglePlay()
        XCTAssertFalse(session.isPlayingInBackground(id))
        XCTAssertEqual(keys.source, .song(id))
        session.delete(id)
        keys.play()
        XCTAssertNil(keys.source)
        XCTAssertNil(session.backgroundModel)
    }

    private func openSong(in session: AppSession) async throws -> ProjectViewModel {
        var project = store.create(name: "My song")
        project.lengthSeconds = 20
        store.update(project)
        session.open(project)
        let model = try XCTUnwrap(session.activeModel)
        model.generate()
        for _ in 0..<400 where model.isGeneratorBusy { try await Task.sleep(for: .milliseconds(10)) }
        return model
    }

    // MARK: 5. Saving a song being written

    private struct Saving { let session: AppSession, station: RadioStation, output: ManualOutput, song: RadioSong, project: Project }

    /// The Radio on, its first song part-written, playing and saved.
    private func saveWhileWriting() async throws -> Saving {
        let (station, output) = makeStation(FakeGeneratorClient())
        let session = AppSession(store: store, generator: FakeGeneratorClient(), radio: station)
        station.start()
        await pump(station, until: { station.state == .playing && station.isWriterWaitingForRoom }, "the first song plays")
        let song = try XCTUnwrap(station.songToSave)
        XCTAssertLessThan(song.writtenSeconds, song.plannedLength - 10, "still being written")
        let project = try XCTUnwrap(session.saveRadioSong())
        return Saving(session: session, station: station, output: output, song: song, project: project)
    }

    private func stored(_ s: Saving) throws -> Project { try XCTUnwrap(store.projects.first { $0.id == s.project.id }) }

    /// Plays until the saved song is written to its end.
    private func finishWriting(_ s: Saving) async {
        await pump(s.station, until: {
            s.output.advance(1)
            return s.station.songLog.contains { $0.id == s.song.id }
        }, "the song is finished")
    }

    func testASavedSongIsCompleted() async throws {
        let s = try await saveWhileWriting()
        await finishWriting(s)
        let project = try stored(s)
        XCTAssertEqual(project.currentSnapshot?.lengthSeconds ?? 0, s.song.plannedLength, accuracy: 1)
        XCTAssertEqual(project.versions.count, 1)
        XCTAssertEqual(project.lengthSeconds, s.song.plannedLength, accuracy: 1)
        s.station.stop()
    }

    func testSavingTwiceMakesOneProject() async throws {
        let s = try await saveWhileWriting()
        XCTAssertEqual(s.session.saveRadioSong()?.id, s.project.id)
        XCTAssertEqual(store.projects.count, 1)
        XCTAssertEqual(s.session.savedProject(ofRadioSong: s.song.id)?.id, s.project.id)
        s.station.stop()
    }

    /// Open pauses the Radio: the song is still written to its end, and the open copy gets it.
    func testTheOpenCopyIsCompletedWhileTheRadioIsPaused() async throws {
        let s = try await saveWhileWriting()
        s.station.pause()
        s.session.open(s.project)
        let model = try XCTUnwrap(s.session.activeModel)
        model.play()
        let played = s.output.playedSeconds
        await pump(s.station, until: { s.station.songLog.contains { $0.id == s.song.id } }, "the song is finished")
        XCTAssertEqual(s.output.playedSeconds, played, "the Radio stays paused")
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.duration, s.song.plannedLength, accuracy: 1)
        XCTAssertEqual(try stored(s).versions, model.project.versions)
        model.setVolume(0.3, for: .piano)
        XCTAssertEqual(try stored(s).currentSnapshot?.lengthSeconds ?? 0, s.song.plannedLength, accuracy: 1)
        model.teardown()
        s.station.stop()
    }

    /// Save, then Next: the Radio moves on, and finishes the saved song once it has written ahead.
    func testASavedSongIsFinishedAfterNext() async throws {
        let s = try await saveWhileWriting()
        await s.station.skip()
        await pump(s.station, until: { s.station.state == .playing && s.station.currentSong?.id != s.song.id },
                   "the next song plays (the one left plays on until it fades in)")
        await pump(s.station, until: { (try? stored(s))?.lengthSeconds ?? 0 >= s.song.plannedLength - 1 }, "the saved song is finished")
        XCTAssertNotEqual(s.station.currentSong?.id, s.song.id)
        XCTAssertEqual(try stored(s).versions.count, 1)
        s.station.stop()
    }

    /// Next, then Save in Recently Played.
    func testASkippedSongSavedFromTheHistoryIsFinished() async throws {
        let (station, _) = makeStation(FakeGeneratorClient())
        let session = AppSession(store: store, generator: FakeGeneratorClient(), radio: station)
        station.start()
        await pump(station, until: { station.state == .playing && station.isWriterWaitingForRoom }, "the first song plays")
        await station.skip()
        await pump(station, until: { station.state == .playing && station.isWriterWaitingForRoom }, "the next song plays")
        let song = try XCTUnwrap(station.recentlyPlayed.first)
        XCTAssertLessThan(song.writtenSeconds, song.plannedLength - 10)
        let project = try XCTUnwrap(session.saveRadioSong(song))
        await pump(station, until: { (self.store.projects.first { $0.id == project.id }?.lengthSeconds ?? 0) >= song.plannedLength - 1 },
                   "the saved song is finished")
        XCTAssertEqual(session.saveRadioSong(song)?.id, project.id)
        station.stop()
    }

    func testAFolderAndAPictureDontStopIt() async throws {
        let s = try await saveWhileWriting()
        let rain = store.createFolder(name: "Rain")
        s.session.move(s.project.id, to: rain.id)
        await finishWriting(s)
        XCTAssertEqual(try stored(s).folderID, rain.id)
        XCTAssertEqual(try stored(s).lengthSeconds, s.song.plannedLength, accuracy: 1)
        s.station.stop()
    }

    /// Nothing written later may touch a song the person has changed.
    private func checkItStopsAfter(_ what: String, line: UInt = #line, _ change: (Saving, ProjectViewModel) -> Void) async throws {
        let s = try await saveWhileWriting()
        s.session.open(s.project)
        let model = try XCTUnwrap(s.session.activeModel)
        change(s, model)
        let before = try stored(s)
        await finishWriting(s)
        var after = try stored(s)
        after.modifiedAt = before.modifiedAt
        XCTAssertEqual(after, before, what, line: line)
        if let live = s.session.activeModel { XCTAssertEqual(live.project.versions, after.versions, what, line: line) }
        s.session.activeModel?.teardown()
        s.station.stop()
    }

    func testAChangedSongGetsNothingMore() async throws {
        try await checkItStopsAfter("a new mix") { _, model in model.setVolume(0.2, for: .bass) }
        try await checkItStopsAfter("a cut section") { _, model in
            model.selectSection(track: .piano, from: 2, to: 6)
            model.deleteSection()
        }
        try await checkItStopsAfter("an edit undone") { _, model in
            model.selectSection(track: .piano, from: 2, to: 6)
            model.deleteSection()
            model.undoVersion()
        }
        try await checkItStopsAfter("an open piano roll") { _, model in model.openEditor(for: .piano) }
        try await checkItStopsAfter("a new tempo") { _, model in model.setTempo(99) }
        try await checkItStopsAfter("renamed in the library") { s, _ in s.session.rename(s.project.id, to: "Mine") }
    }

    func testATakeOfTheSavedSongIsNotOverwritten() async throws {
        let s = try await saveWhileWriting()
        s.session.open(s.project)
        let model = try XCTUnwrap(s.session.activeModel)
        (s.session.generator as? FakeGeneratorClient)?.delay = .milliseconds(100)
        model.extend()
        await finishWriting(s)
        for _ in 0..<400 where model.isGeneratorBusy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.project.versions.count, 2)
        XCTAssertEqual(model.project.versions[0].snapshot, s.project.versions[0].snapshot)
        XCTAssertEqual(try stored(s).versions, model.project.versions)
        model.teardown()
        s.station.stop()
    }

    func testUndoingADeleteBringsBackTheSongAsItWas() async throws {
        let s = try await saveWhileWriting()
        s.session.delete(s.project.id)
        XCTAssertNil(s.session.savedProject(ofRadioSong: s.song.id))
        try XCTUnwrap(s.session.toast?.action).perform()
        await finishWriting(s)
        let project = try stored(s)
        XCTAssertNil(project.deletedAt)
        XCTAssertEqual(project.versions, s.project.versions)
        XCTAssertEqual(project.lengthSeconds, s.project.lengthSeconds)
        s.station.stop()
    }

    func testSavingAgainAfterADelete() async throws {
        let s = try await saveWhileWriting()
        s.session.delete(s.project.id)
        await finishWriting(s)
        XCTAssertNotNil(try stored(s).deletedAt)
        XCTAssertEqual(s.session.saveRadioSong(s.song)?.id, s.project.id, "the same one, back from Recently Deleted")
        XCTAssertNil(try stored(s).deletedAt)
        store.permanentlyDelete(s.project)
        let again = try XCTUnwrap(s.session.saveRadioSong(s.song))
        XCTAssertNotEqual(again.id, s.project.id)
        XCTAssertEqual(again.lengthSeconds, s.song.plannedLength, accuracy: 1, "with all that was written since")
        XCTAssertEqual(store.projects.count, 1)
        s.station.stop()
    }

    // MARK: 6. No model

    func testTheWholeDemoLoopsWhileNothingCanBeWritten() async throws {
        let generator = FakeGeneratorClient()
        generator.currentStatus = .offline(reason: "No model")
        let (station, output) = makeStation(generator, demoSeconds: 70)
        station.start()
        for _ in 0..<300 {
            await station.pump()
            output.advance(1)
        }
        XCTAssertEqual(output.silentSeconds, 0)
        let marks = output.segments.flatMap(\.marks)
        XCTAssertGreaterThanOrEqual(marks.filter { $0.songTime == 0 && $0.frame == 0 }.count, 4, "it starts again from the beginning")
        XCTAssertTrue(marks.filter { $0.crossfadeFrames > 0 }.allSatisfy { $0.songTime == 0 }, "a crossfade only where it starts again")
        XCTAssertTrue(marks.contains { $0.songTime == 30 && $0.isFiller }, "and plays on to its second half")
        station.stop()
    }

    func testNoModelSaysWhyAndTryAgainStartsWriting() async throws {
        let generator = FakeGeneratorClient()
        generator.currentStatus = .offline(reason: "No model")
        let (station, output) = makeStation(generator, demoSeconds: 70)
        station.start()
        for _ in 0..<100 { await station.pump(); output.advance(1) }
        XCTAssertEqual(station.cantWriteReason, "No model")
        XCTAssertEqual(station.shownState, .playing)
        XCTAssertFalse(station.canSkip)
        await station.skip()
        XCTAssertTrue(station.isSounding, "Next would only bring silence")

        generator.statusAfterRestart = .ready
        station.tryAgain()
        await pump(station, until: { station.songsWritten == 1 }, "it writes again")
        XCTAssertNil(station.cantWriteReason)
        XCTAssertTrue(station.canSkip)
        await pump(station, until: { output.advance(1); return station.currentSong?.id == 2 }, "the new song plays")
        XCTAssertEqual(output.silentSeconds, 0)
        station.stop()
    }

    func testAModelThatKeepsFailingSaysWhyAndTryAgainDoesntWait() async throws {
        let generator = FakeGeneratorClient()
        generator.failure = GeneratorProblem.couldNotLoad
        let (station, _) = makeStation(generator, demoSeconds: 70)
        station.start()
        await pump(station, until: { station.writingProblem != nil }, "it says so")
        XCTAssertEqual(station.cantWriteReason, GeneratorProblem.couldNotLoad.message)
        generator.failure = nil
        station.tryAgain()
        await pump(station, until: { station.songsWritten == 1 }, "it writes again")
        XCTAssertNil(station.cantWriteReason)
        station.stop()
    }
}

/// A model on the Radio's own clock: a job takes `work` seconds at full speed for each second of
/// music, longer at a smaller busy share.
@MainActor @Observable
final class ClockedGenerator: GeneratorClient, PacedGenerating {
    private let fake = FakeGeneratorClient()
    private let work: Double
    private var job: (left: Double, pace: RadioPace, done: CheckedContinuation<Void, Error>)?
    var isBusy: Bool { job != nil }

    init(work: Double) { self.work = work }

    func advance(_ seconds: Double) {
        guard var now = job else { return }
        now.left -= seconds * now.pace.share
        job = now.left > 0 ? now : nil
        if now.left <= 0 { now.done.resume() }
    }
    func cancel() {
        let done = job?.done
        job = nil
        done?.resume(throwing: CancellationError())
    }
    private func write(_ seconds: Double, _ pace: RadioPace) async throws {
        try await withCheckedThrowingContinuation { job = (seconds * work, pace, $0) }
    }

    func pacedGenerate(style: MusicStyle, length: Double, seed: UInt32, tracks: [TrackID],
                       busyness: [TrackID: Double], noteLength: [TrackID: Double], music: MusicSettings,
                       pacing: RadioPacing, pace: RadioPace) async throws -> SongSnapshot {
        try await write(length, pace)
        return FakeGeneratorClient.song(style: style, length: length, seed: seed, tracks: tracks)
    }
    func pacedExtend(_ song: SongSnapshot, by seconds: Double, seed: UInt32, busyness: [TrackID: Double],
                     noteLength: [TrackID: Double], music: MusicSettings, pacing: RadioPacing, pace: RadioPace) async throws -> SongSnapshot {
        try await write(seconds, pace)
        return try await fake.extend(song, by: seconds, model: .fineTuned, seed: seed, busyness: busyness,
                                     noteLength: noteLength, music: music)
    }
    func releasePacedModel() {}

    var currentStatus: GeneratorStatus { fake.currentStatus }
    var finetunedStyles: Set<MusicStyle> { fake.finetunedStyles }
    var lastLogLine: String? { nil }
    var fullLog: String { "" }
    func prepare(style: MusicStyle) {}
    func restart() async throws {}
    func generate(style: MusicStyle, model: NoteModel, length: Double, seed: UInt32?, tracks: [TrackID],
                  busyness: [TrackID: Double], noteLength: [TrackID: Double], music: MusicSettings,
                  keeping song: SongSnapshot?, locked: Set<TrackID>) -> AsyncThrowingStream<GenerationEvent, Error> {
        fake.generate(style: style, model: model, length: length, seed: seed, tracks: tracks, busyness: busyness,
                      noteLength: noteLength, music: music, keeping: song, locked: locked)
    }
    func extend(_ song: SongSnapshot, by seconds: Double, model: NoteModel, seed: UInt32?, busyness: [TrackID: Double],
                noteLength: [TrackID: Double], music: MusicSettings) async throws -> SongSnapshot {
        try await fake.extend(song, by: seconds, model: model, seed: seed, busyness: busyness, noteLength: noteLength, music: music)
    }
    func rewrite(track: TrackID, model: NoteModel, in song: SongSnapshot, seed: UInt32, range: ClosedRange<Double>?,
                 busyness: Double, noteLength: Double, music: MusicSettings) async throws -> (notes: [Note], detectedKey: String?) {
        try await fake.rewrite(track: track, model: model, in: song, seed: seed, range: range, busyness: busyness,
                               noteLength: noteLength, music: music)
    }
}
