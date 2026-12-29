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

    func testTheSongsRowsLeaveRoomForTheMixer() {
        let roomy = MixerTray.lanes(4, in: 660, metrics: .mac)
        XCTAssertEqual(roomy.lane, StageMetrics.mac.laneCompact)
        XCTAssertEqual(roomy.visible, 4 * roomy.lane)
        // Tight: lower rows, all still there.
        let tight = MixerTray.lanes(7, in: 520, metrics: .mac)
        XCTAssertLessThan(tight.lane, roomy.lane)
        XCTAssertEqual(tight.visible, 7 * tight.lane)
        XCTAssertGreaterThanOrEqual(520 - tight.visible, 300)
        // Too many for that: they scroll, and never get lower than their keys.
        let full = MixerTray.lanes(7, in: 440, metrics: .mac)
        XCTAssertGreaterThan(full.lane, StageMetrics.mac.key.height)
        XCTAssertLessThan(full.visible, 7 * full.lane)
    }

    func testTheMixerFitsAnIPadOnItsSide() {
        // An 11-inch iPad with the inspector open: all five rows show, high enough for a finger.
        let rows = MixerTray.lanes(5, in: 569, metrics: .pad)
        XCTAssertGreaterThanOrEqual(rows.lane, 44)
        XCTAssertEqual(rows.visible, 5 * rows.lane)
        // Wax, arrows, fader and level stay inside the narrowest column, and the level can be read.
        for isTouch in [false, true] {
            let column = MixerTray.columnMin(isStacked: false, isTouch: isTouch)
            let meter = MixerTray.meterWidth(column: column, isStacked: false, isTouch: isTouch)
            XCTAssertGreaterThanOrEqual(meter, 14)
            XCTAssertLessThanOrEqual(MixerTray.besideMeter(isTouch: isTouch) + meter, column)
        }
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
        XCTAssertEqual(model.soundName(.piano), "Tape Keys + Glass")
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

    func testASoundsNameSaysWhatItIsMadeOf() {
        func at(_ x: Double, _ y: Double) -> TrackSound { TrackSound(pad: .init(x: x, y: y)) }
        let felt = ReadyMadeSound.all(for: .piano)[1]
        XCTAssertEqual(TrackSound(felt).title(for: .piano), "Felt")
        XCTAssertEqual(TrackSound(felt).description(for: .piano), "Felt")
        XCTAssertEqual(at(0.2, 0.2).title(for: .piano), "Felt + Tape Keys")
        XCTAssertEqual(at(0.2, 0.2).description(for: .piano), "Mostly Felt, a little Tape Keys")
        XCTAssertEqual(at(0.7, 0.77).description(for: .piano), "Between Glass and Retro")
        var edited = at(0.2, 0.2)
        edited[.tremble] = 0.5
        XCTAssertEqual(edited.title(for: .piano), "Felt, Edited")
        XCTAssertEqual(edited.description(for: .piano), "Felt, Edited")
        for id in TrackID.allCases {
            for sound in ReadyMadeSound.all(for: id) { XCTAssertEqual(TrackSound(sound).title(for: id), sound.title) }
        }
    }

    func testOnlyAChangedSoundTicksTheMission() async throws {
        let model = try await song(), suite = "ExploreTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let explore = Explore(defaults: defaults)
        explore.offer()
        model.explore = explore
        model.openMixer()
        model.setVolume(0.4, for: .piano)
        XCTAssertFalse(explore.done.contains(.mixer))
        model.pickBandSound(BandSound.all[2])
        XCTAssertTrue(explore.done.contains(.mixer))
    }

    func testTheArrowsGoThroughTheReadyMadeSounds() async throws {
        let model = try await song(), names = ReadyMadeSound.all(for: .piano).map(\.title)
        model.openMixer()
        var seen = [model.soundName(.piano)]
        for _ in 1..<names.count { model.stepSound(1, for: .piano); seen.append(model.soundName(.piano)) }
        XCTAssertEqual(seen, names)
        model.stepSound(1, for: .piano)
        XCTAssertEqual(model.soundName(.piano), names[0], "round again")
        model.stepSound(-1, for: .piano)
        XCTAssertEqual(model.soundName(.piano), names.last)
        let glass = ReadyMadeSound.all(for: .piano)[2].spot
        model.movePad(to: .init(x: glass.x + 0.06, y: glass.y), for: .piano)
        model.stepSound(1, for: .piano)
        XCTAssertEqual(model.soundName(.piano), names[3], "from the nearest")
        XCTAssertEqual(model.displayedSnapshot?.track(.guitar).sound, nil)
    }

    func testABandSoundChangesOnlyTheSoundsAndUndoesAsOne() async throws {
        let model = try await song()
        model.setControls([.tremble: 0.6], for: .piano)
        model.setLocked(true, for: .bass)
        let before = model.displayedSnapshot!
        model.openMixer()
        XCTAssertNil(model.bandSound)
        XCTAssertFalse(model.isPlaying, "opening the Mixer plays nothing")
        for band in BandSound.all {
            model.pickBandSound(band)
            XCTAssertEqual(model.bandSound, band)
            XCTAssertTrue(model.isPlaying, "heard at once")
            var others = model.displayedSnapshot!
            for i in others.tracks.indices {
                XCTAssertEqual(others.tracks[i].sound, band.sound(for: others.tracks[i].id))
                others.tracks[i].sound = before.tracks[i].sound
            }
            XCTAssertEqual(others, before, "nothing else changed")
        }
        XCTAssertEqual(model.undoTitle, "Band Sound")
        for _ in BandSound.all { model.undo() }
        XCTAssertEqual(model.displayedSnapshot, before, "a step each, and what was set by hand is back")
        XCTAssertFalse(model.canUndo)
        model.redo()
        XCTAssertEqual(model.bandSound, BandSound.all[0])
    }

    func testCompareOnTheChannelsIsTheWholeBand() async throws {
        let model = try await song()
        model.openMixer()
        XCTAssertFalse(model.canCompare)
        let before = model.displayedSnapshot!
        model.pickBandSound(BandSound.all[1])
        model.setVolume(0.2, for: .drums)
        let after = model.displayedSnapshot!
        model.toggleCompare()
        XCTAssertEqual(model.heard(after), before)
        XCTAssertEqual(model.shownVolume(.drums), before.track(.drums).volume)
        XCTAssertEqual(model.displayedSnapshot, after, "the song itself stays as it was")
        model.setVolume(0.3, for: .drums)
        XCTAssertFalse(model.isComparing, "a change is heard at once")
        model.toggleCompare()
        model.openInstrument(.piano)
        XCTAssertFalse(model.isComparing)
        XCTAssertFalse(model.canCompare, "the page has its own")
        model.closeInstrument()
        model.toggleCompare()
        model.closeMixer()
        XCTAssertFalse(model.isComparing)
        XCTAssertEqual(model.heard(model.displayedSnapshot!), model.displayedSnapshot)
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

    // MARK: Shape It Yourself

    func testAControlSetByHandCanBeGivenBack() async throws {
        let model = try await song()
        model.openInstrument(.piano)
        model.pickSound(ReadyMadeSound.all(for: .piano)[4], for: .piano)
        let before = model.value(of: .blend, for: .piano)
        model.setControls([.blend: 0.33], for: .piano)
        XCTAssertTrue(model.isSetByHand(.blend, for: .piano))
        XCTAssertEqual(model.value(of: .blend, for: .piano), 0.33)
        XCTAssertEqual(model.padValue(of: .blend, for: .piano), before)
        model.setControls([.blend: nil], for: .piano)
        XCTAssertFalse(model.isSetByHand(.blend, for: .piano))
        XCTAssertEqual(model.soundName(.piano), "Soft Synth")
        model.setControls([.blend: before], for: .piano)
        XCTAssertFalse(model.isSetByHand(.blend, for: .piano), "where the pad has it anyway")
        model.pickSound(ReadyMadeSound.all(for: .piano)[0], for: .piano)
        model.setControls([.low: 3], for: .piano)
        model.setControls([.low: 0], for: .piano)
        XCTAssertNil(model.displayedSnapshot!.track(.piano).sound, "back to the instrument as recorded")
        model.setControls([.low: 99], for: .piano)
        XCTAssertEqual(model.value(of: .low, for: .piano), 12)
    }

    func testADragOfAPictureIsOneStepWhateverItMoves() async throws {
        let model = try await song()
        model.openInstrument(.guitar)
        let before = model.displayedSnapshot!.track(.guitar).effects
        model.beginMixGesture()
        model.changeEffects(of: .guitar) { $0.pan = 0.3 }          // sideways first: that alone is a pan
        model.changeEffects(of: .guitar) { $0.reverb = 0.77 }
        model.setControls([.width: 0.5], for: .guitar)
        model.endMixGesture()
        XCTAssertEqual(model.mixUndoStack.count, 1)
        model.undo()
        XCTAssertEqual(model.displayedSnapshot!.track(.guitar).effects, before)
        XCTAssertNil(model.displayedSnapshot!.track(.guitar).sound)
        model.redo()
        XCTAssertEqual(model.shownEffects(.guitar).pan, 0.3)
        XCTAssertEqual(model.value(of: .width, for: .guitar), 0.5)
    }

    func testResettingASectionLeavesTheOthers() async throws {
        let model = try await song()
        model.openInstrument(.piano)
        model.setControls([.low: 5, .punch: 0.8, .width: 0.4], for: .piano)
        model.changeEffects(of: .piano) { $0.echo = 0.9 }
        XCTAssertFalse(model.canResetSection(.wave, of: .piano))
        let steps = model.mixUndoStack.count
        model.resetSection(.space, of: .piano)
        XCTAssertEqual(model.mixUndoStack.count, steps + 1)
        XCTAssertEqual(model.shownEffects(.piano), model.defaultEffects(of: .piano))
        XCTAssertFalse(model.isSetByHand(.width, for: .piano))
        XCTAssertTrue(model.isSetByHand(.low, for: .piano))
        model.resetSection(.tone, of: .piano)
        XCTAssertEqual(model.value(of: .punch, for: .piano), 0.8)
    }

    func testCompareTakesTheEffectsToo() async throws {
        let model = try await song()
        model.openInstrument(.bass)
        let before = model.shownEffects(.bass)
        model.changeEffects(of: .bass) { $0.grit = 0.66 }
        XCTAssertTrue(model.canCompare)
        model.toggleCompare()
        XCTAssertEqual(model.shownEffects(.bass), before)
        XCTAssertEqual(model.heard(model.displayedSnapshot!).track(.bass).effects, before)
        model.changeEffects(of: .bass) { $0.warmth = 0.2 }
        XCTAssertFalse(model.isComparing)
        XCTAssertEqual(model.shownEffects(.bass).grit, 0.66)
    }

    func testASavedSoundIsUsedInAnotherSong() async throws {
        let model = try await song()
        model.openInstrument(.piano)
        XCTAssertFalse(model.canSaveSound(.piano))
        model.pickSound(ReadyMadeSound.all(for: .piano)[1], for: .piano)
        XCTAssertFalse(model.canSaveSound(.piano), "a ready-made one is there already")
        model.setControls([.tremble: 0.6], for: .piano)
        model.changeEffects(of: .piano) { $0.grit = 0.4; $0.pan = -0.5 }
        model.saveSound(.piano, as: "  Rainy keys ")
        XCTAssertEqual(model.soundName(.piano), "Rainy keys")
        XCTAssertFalse(model.canSaveSound(.piano), "saved already")

        let other = try await song()
        other.openInstrument(.piano)
        other.changeEffects(of: .piano) { $0.pan = 0.25 }
        let steps = other.mixUndoStack.count
        other.pick(try XCTUnwrap(store.savedSounds(for: .piano).first))
        XCTAssertEqual(other.mixUndoStack.count, steps + 1)
        XCTAssertEqual(other.value(of: .tremble, for: .piano), 0.6)
        XCTAssertEqual(other.shownEffects(.piano).grit, 0.4)
        XCTAssertEqual(other.shownEffects(.piano).pan, 0.25, "where it sits belongs to the song")
        XCTAssertEqual(other.soundName(.piano), "Rainy keys")
        XCTAssertTrue(store.savedSounds(for: .guitar).isEmpty)

        store.delete(store.savedSounds[0])
        XCTAssertEqual(other.soundName(.piano), "Felt, Edited")
        XCTAssertEqual(other.value(of: .tremble, for: .piano), 0.6, "the song keeps how it sounds")
    }

    func testMySoundsAreKeptOnDiskAndADamagedFileIsSetAside() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = ProjectStore(root: root)
        first.load()
        var track = Track(id: .bass, instrument: TrackID.bass.defaultInstrument)
        track.sound = TrackSound(pad: .init(x: 0.3, y: 0.3))
        first.add(SavedSound(name: "One", of: track))
        first.rename(first.savedSounds[0], to: "Two")
        first.rename(first.savedSounds[0], to: "   ")
        let second = ProjectStore(root: root)
        second.load()
        XCTAssertEqual(second.savedSounds, first.savedSounds)
        XCTAssertEqual(second.savedSounds.map(\.name), ["Two"])

        let file = root.appendingPathComponent("my-sounds.json"), damaged = Data("not json".utf8)
        try damaged.write(to: file)
        let third = ProjectStore(root: root)
        third.load()
        XCTAssertTrue(third.savedSounds.isEmpty)
        third.add(SavedSound(name: "New", of: track))
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("my-sounds-unreadable.json")), damaged)
    }

    func testTheSpectrumStandsWhereThePitchIs() {
        let tone = (0..<2048).map { Float(0.5 * sin(2 * .pi * 1000 * Double($0) / 44100)) }
        let bars = MixerLevels.spectrum(of: tone, bars: 24)
        let loudest = bars.indices.max { bars[$0] < bars[$1] }!
        XCTAssertEqual(ShapePicture.hertz(x: Double(loudest) + 0.5, width: 24), 1000, accuracy: 160)
        XCTAssertTrue(bars.allSatisfy { (0...1).contains($0) })
        XCTAssertEqual(MixerLevels.spectrum(of: [Float](repeating: 0, count: 2048), bars: 24).max(), 0)
        for place in [SoundControl.lowPlace, .middlePlace, .highPlace] {
            XCTAssertEqual(place.value(atHertz: place.hertz(at: 0.3)), 0.3, accuracy: 1e-9)
        }
    }
}
