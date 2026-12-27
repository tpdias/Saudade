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

    // MARK: One instrument's page

    func testASoundIsPickedMovedAndUndoneStepByStep() async throws {
        let model = try await song()
        model.openInstrument(.piano)
        XCTAssertTrue(model.isMixerOpen)
        XCTAssertEqual(model.mixerTrack, .piano)
        XCTAssertEqual(model.soundName(.piano), "Natural")
        let sounds = ReadyMadeSound.all(for: .piano)
        model.pickSound(sounds[1], for: .piano)
        model.pickSound(sounds[4], for: .piano)
        XCTAssertEqual(model.soundName(.piano), "Soft Synth")
        XCTAssertEqual(model.mixUndoStack.count, 2, "two picks, however quick, are two steps")
        model.beginMixGesture()
        for i in 0..<20 { model.movePad(to: .init(x: 0.6, y: 0.4 + Double(i) * 0.005), for: .piano) }
        model.endMixGesture()
        XCTAssertEqual(model.soundName(.piano), "My Sound")
        XCTAssertEqual(model.mixUndoStack.count, 3)
        XCTAssertEqual(model.undoTitle, "Piano Sound")
        model.undo()
        XCTAssertEqual(model.soundName(.piano), "Soft Synth")
        model.undo(); model.undo()
        XCTAssertNil(model.displayedSnapshot!.track(.piano).sound)
        XCTAssertNil(model.displayedSnapshot!.track(.bass).sound, "the others were never touched")
    }

    func testNaturalIsTheInstrumentAsRecorded() async throws {
        let model = try await song()
        model.openInstrument(.guitar)
        let sounds = ReadyMadeSound.all(for: .guitar)
        model.pickSound(sounds[2], for: .guitar)
        model.pickSound(sounds[0], for: .guitar)
        XCTAssertNil(model.displayedSnapshot!.track(.guitar).sound)
        model.movePad(to: .init(x: 0.5, y: 0.5), for: .guitar)
        XCTAssertNotNil(model.displayedSnapshot!.track(.guitar).sound)
        model.movePad(to: .init(x: ReadyMadeSound.naturalSpot.x + 0.01, y: ReadyMadeSound.naturalSpot.y), for: .guitar)
        XCTAssertNil(model.displayedSnapshot!.track(.guitar).sound, "near a ready-made sound it lands on it")
        model.movePad(to: .init(x: 4, y: -4), for: .guitar)
        XCTAssertEqual(model.displayedSnapshot!.track(.guitar).sound?.pad, .init(x: 1, y: 0), "never off the pad")
    }

    func testMovingThePadKeepsWhatWasSetByHandAndAPickReplacesIt() async throws {
        let model = try await song()
        model.openInstrument(.bass)
        var sound = TrackSound(); sound[.blend] = 0.4
        model.setSound(sound, for: .bass)
        model.movePad(to: .init(x: 0.6, y: 0.5), for: .bass)
        XCTAssertEqual(model.displayedSnapshot!.track(.bass).sound?[.blend], 0.4)
        model.pickSound(ReadyMadeSound.all(for: .bass)[1], for: .bass)
        XCTAssertNil(model.displayedSnapshot!.track(.bass).sound?[.blend])
    }

    func testSurpriseGoesSomewhereElseEachTime() async throws {
        let model = try await song()
        model.openInstrument(.vibes)
        XCTAssertNil(model.mixerTrack, "this song has no vibes")
        model.openInstrument(.drums)
        for step in 1...30 {
            let before = (model.displayedSnapshot!.track(.drums).sound ?? TrackSound()).pad
            model.surprise(.drums)
            let after = (model.displayedSnapshot!.track(.drums).sound ?? TrackSound()).pad
            XCTAssertGreaterThan(hypot(after.x - before.x, after.y - before.y), 0.2)
            XCTAssertEqual(model.mixUndoStack.count, step)
        }
    }

    func testCompareAndHearAloneChangeOnlyWhatIsHeard() async throws {
        let model = try await song()
        model.setMuted(true, for: .piano)
        model.setSoloed(true, for: .drums)
        model.openInstrument(.piano)
        XCTAssertFalse(model.canCompare, "nothing changed yet")
        let glass = ReadyMadeSound.all(for: .piano)[2]
        model.pickSound(glass, for: .piano)
        let saved = model.displayedSnapshot!
        model.toggleHearAlone()
        XCTAssertEqual(model.heard(saved).tracks.filter(\.isSoloed).map(\.id), [.piano])
        XCTAssertTrue(model.isAudible(saved.track(.piano)))
        XCTAssertFalse(model.isAudible(saved.track(.drums)))
        model.toggleCompare()
        XCTAssertNil(model.heard(saved).track(.piano).sound)
        XCTAssertEqual(model.soundName(.piano), "Natural")
        XCTAssertEqual(model.displayedSnapshot, saved, "the song itself stays as it was")

        model.openInstrument(.guitar)
        XCTAssertFalse(model.isComparing)
        XCTAssertEqual(model.heard(saved).tracks.filter(\.isSoloed).map(\.id), [.guitar], "Hear Alone goes along")
        model.openInstrument(.piano)
        XCTAssertTrue(model.canCompare, "still the sound from when the page opened")
        model.toggleCompare()
        model.pickSound(ReadyMadeSound.all(for: .piano)[1], for: .piano)
        XCTAssertFalse(model.isComparing, "a change is heard at once")
        model.closeInstrument()
        XCTAssertEqual(model.heard(model.displayedSnapshot!), model.displayedSnapshot)
        XCTAssertTrue(model.isMixerOpen)
        XCTAssertFalse(model.isHearingAlone)
    }

    func testAVersionWithoutTheInstrumentShowsTheChannelsAsTheyAreHeard() async throws {
        let model = try await song(), full = try XCTUnwrap(model.project.versions.last)
        model.openInstrument(.piano)
        model.toggleHearAlone()
        XCTAssertFalse(model.isAudible(model.displayedSnapshot!.track(.guitar)))
        var other = full
        other.id = UUID()
        other.snapshot.tracks.removeAll { $0.id == .piano }
        var project = model.project
        project.versions.insert(other, at: 0)
        let reopened = ProjectViewModel(project: project, store: store, generator: FakeGeneratorClient())
        models.append(reopened)
        reopened.openInstrument(.piano)
        reopened.toggleHearAlone()
        reopened.listen(to: other)
        XCTAssertNil(reopened.mixerTrack)
        XCTAssertTrue(reopened.isAudible(other.snapshot.track(.guitar)))
        XCTAssertEqual(reopened.heard(other.snapshot), other.snapshot)
    }

    func testLeavingTheScreenEndsHearAlone() async throws {
        let model = try await song()
        model.mixerAppeared()
        model.openInstrument(.piano)
        model.mixerAppeared(); model.mixerDisappeared()   // one layout hands over to the other
        model.toggleHearAlone()
        model.mixerAppeared(); model.mixerDisappeared()
        XCTAssertTrue(model.isHearingAlone)
        model.mixerDisappeared()
        XCTAssertFalse(model.isHearingAlone)
    }

    func testAPhraseStartsAtThePlayheadAndIsShort() {
        let notes = (0..<40).map { Note(pitch: 60 + $0 % 5, start: Double($0) * 0.5, duration: 0.4, velocity: 80) }
        let phrase = ProjectViewModel.phrase(of: notes.shuffled(), from: 10)
        XCTAssertEqual(phrase.map(\.start), [0, 0.5, 1, 1.5])
        XCTAssertEqual(phrase.first?.pitch, notes[20].pitch)
        XCTAssertEqual(ProjectViewModel.phrase(of: notes, from: 99).first?.pitch, notes[0].pitch, "past its last note: from the start")
        XCTAssertTrue(ProjectViewModel.phrase(of: [], from: 0).isEmpty)
    }

    func testAPhraseIsHeardWhileTheSongIsStoppedAndEndsWhenItPlays() async throws {
        let model = try await song()
        model.mixerAppeared()
        model.openInstrument(.piano)
        model.pickSound(ReadyMadeSound.all(for: .piano)[4], for: .piano)
        XCTAssertTrue(model.isHearingPhrase)
        var loudest = 0.0
        for _ in 0..<20 { try await Task.sleep(for: .milliseconds(50)); loudest = max(loudest, model.audio.peak(of: .piano)) }
        XCTAssertGreaterThan(loudest, 0.001)
        model.play()
        XCTAssertFalse(model.isHearingPhrase)
        model.pickSound(ReadyMadeSound.all(for: .piano)[1], for: .piano)
        XCTAssertFalse(model.isHearingPhrase, "the song is playing it already")
        model.pause()
        model.mixerDisappeared()
    }

    func testEverySoundHasItsOwnPicture() {
        for id in TrackID.allCases {
            let pictures = ReadyMadeSound.all(for: id).map { MixerLevels.resting(id, sound: $0.values, points: 40) }
            XCTAssertEqual(pictures.count, 6)
            for p in pictures { XCTAssertLessThanOrEqual(p.map(abs).max()!, 1) }
            XCTAssertNotEqual(pictures[0], pictures[4])
        }
        for shape in stride(from: 0, through: 1, by: 0.1) {
            for turn in stride(from: 0, to: 3, by: 0.07) { XCTAssertLessThanOrEqual(abs(MixerLevels.synth(shape, at: turn)), 1.0001) }
        }
    }
}
