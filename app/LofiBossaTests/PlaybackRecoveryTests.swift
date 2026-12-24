import AVFoundation
import XCTest
@testable import LofiBossa

/// A song whose sound stops underneath it: the output changes (headphones, another speaker, a new
/// sample rate), so the system stops the audio engine by itself and says so.
@MainActor
final class PlaybackRecoveryTests: XCTestCase {
    private var folder: URL!
    private var store: ProjectStore!
    private var generator: FakeGeneratorClient!
    private var model: ProjectViewModel!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-recovery-\(UUID().uuidString)")
        store = ProjectStore(root: folder)
        generator = FakeGeneratorClient()
    }

    override func tearDown() async throws {
        model?.teardown()
        model = nil
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Helpers

    /// An open song: an electric piano with its own effects, and loud drums that are muted. Without
    /// vinyl by default (its random pops skew levels).
    private func open(effects: MixEffects = MixEffects(warmth: 0.6, reverb: 0.3, vinyl: 0), pianoMuted: Bool = false,
                      length: Double = 30) {
        var song = SongSnapshot.empty(style: .lofi, length: length)
        song.effects = effects
        for i in song.tracks.indices {
            switch song.tracks[i].id {
            case .piano:
                song.tracks[i].notes = (0..<Int(length * 2)).map {
                    Note(pitch: 60 + $0 % 7, start: Double($0) * 0.5, duration: 0.4, velocity: 90)
                }
                song.tracks[i].instrument = "Electric Piano"
                song.tracks[i].volume = 0.7
                song.tracks[i].effects.warmth = 0.3
                song.tracks[i].isMuted = pianoMuted
            case .drums:
                song.tracks[i].notes = (0..<Int(length * 4)).map {
                    Note(pitch: 38, start: Double($0) * 0.25, duration: 0.1, velocity: 127)
                }
                song.tracks[i].volume = 1
                song.tracks[i].isMuted = true
            default: break
            }
        }
        var project = store.create(name: "Song", style: .lofi)
        project.lengthSeconds = length
        project.versions = [Version(number: 1, createdAt: .now, kind: .newTake(seed: 1), changedTracks: [], snapshot: song)]
        project.currentVersionID = project.versions[0].id
        model = ProjectViewModel(project: project, store: store, generator: generator)
    }

    /// What an output change does: the engine stops by itself and says so, on a thread of its own.
    private func changeOutput() async {
        let engine = model.audio.engine
        await Task.detached {
            AudioGraphLock.run { engine.stop() }
            NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: engine)
        }.value
    }

    private func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    /// The loudest 2048-frame RMS that reaches the output during `seconds`.
    private func level(_ seconds: Double = 2) async -> Float {
        var level: Float = 0
        let output = model.audioOutput
        output.installTap(onBus: 0, bufferSize: 2048, format: nil) { buffer, _ in
            guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += data[i] * data[i] }
            level = max(level, (sum / Float(buffer.frameLength)).squareRoot())
        }
        await wait(seconds)
        output.removeTap(onBus: 0)
        return level
    }

    // MARK: Playing

    func testTheSongCarriesOnInItsOwnSound() async {
        open()
        model.play()
        await wait(0.4)
        let before = await level()
        XCTAssertGreaterThan(before, 0.003)
        let place = model.position
        await changeOutput()
        await wait(0.6)
        await wait(0.4)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.position, place + 0.8, accuracy: 0.5, "from where it was")
        let after = await level()
        XCTAssertEqual(after, before, accuracy: before * 0.3, "the same instruments and mix")
        XCTAssertGreaterThan(model.position, place + 2)
    }

    func testVinylAndBackgroundCarryOn() async {
        var effects = MixEffects(warmth: 0, reverb: 0, vinyl: 0.5)
        effects.background = BackgroundSound(ambience: .white, level: 1)
        open(effects: effects, pianoMuted: true)
        model.play()
        await wait(0.8)
        let before = await level(1)
        XCTAssertGreaterThan(before, 0.003)
        await changeOutput()
        await wait(1.4)
        let after = await level(1)
        XCTAssertEqual(after, before, accuracy: before * 0.4)
        model.pause()
        await wait(0.5)
        let paused = await level(0.5)
        XCTAssertLessThan(paused, before * 0.05, "and stop with the song")
    }

    func testSeveralChangesInARowAreHandledOnce() async {
        open()
        model.play()
        await wait(0.3)
        for _ in 0..<4 {
            await changeOutput()
            await wait(0.03)
        }
        await wait(1)
        XCTAssertEqual(model.recoveryCount, 1)
        let after = await level(1)
        XCTAssertGreaterThan(after, 0.003)
    }

    /// A change that left the engine running (or that Play already dealt with) must not cut the song.
    func testNothingIsRestartedWhenTheSoundGoesOn() async {
        open()
        model.play()
        await wait(0.3)
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: model.audio.engine)
        await wait(0.5)
        XCTAssertEqual(model.recoveryCount, 0)
        XCTAssertTrue(model.isPlaying)
    }

    func testTheLoopGoesOn() async {
        open()
        model.setLoopRange(4...5)
        model.seek(to: 4)
        model.play()
        await wait(0.3)
        await changeOutput()
        await wait(0.6)
        XCTAssertEqual(model.recoveryCount, 1)
        for _ in 0..<15 {
            XCTAssertGreaterThan(model.position, 3.8)
            XCTAssertLessThan(model.position, 5.3)
            await wait(0.1)
        }
        XCTAssertTrue(model.isPlaying)
        let after = await level(1)
        XCTAssertGreaterThan(after, 0.003)
    }

    /// The end of the song, with only its last notes ringing out: it ends, and doesn't start over.
    func testAChangeAfterTheLastNoteEndsTheSong() async {
        open(length: 4)
        model.seek(to: 3.8)
        model.play()
        for _ in 0..<200 where model.position < 4 { await wait(0.01) }
        await changeOutput()
        await wait(0.5)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.position, 0)
        XCTAssertEqual(model.recoveryCount, 0)
    }

    // MARK: Paused, and the sound that can't start

    /// What unplugging headphones on iPhone and iPad does: the change, then the pause.
    func testASongPausedRightAfterTheChangeStaysPaused() async {
        open()
        model.play()
        await wait(0.3)
        await changeOutput()
        model.pause()
        await wait(0.8)
        XCTAssertFalse(model.isPlaying)
        XCTAssertFalse(model.audio.isPlaying)
        XCTAssertFalse(model.audio.engine.isRunning, "nothing started the sound again")
        XCTAssertEqual(model.recoveryCount, 0)
    }

    func testAPausedSongPlaysInItsOwnSoundAfterAChange() async {
        open()
        model.play()
        await wait(0.4)
        let before = await level()
        model.pause()
        let place = model.position
        await changeOutput()
        await wait(0.4)
        XCTAssertFalse(model.isPlaying)
        model.play()
        await wait(0.4)
        XCTAssertEqual(model.position, place + 0.4, accuracy: 0.4)
        let after = await level()
        XCTAssertEqual(after, before, accuracy: before * 0.3)
    }

    func testSoundThatCantStartPausesTheSongAndTryAgainPlaysIt() async {
        open()
        model.play()
        await wait(0.4)
        let before = await level()
        let place = model.position
        model.audio.startFailure = CocoaError(.featureUnsupported)
        await changeOutput()
        for _ in 0..<400 where model.isPlaying { await wait(0.01) }
        XCTAssertFalse(model.isPlaying)
        guard case .failed(let message, _, _) = model.phase else { return XCTFail("no failure: \(model.phase)") }
        XCTAssertEqual(message, L("Couldn't start audio."))
        XCTAssertEqual(model.position, place, accuracy: 0.3)

        model.audio.startFailure = nil
        model.retry()
        XCTAssertTrue(model.isPlaying)
        XCTAssertFalse(model.hasFailed)
        await wait(0.4)
        XCTAssertGreaterThan(model.position, place)
        let after = await level()
        XCTAssertEqual(after, before, accuracy: before * 0.3)
    }

    // MARK: Note previews

    func testAPreviewedNoteKeepsItsInstrumentAfterAChange() async {
        open()
        model.previewNote(pitch: 64, velocity: 90, track: .piano, length: 0.8)
        let before = await level(1)
        XCTAssertGreaterThan(before, 0.002)
        await changeOutput()
        await wait(0.3)
        model.previewNote(pitch: 64, velocity: 90, track: .piano, length: 0.8)
        let after = await level(1)
        XCTAssertEqual(after, before, accuracy: before * 0.3)
        XCTAssertFalse(model.isPlaying)
    }

    /// The preview starts the engine before the song is back: the song still has to come back.
    func testAPreviewRightAfterAChangeDoesntLeaveTheSongBehind() async {
        open()
        model.play()
        await wait(0.4)
        let place = model.position
        await changeOutput()
        model.previewNote(pitch: 64, velocity: 90, track: .piano, length: 0.1)
        await wait(1)
        XCTAssertGreaterThan(model.position, place + 0.3)
        let after = await level(1)
        XCTAssertGreaterThan(after, 0.003)
    }

    // MARK: A take being written, an export

    func testATakePlayingWhileItIsWrittenCarriesOn() async {
        var project = store.create(name: "Song", style: .bossa)
        project.lengthSeconds = 20
        generator.partialLengths = [8, 14]
        generator.partialDelay = .milliseconds(1500)
        model = ProjectViewModel(project: project, store: store, generator: generator)
        model.generate()
        for _ in 0..<600 where model.writtenUpTo != 8 { await wait(0.01) }
        XCTAssertTrue(model.isPlaying)
        await wait(0.3)
        await changeOutput()
        await wait(0.6)
        XCTAssertEqual(model.recoveryCount, 1)
        XCTAssertEqual(model.writtenUpTo, 8)
        for _ in 0..<600 where model.isGeneratorBusy { await wait(0.01) }
        XCTAssertTrue(model.isPlaying)
        XCTAssertGreaterThan(model.position, 1.5)
        XCTAssertEqual(model.project.versions.count, 1)
        let after = await level(1)
        XCTAssertGreaterThan(after, 0.003)
    }

    func testAnExportIsNotDisturbed() async throws {
        open(length: 150)   // long enough to be still rendering
        let url = folder.appendingPathComponent("song.wav")
        model.play()
        let export = Task { await model.export(format: .wav, range: .whole, to: url) }
        for _ in 0..<500 where model.exportProgress < 0.05 { await wait(0.01) }
        XCTAssertTrue(model.isExporting, "still going when the output changes")
        await changeOutput()
        await export.value
        XCTAssertNotNil(model.exportResult)
        XCTAssertFalse(model.hasFailed)
        let file = try AVAudioFile(forReading: url)
        XCTAssertGreaterThanOrEqual(Double(file.length) / file.fileFormat.sampleRate, 150)
        for _ in 0..<100 where model.recoveryCount == 0 { await wait(0.01) }
        XCTAssertEqual(model.recoveryCount, 1)
        XCTAssertTrue(model.isPlaying)
    }

    // MARK: The audio service restarted

    /// What happens after the notice, which only iPhone and iPad send: new audio objects, paused.
    func testAfterRebuildingTheSongIsPausedAndPlaysOn() async {
        open()
        model.play()
        await wait(0.4)
        let before = await level()
        let old = model.audio
        model.rebuildAudio()
        let place = model.position
        XCTAssertFalse(model.audio === old)
        XCTAssertFalse(model.isPlaying)
        XCTAssertGreaterThan(place, 1)
        model.play()
        await wait(0.4)
        XCTAssertGreaterThan(model.position, place)
        let after = await level()
        XCTAssertEqual(after, before, accuracy: before * 0.3)
        await changeOutput()
        await wait(0.6)
        XCTAssertEqual(model.recoveryCount, 1, "the new engine is listened to as well")
    }
}
