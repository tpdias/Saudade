import XCTest
@testable import LofiBossa

/// The Mixer's state, its own undo and what its meters show.
@MainActor
final class MixerTests: XCTestCase {
    private var folder: URL!
    private var store: ProjectStore!
    private var models: [ProjectViewModel] = []

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-mixer-\(UUID().uuidString)")
        store = ProjectStore(root: folder)
    }
    override func tearDown() async throws {
        models.forEach { $0.teardown() }
        models = []   // XCTest keeps this test until the run ends: its engines would play on
        try? FileManager.default.removeItem(at: folder)
    }

    private func song(takes: Int = 1) async throws -> ProjectViewModel {
        var project = store.create(style: .lofi)
        project.lengthSeconds = 20
        store.update(project)
        let model = ProjectViewModel(project: project, store: store, generator: FakeGeneratorClient())
        models.append(model)
        for take in 1...takes {
            model.generate()
            for _ in 0..<500 where model.isGeneratorBusy || model.project.versions.count < take { try await Task.sleep(for: .milliseconds(10)) }
        }
        XCTAssertEqual(model.project.versions.count, takes)
        return model
    }
    private func volume(_ model: ProjectViewModel, _ id: TrackID = .piano) -> Double { model.displayedSnapshot!.track(id).volume }

    func testTheMixerAndThePianoRollAreNeverOpenTogether() async throws {
        let model = try await song()
        model.openMixer()
        XCTAssertTrue(model.isMixerOpen)
        model.openEditor(for: .piano)
        XCTAssertTrue(model.isPianoRollOpen)
        XCTAssertFalse(model.isMixerOpen)
        model.openMixer()
        XCTAssertTrue(model.isMixerOpen)
        XCTAssertFalse(model.isPianoRollOpen)
    }

    func testOneDragIsOneStepAndUndoNeverTouchesTheTake() async throws {
        let model = try await song(takes: 2)
        let take = model.project.currentVersionID, before = volume(model)
        model.openMixer()
        XCTAssertFalse(model.canUndo, "nothing was changed here yet, and the take isn't the Mixer's to undo")
        for level in [0.5, 0.4, 0.3] {
            model.beginMixGesture()
            for i in 0..<10 { model.setVolume(level + Double(i) * 0.001, for: .piano) }
            model.endMixGesture()
        }
        XCTAssertEqual(model.mixUndoStack.count, 3)
        XCTAssertEqual(model.undoTitle, "Piano Volume")
        model.undo(); XCTAssertEqual(volume(model), 0.409, accuracy: 1e-9)
        model.undo(); model.undo()
        XCTAssertEqual(volume(model), before)
        XCTAssertFalse(model.canUndo)
        model.undo()
        XCTAssertEqual(model.project.currentVersionID, take)
        model.redo(); model.redo(); model.redo()
        XCTAssertEqual(volume(model), 0.309, accuracy: 1e-9)
        XCTAssertFalse(model.canRedo)
        model.closeMixer()
        XCTAssertTrue(model.canUndo, "outside the Mixer, undo is the takes' again")
        XCTAssertEqual(volume(model), 0.309, accuracy: 1e-9)
    }

    func testEverythingTheMixerChangesComesBack() async throws {
        let model = try await song()
        model.openMixer()
        let before = MixState(model.project.currentSnapshot!), notes = model.project.currentSnapshot!.tracks.map(\.notes)
        model.setMuted(true, for: .drums)
        model.setSoloed(true, for: .guitar)
        model.setLocked(true, for: .bass)
        var effects = model.displayedSnapshot!.track(.piano).effects
        effects.pan = 0.5; model.setTrackEffects(effects, for: .piano)
        effects.echo = 0.6; model.setTrackEffects(effects, for: .piano)
        var sound = TrackSound(); sound[.blend] = 0.5
        model.setSound(sound, for: .bass)
        var mix = model.currentEffects; mix.warmth = 0.123; model.setEffects(mix)
        XCTAssertEqual(model.mixUndoStack.map(\.change), [.mute(.drums, true), .solo(.guitar, true), .lock(.bass, true), .pan(.piano),
                                                          .effects(.piano), .sound(.bass), .songMix])
        while model.canUndo { model.undo() }
        XCTAssertEqual(MixState(model.project.currentSnapshot!), before)
        XCTAssertEqual(model.project.currentSnapshot!.tracks.map(\.notes), notes)
        while model.canRedo { model.redo() }
        XCTAssertEqual(model.currentEffects.warmth, 0.123)
        XCTAssertTrue(model.displayedSnapshot!.track(.drums).isMuted)
        XCTAssertEqual(model.displayedSnapshot!.track(.bass).sound?[.blend], 0.5)
    }

    func testAPauseBetweenTwoMovesMakesTwoSteps() async throws {
        let model = try await song()
        model.openMixer()
        for warmth in [0.11, 0.12, 0.13] { var m = model.currentEffects; m.warmth = warmth; model.setEffects(m) }
        XCTAssertEqual(model.mixUndoStack.count, 1, "a slider that doesn't say when its drag ends")
        try await Task.sleep(for: .seconds(1))
        var m = model.currentEffects; m.warmth = 0.5; model.setEffects(m)
        XCTAssertEqual(model.mixUndoStack.count, 2)
        // Mute on and off are two decisions, however quick.
        model.setMuted(true, for: .piano); model.setMuted(false, for: .piano)
        XCTAssertEqual(model.mixUndoStack.count, 4)
    }

    func testANewTakeStartsTheMixersUndoAfresh() async throws {
        let model = try await song()
        model.openMixer()
        model.setVolume(0.2, for: .piano)
        XCTAssertTrue(model.canUndo)
        model.generate()
        for _ in 0..<500 where model.isGeneratorBusy || model.project.versions.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.canUndo)
        model.setVolume(0.4, for: .piano)
        XCTAssertEqual(model.mixUndoStack.count, 1)
        model.undo()
        XCTAssertEqual(volume(model), 0.2, accuracy: 1e-9)
    }

    func testChangesOutsideTheMixerAreNotItsSteps() async throws {
        let model = try await song()
        model.setVolume(0.2, for: .piano)
        XCTAssertTrue(model.mixUndoStack.isEmpty)
        model.openMixer()
        XCTAssertFalse(model.canUndo)
    }

    func testTheMeterRunsOver48Decibels() {
        XCTAssertEqual(MixerLevels.along(meter: 1), 1)
        XCTAssertEqual(MixerLevels.along(meter: 0.063), 0.5, accuracy: 0.01)
        XCTAssertEqual(MixerLevels.along(meter: 0), 0)
        XCTAssertEqual(MixerLevels.along(meter: 3), 1)
    }

    func testTheWaveStartsWhereItCrossesZeroOnTheWayUp() throws {
        for shift in [0, 13, 77] {
            let tone = (0..<2048).map { Float(0.3 * sin(Double($0 + shift) * 2 * .pi / 100)) }
            let picture = try XCTUnwrap(MixerLevels.picture(of: tone, points: 60))
            XCTAssertEqual(picture.count, 60)
            XCTAssertGreaterThan(picture[1], picture[0])
            XCTAssertLessThan(abs(picture[0]), 0.5)
            XCTAssertLessThanOrEqual(picture.map(abs).max()!, 1)
        }
        XCTAssertNil(MixerLevels.picture(of: [Float](repeating: 0, count: 2048), points: 60), "silence has no picture")
    }

    func testTheSongsMeterFollowsWhatIsHeard() async throws {
        let model = try await song()
        model.mixerAppeared()
        model.play()
        var loudest = (song: 0.0, piano: 0.0)
        for _ in 0..<60 {
            try await Task.sleep(for: .milliseconds(50))
            loudest = (max(loudest.song, model.audio.peak(of: nil)), max(loudest.piano, model.audio.peak(of: .piano)))
        }
        XCTAssertGreaterThan(loudest.song, 0.001)
        XCTAssertGreaterThan(loudest.piano, 0.001)
        model.pause()
        model.mixerDisappeared()
        XCTAssertNil(MixerLevels(model).wave(.piano, points: 40), "nothing plays")
    }

    func testTheMetersStayOnWhenOneMixerTakesOverFromAnother() async throws {
        let model = try await song()
        model.mixerAppeared()
        model.mixerAppeared()      // the Duo opens: the new layout comes first,
        model.mixerDisappeared()   // then the old one goes
        XCTAssertTrue(model.audio.isMetering)
        model.mixerDisappeared()
        XCTAssertFalse(model.audio.isMetering)
    }
}
