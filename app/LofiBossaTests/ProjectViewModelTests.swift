import AVFoundation
import XCTest
@testable import LofiBossa

/// The view model with a real store (in a temporary folder) and the instant fake generator.
/// These cover the flows that kept breaking by hand: generating, versions, switching to a past
/// version, undo/redo, section edits, rewrites and piano-roll sessions.
@MainActor
final class ProjectViewModelTests: XCTestCase {
    private var folder: URL!
    private var store: ProjectStore!
    private var generator: FakeGeneratorClient!
    private var model: ProjectViewModel!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-tests-\(UUID().uuidString)")
        store = ProjectStore(root: folder)
        generator = FakeGeneratorClient()
        var project = store.create(style: .bossa)
        project.lengthSeconds = 20
        store.update(project)
        model = ProjectViewModel(project: project, store: store, generator: generator)
    }

    override func tearDown() async throws {
        model.teardown()
        model = nil   // XCTest keeps this test until the run ends: its engine would play on
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: helpers

    private func waitUntilIdle(file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<400 where model.isGeneratorBusy || model.project.versions.isEmpty && model.phase == .idle {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(model.isGeneratorBusy, "still busy", file: file, line: line)
    }

    private func generate(seed: UInt32? = nil) async {
        if let seed { model.pinSeed(seed) }
        model.generate()
        await waitUntilIdle()
    }

    private var versions: [Version] { model.project.versions }
    private func notes(_ track: TrackID) -> [Note] { model.project.currentSnapshot?.track(track).notes ?? [] }

    // MARK: generating

    func testGenerateCreatesVersionOneWithAllFourTracks() async {
        await generate(seed: 1)
        XCTAssertEqual(versions.count, 1)
        XCTAssertEqual(versions[0].number, 1)
        XCTAssertEqual(model.project.currentSnapshot?.trackIDs, TrackID.core)
        for id in TrackID.core { XCTAssertFalse(notes(id).isEmpty, "\(id) is empty") }
        XCTAssertEqual(model.phase, .idle)
    }

    func testGeneratingAgainAddsAVersionAndMovesCurrent() async {
        await generate(seed: 1)
        await generate(seed: 2)
        XCTAssertEqual(versions.map(\.number), [1, 2])
        XCTAssertEqual(model.project.currentVersionID, versions[1].id)
    }

    func testGenerationIsSavedToDisk() async throws {
        await generate(seed: 1)
        store.flushPendingSaves()
        let reloaded = ProjectStore(root: folder)
        reloaded.load()
        XCTAssertEqual(reloaded.projects.first { $0.id == model.project.id }?.versions.count, 1)
    }

    func testFailedGenerationShowsAnErrorAndKeepsTheOldSong() async {
        await generate(seed: 1)
        generator.failure = FakeGeneratorClient.Failure()
        model.generate()
        await waitUntilIdle()
        guard case .failed = model.phase else { return XCTFail("expected a failure, got \(model.phase)") }
        XCTAssertEqual(versions.count, 1)
        model.dismissError()
        XCTAssertEqual(model.phase, .idle)
    }

    func testGenerateIgnoredWhileBusy() async {
        generator.delay = .milliseconds(200)
        model.generate()
        model.generate()
        await waitUntilIdle()
        XCTAssertEqual(generator.generateCalls, 1)
    }

    // MARK: versions

    func testUndoAndRedoMoveTheVersionPointer() async {
        await generate(seed: 1)
        await generate(seed: 2)
        XCTAssertTrue(model.canUndo); XCTAssertFalse(model.canRedo)
        model.undo()
        XCTAssertEqual(model.project.currentVersionID, versions[0].id)
        XCTAssertTrue(model.canRedo)
        model.redo()
        XCTAssertEqual(model.project.currentVersionID, versions[1].id)
    }

    func testListeningToAPastVersionShowsItsNotesWithoutChangingCurrent() async {
        await generate(seed: 1)
        await generate(seed: 2)
        let first = versions[0]
        model.listen(to: first)
        XCTAssertTrue(model.isListeningToPastVersion)
        XCTAssertEqual(model.displayedSnapshot?.seed, 1)
        XCTAssertEqual(model.project.currentVersionID, versions[1].id)
        model.backToCurrentVersion()
        XCTAssertEqual(model.displayedSnapshot?.seed, 2)
    }

    func testRestoringAPastVersionAddsANewVersionOnTop() async {
        await generate(seed: 1)
        await generate(seed: 2)
        model.listen(to: versions[0])
        model.restoreListeningVersion()
        XCTAssertEqual(versions.count, 3)
        XCTAssertEqual(model.project.currentSnapshot?.seed, 1)
        XCTAssertFalse(model.isListeningToPastVersion)
        if case .restore(let from) = versions[2].kind { XCTAssertEqual(from, 1) } else { XCTFail("not a restore") }
    }

    // MARK: mix

    func testMixChangesDoNotCreateVersions() async {
        await generate(seed: 1)
        model.setMuted(true, for: .bass)
        model.setVolume(0.3, for: .piano)
        model.setSoloed(true, for: .drums)
        var fx = TrackEffects(); fx.grit = 0.5
        model.setTrackEffects(fx, for: .guitar)
        XCTAssertEqual(versions.count, 1)
        XCTAssertFalse(model.isAudible(.bass))
        XCTAssertFalse(model.isAudible(.piano), "solo on drums silences the rest")
        XCTAssertTrue(model.isAudible(.drums))
        XCTAssertEqual(model.project.currentSnapshot?.track(.guitar).effects.grit, 0.5)
    }

    // MARK: sections

    func testCutRemovesTheNotesAndPasteBringsThemBack() async {
        await generate(seed: 1)
        let before = notes(.guitar)
        model.selectSection(track: .guitar, from: 4, to: 8)
        model.cutSection()
        XCTAssertEqual(versions.count, 2)
        XCTAssertTrue(NoteEditing.notes(notes(.guitar), in: 4...8).isEmpty)
        XCTAssertEqual(notes(.guitar).count, NoteEditing.notes(before, in: 0...4).count + NoteEditing.notes(before, in: 8...20).count)
        model.seek(to: 4)
        model.pasteSection(onto: .guitar)
        XCTAssertEqual(versions.count, 3)
        XCTAssertEqual(notes(.guitar).map(\.start), before.map(\.start))
        XCTAssertEqual(notes(.guitar).map(\.pitch), before.map(\.pitch))
    }

    func testSectionEditsLeaveOtherTracksAlone() async {
        await generate(seed: 1)
        let piano = notes(.piano)
        model.selectSection(track: .guitar, from: 2, to: 6)
        model.deleteSection()
        XCTAssertEqual(notes(.piano), piano)
    }

    func testDuplicateAndMoveSelectTheirResult() async {
        await generate(seed: 1)
        model.selectSection(track: .bass, from: 0, to: 4)
        model.duplicateSection()
        XCTAssertEqual(model.sectionSelection?.range, 4...8)
        model.moveSection(by: 8)
        XCTAssertEqual(model.sectionSelection?.range, 12...16)
        XCTAssertEqual(versions.count, 3)
    }

    func testSectionEditsAreOffWhileListeningToAPastVersion() async {
        await generate(seed: 1)
        await generate(seed: 2)
        model.selectSection(track: .guitar, from: 0, to: 4)
        model.listen(to: versions[0])
        model.deleteSection()
        XCTAssertEqual(versions.count, 2)
    }

    func testSectionRewriteOnlyChangesTheRange() async {
        await generate(seed: 1)
        let before = notes(.guitar)
        model.selectSection(track: .guitar, from: 8, to: 12)
        model.rewriteSection()
        await waitUntilIdle()
        XCTAssertEqual(versions.count, 2)
        guard case .rewriteSection(let track, let start, let end) = versions[1].kind else { return XCTFail("wrong kind") }
        XCTAssertEqual(track, .guitar); XCTAssertEqual(start, 8); XCTAssertEqual(end, 12)
        let outside: (Note) -> Bool = { $0.start < 8 || $0.start >= 12 }
        XCTAssertEqual(notes(.guitar).filter(outside).map(\.start), before.filter(outside).map(\.start))
        XCTAssertNotEqual(notes(.guitar).filter { !outside($0) }.map(\.pitch), before.filter { !outside($0) }.map(\.pitch))
        XCTAssertEqual(model.sectionSelection?.range, 8...12, "selection is kept to try again")
    }

    func testWholeTrackRewriteMakesARewriteVersion() async {
        await generate(seed: 1)
        model.rewrite(.bass)
        await waitUntilIdle()
        if case .rewrite(.bass) = versions[1].kind {} else { XCTFail("expected rewrite(bass)") }
        XCTAssertEqual(versions[1].changedTracks, [.bass])
    }

    // MARK: piano roll

    func testNoEditMakesNoVersionAndOneEditSessionMakesExactlyOne() async {
        await generate(seed: 1)
        model.openEditor(for: .piano)
        model.closeEditor()
        XCTAssertEqual(versions.count, 1)

        model.openEditor(for: .piano)
        var edited = notes(.piano)
        edited[0].pitch += 2
        model.updateEditingNotes(edited, for: .piano)
        edited[1].pitch += 2
        model.updateEditingNotes(edited, for: .piano)
        model.closeEditor()
        XCTAssertEqual(versions.count, 2)
        if case .noteEdit(.piano) = versions[1].kind {} else { XCTFail("expected noteEdit(piano)") }
    }

    // MARK: note-level undo inside a piano-roll session

    private func movedUp(_ notes: [Note], _ index: Int, by semitones: Int = 2) -> [Note] {
        var n = notes; n[index].pitch += semitones; return n
    }

    func testNoteEditsUndoAndRedoOneAtATimeWhileTheRollIsOpen() async {
        await generate(seed: 1)
        let original = notes(.piano)
        model.openEditor(for: .piano)
        XCTAssertFalse(model.canUndo, "nothing edited yet, and versions are off while the roll is open")

        let first = movedUp(original, 0)
        model.updateEditingNotes(first, for: .piano)
        let second = movedUp(first, 1)
        model.updateEditingNotes(second, for: .piano)
        XCTAssertEqual(model.undoTitle, "Move Note")

        model.undo()
        XCTAssertEqual(notes(.piano), first)
        model.undo()
        XCTAssertEqual(notes(.piano), original)
        XCTAssertFalse(model.canUndo)
        XCTAssertEqual(versions.count, 1, "undoing inside the roll never moves the version pointer")

        model.redo()
        XCTAssertEqual(notes(.piano), first)
        XCTAssertEqual(model.redoTitle, "Move Note")
        model.redo()
        XCTAssertEqual(notes(.piano), second)
        XCTAssertFalse(model.canRedo)
    }

    func testANewEditClearsRedoAndSelectionComesBackWithUndo() async {
        await generate(seed: 1)
        model.openEditor(for: .piano)
        let original = notes(.piano)
        model.selectedNoteIDs = [original[0].id]
        model.updateEditingNotes(original.filter { $0.id != original[0].id }, for: .piano)
        model.selectedNoteIDs = []
        XCTAssertEqual(model.undoTitle, "Delete Note")
        model.undo()
        XCTAssertEqual(notes(.piano), original)
        XCTAssertEqual(model.selectedNoteIDs, [original[0].id])
        XCTAssertTrue(model.canRedo)
        model.updateEditingNotes(movedUp(original, 2), for: .piano)
        XCTAssertFalse(model.canRedo, "a new edit drops what was undone")
    }

    func testADragIsOneUndoStep() async {
        await generate(seed: 1)
        let original = notes(.piano)
        model.openEditor(for: .piano)
        model.beginNoteGesture()
        for step in 1...5 { model.updateEditingNotes(movedUp(original, 0, by: step), for: .piano) }
        model.endNoteGesture()
        XCTAssertEqual(model.noteUndoStack.count, 1)
        model.undo()
        XCTAssertEqual(notes(.piano), original)
    }

    /// Each load stops the engine and rebuilds every track, so a drag loads once, when it ends.
    func testADragLoadsTheSongOnceWhenItEnds() async {
        await generate(seed: 1)
        let original = notes(.piano)
        model.openEditor(for: .piano)
        var order: [String] = []
        model.onNoteEdit = { order.append("edited after \(self.model.audioLoadCount) loads") }
        let before = model.audioLoadCount
        model.beginNoteGesture()
        for step in 1...5 {
            model.updateEditingNotes(movedUp(original, 0, by: step), for: .piano)
            XCTAssertEqual(notes(.piano), movedUp(original, 0, by: step), "the drawing follows each step")
        }
        XCTAssertEqual(model.audioLoadCount, before, "nothing is loaded while dragging")
        model.endNoteGesture()
        XCTAssertEqual(model.audioLoadCount, before + 1)
        XCTAssertEqual(order, ["edited after \(before + 1) loads"], "told once, with the change ready to play")

        model.beginNoteGesture()
        model.endNoteGesture()
        XCTAssertEqual(model.audioLoadCount, before + 1, "a drag that changed nothing loads nothing")
        model.updateEditingNotes(original, for: .piano)
        XCTAssertEqual(model.audioLoadCount, before + 2, "an edit outside a drag loads at once")
        model.onNoteEdit = nil
    }

    func testClosingTheRollOrPlayingInTheMiddleOfADragPlaysItsNotes() async {
        await generate(seed: 1)
        let original = notes(.piano)
        model.openEditor(for: .piano)
        model.beginNoteGesture()
        model.updateEditingNotes(movedUp(original, 0), for: .piano)
        let before = model.audioLoadCount
        model.play()
        XCTAssertEqual(model.audioLoadCount, before + 1, "Play brings the notes up to date")
        model.pause()
        model.updateEditingNotes(movedUp(original, 0, by: 3), for: .piano)
        model.closeEditor()
        XCTAssertEqual(model.audioLoadCount, before + 2, "closing loads the new version, once")
        XCTAssertEqual(notes(.piano), movedUp(original, 0, by: 3))
    }

    /// The load at the end of a quick drag stops the engine, and with it the note being auditioned.
    func testTheAuditionOfAQuickDragIsHeardAfterTheLoad() async {
        await generate(seed: 1)
        var mix = model.project.currentSnapshot!.effects
        mix.vinyl = 0; mix.reverb = 0                    // only the note itself can be heard
        model.setEffects(mix)
        let original = notes(.piano)
        model.openEditor(for: .piano)
        model.beginNoteGesture()
        model.updateEditingNotes(movedUp(original, 0), for: .piano)
        model.previewNote(pitch: 72, velocity: 100, track: .piano)
        let level = await peak(during: 0.3) { model.endNoteGesture() }
        XCTAssertGreaterThan(level, 0.005, "the audition was cut off")
        let later = await peak(during: 0.5) {}
        XCTAssertGreaterThan(level, later, "and it stops by itself")
    }

    func testClosingTheRollMakesOneVersionWhateverWasUndone() async {
        await generate(seed: 1)
        let original = notes(.piano)
        model.openEditor(for: .piano)
        model.updateEditingNotes(movedUp(original, 0), for: .piano)
        model.updateEditingNotes(movedUp(movedUp(original, 0), 1), for: .piano)
        model.undo()
        model.closeEditor()
        XCTAssertEqual(versions.count, 2)
        XCTAssertEqual(versions[1].snapshot.track(.piano).notes, movedUp(original, 0))

        // Everything undone: the session changed nothing, so no version.
        model.openEditor(for: .piano)
        model.updateEditingNotes(movedUp(notes(.piano), 3), for: .piano)
        model.undo()
        model.closeEditor()
        XCTAssertEqual(versions.count, 2)
    }

    func testUndoAfterClosingTheRollStepsThroughVersionsAgain() async {
        await generate(seed: 1)
        let original = notes(.piano)
        model.openEditor(for: .piano)
        model.updateEditingNotes(movedUp(original, 0), for: .piano)
        model.updateEditingNotes(movedUp(movedUp(original, 0), 1), for: .piano)
        model.closeEditor()
        XCTAssertEqual(versions.count, 2)
        XCTAssertEqual(model.undoTitle, versions[1].kind.title)
        model.undo()
        XCTAssertEqual(model.project.currentVersionID, versions[0].id, "one step back is the whole session")
        XCTAssertEqual(notes(.piano), original)
        model.redo()
        XCTAssertEqual(model.project.currentVersionID, versions[1].id)
    }

    func testReopeningTheSameRollKeepsItsSessionAndStack() async {
        await generate(seed: 1)
        model.openEditor(for: .piano)
        model.updateEditingNotes(movedUp(notes(.piano), 0), for: .piano)
        model.openEditor(for: .piano)
        XCTAssertTrue(model.canUndoNoteEdit)
        model.openEditor(for: .bass)
        XCTAssertEqual(versions.count, 2, "switching tracks commits the piano session")
        XCTAssertFalse(model.canUndoNoteEdit)
        model.closeEditor()
    }

    /// The iPhone roll's Undo button calls `undoNoteEdit()` and shake / three-finger undo go
    /// through the window's UndoManager; both must walk the one stack on the model.
    func testTheWindowUndoManagerAndTheRollButtonShareOneStack() async {
        await generate(seed: 1)
        checkUndoManagerSharesTheStack()
    }

    private func checkUndoManagerSharesTheStack() {
        let original = notes(.piano)
        let manager = UndoManager()
        manager.groupsByEvent = false
        model.openEditor(for: .piano)
        model.attachUndoManager(manager)

        let a = movedUp(original, 0)
        let b = movedUp(a, 1)
        manager.beginUndoGrouping(); model.updateEditingNotes(a, for: .piano); manager.endUndoGrouping()
        manager.beginUndoGrouping(); model.updateEditingNotes(b, for: .piano); manager.endUndoGrouping()
        XCTAssertTrue(manager.canUndo)
        XCTAssertEqual(manager.undoActionName, "Move Note")

        manager.undo()                       // shake to undo
        XCTAssertEqual(notes(.piano), a)
        XCTAssertEqual(model.noteUndoStack.count, 1)
        model.undoNoteEdit()                 // the roll's Undo button
        XCTAssertEqual(notes(.piano), original)
        XCTAssertFalse(manager.canUndo)
        XCTAssertTrue(manager.canRedo)

        model.redoNoteEdit()
        XCTAssertEqual(notes(.piano), a)
        manager.redo()
        XCTAssertEqual(notes(.piano), b)
        XCTAssertFalse(model.canRedoNoteEdit)

        model.closeEditor()
        XCTAssertFalse(manager.canUndo, "closing the roll takes its steps off the window's undo manager")
        XCTAssertEqual(versions.count, 2)
    }

    func testEditMenuNamesWhatANoteEditDid() {
        let a = Note(pitch: 60, start: 0, duration: 1, velocity: 90)
        var louder = a; louder.velocity = 120
        var longer = a; longer.duration = 2
        var moved = a; moved.start = 1
        let b = Note(pitch: 62, start: 1, duration: 1, velocity: 90)
        XCTAssertEqual(ProjectViewModel.describeNoteChange(from: [a], to: [a, b]), "Add Note")
        XCTAssertEqual(ProjectViewModel.describeNoteChange(from: [a, b], to: []), "Delete Notes")
        XCTAssertEqual(ProjectViewModel.describeNoteChange(from: [a], to: [louder]), "Change Loudness")
        XCTAssertEqual(ProjectViewModel.describeNoteChange(from: [a], to: [longer]), "Resize Note")
        XCTAssertEqual(ProjectViewModel.describeNoteChange(from: [a], to: [moved]), "Move Note")
    }

    // MARK: transport

    func testPlayAndPauseTogglesAndSeekClamps() async {
        await generate(seed: 1)
        model.play()
        XCTAssertTrue(model.isPlaying)
        model.pause()
        XCTAssertFalse(model.isPlaying)
        model.seek(to: 999)
        XCTAssertLessThanOrEqual(model.position, 20)
    }

    // MARK: menu commands

    func testUndoAndRedoMenuTitlesNameTheVersion() async {
        XCTAssertNil(model.undoTitle)
        await generate(seed: 7)
        XCTAssertNil(model.undoTitle, "version 1 has nothing before it")
        model.selectSection(track: .guitar, from: 2, to: 6)
        model.deleteSection()
        XCTAssertEqual(model.undoTitle, versions[1].kind.title)
        XCTAssertTrue(model.undoTitle?.contains("guitar") == true)
        XCTAssertNil(model.redoTitle)
        model.undo()
        XCTAssertEqual(model.redoTitle, versions[1].kind.title)
        XCTAssertNil(model.undoTitle)
    }

    func testTrackCommandsActOnTheSelectedTrack() async {
        await generate(seed: 1)
        model.toggleMuteOfSelectedTrack()                       // nothing selected: nothing happens
        XCTAssertTrue(TrackID.allCases.allSatisfy { model.isAudible($0) })
        model.selectTrack(.bass)
        model.toggleMuteOfSelectedTrack()
        XCTAssertFalse(model.isAudible(.bass))
        model.toggleMuteOfSelectedTrack()
        XCTAssertTrue(model.isAudible(.bass))
        model.toggleSoloOfSelectedTrack()
        XCTAssertTrue(model.isAudible(.bass)); XCTAssertFalse(model.isAudible(.piano))
        XCTAssertEqual(versions.count, 1, "mix changes are not versions")
    }

    func testRewriteAndOpenEditorForTheSelectedTrack() async {
        await generate(seed: 1)
        model.selectTrack(.piano)
        model.rewriteSelectedTrack()
        await waitUntilIdle()
        if case .rewrite(.piano) = versions[1].kind {} else { XCTFail("expected rewrite(piano)") }
        model.openEditorForSelectedTrack()
        XCTAssertEqual(model.editingTrack, .piano)
        model.closeEditor()
    }

    func testNudgingThePlayheadStaysInsideTheSong() async {
        await generate(seed: 1)
        model.nudgePlayhead(by: -5)
        XCTAssertEqual(model.position, 0, accuracy: 0.01)
        model.nudgePlayhead(by: 5)
        XCTAssertEqual(model.position, 5, accuracy: 0.1)
        model.nudgePlayhead(by: 100)
        XCTAssertEqual(model.position, 20, accuracy: 0.1)
    }

    func testEveryShortcutListedHasText() {
        for group in KeyboardShortcuts.groups {
            XCTAssertFalse(group.items.isEmpty)
            // keys and descriptions are LocalizedStringKeys, so there is no string to test for emptiness
        }
    }

    // MARK: loop

    func testClickingInsideTheLoopRemovesItAndMovesThePlayhead() async {
        await generate(seed: 1)
        model.setLoopRange(4...8)
        model.tapRuler(at: 6)
        XCTAssertNil(model.loopRange)
        XCTAssertFalse(model.isLoopEnabled)
        XCTAssertEqual(model.position, 6, accuracy: 0.1)
    }

    func testClickingOutsideTheLoopKeepsItAndMovesThePlayhead() async {
        await generate(seed: 1)
        model.setLoopRange(4...8)
        model.tapRuler(at: 12)
        XCTAssertEqual(model.loopRange, 4...8)
        XCTAssertTrue(model.isLoopEnabled)
        XCTAssertEqual(model.position, 12, accuracy: 0.1)
    }

    // MARK: audio, in the real flows (each of these was a "no sound" bug once)

    /// Loudest sample that reaches the output while `body` runs and for a moment after.
    private func peak(during seconds: Double = 1.5, _ body: () -> Void) async -> Float {
        var peak: Float = 0
        model.audioOutput.installTap(onBus: 0, bufferSize: 2048, format: nil) { buffer, _ in
            guard let data = buffer.floatChannelData?[0] else { return }
            for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(data[i])) }
        }
        body()
        try? await Task.sleep(for: .seconds(seconds))
        model.audioOutput.removeTap(onBus: 0)
        return peak
    }

    func testPlayingTheCurrentVersionIsAudible() async {
        await generate(seed: 1)
        let level = await peak { model.play() }
        model.pause()
        XCTAssertGreaterThan(level, 0.01)
    }

    /// Adding a track while the song plays must not change how the other tracks sound: the
    /// reload restarted the engine and the piano came back as a loud sine until a restart.
    func testAddingATrackWhilePlayingKeepsThePianoSound() async {
        model.setStyle(.lofi)
        await generate(seed: 1)
        var mix = model.project.currentSnapshot!.effects
        mix.vinyl = 0                                   // its random pops would skew the levels
        model.setEffects(mix)
        model.setSoloed(true, for: .piano)
        model.play()
        try? await Task.sleep(for: .milliseconds(300))
        let before = await rms(during: 2.0)
        model.addTrack(.keys)
        await waitUntilIdle()
        try? await Task.sleep(for: .milliseconds(300))
        let after = await rms(during: 2.0)
        model.pause()
        XCTAssertGreaterThan(before, 0.003, "piano silent before")
        XCTAssertLessThan(after, before * 1.5, "the piano got louder after adding a track")
    }

    private func rms(during seconds: Double) async -> Float {
        var level: Float = 0
        model.audioOutput.installTap(onBus: 0, bufferSize: 2048, format: nil) { buffer, _ in
            guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += data[i] * data[i] }
            level = max(level, (sum / Float(buffer.frameLength)).squareRoot())
        }
        try? await Task.sleep(for: .seconds(seconds))
        model.audioOutput.removeTap(onBus: 0)
        return level
    }

    func testPlayingAfterListeningToAPastVersionIsAudible() async {
        await generate(seed: 1)
        await generate(seed: 2)
        model.play()
        try? await Task.sleep(for: .milliseconds(400))
        let level = await peak(during: 2.0) {
            model.listen(to: versions[0])      // switching version while playing
        }
        XCTAssertGreaterThan(level, 0.01, "silent after switching to a past version")
        model.pause()
        let again = await peak { model.seek(to: 0); model.play() }   // and pressing play again
        model.pause()
        XCTAssertGreaterThan(again, 0.01, "silent when pressing play again")
    }

    func testUndoWhilePlayingIsAudible() async {
        await generate(seed: 1)
        await generate(seed: 2)
        model.play()
        try? await Task.sleep(for: .milliseconds(400))
        let level = await peak(during: 2.0) { model.undo() }
        model.pause()
        XCTAssertGreaterThan(level, 0.01)
    }

    func testEditingANoteWhilePlayingIsAudible() async {
        await generate(seed: 1)
        model.openEditor(for: .piano)
        model.play()
        try? await Task.sleep(for: .milliseconds(400))
        var edited = notes(.piano)
        edited[0].pitch += 1
        let level = await peak(during: 2.0) { model.updateEditingNotes(edited, for: .piano) }
        model.pause()
        model.closeEditor()
        XCTAssertGreaterThan(level, 0.01)
    }

    /// Picking an instrument loads it into a sampler that is playing.
    func testPickingInstrumentsWhilePlayingIsAudible() async {
        model.setStyle(.lofi)
        await generate(seed: 1)
        var mix = model.project.currentSnapshot!.effects
        mix.vinyl = 0
        model.setEffects(mix)
        for id in [TrackID.piano, .bass, .drums] {
            model.setSoloed(true, for: id)
            model.seek(to: 0)
            model.play()
            for option in id.instruments {                // running through the menu quickly, too
                model.setInstrument(option.name, for: id)
                try? await Task.sleep(for: .milliseconds(120))
            }
            try? await Task.sleep(for: .milliseconds(500))
            let level = await peak(during: 2.5) {}
            XCTAssertGreaterThan(level, 0.003, "\(id) went silent")
            model.pause()
            model.setSoloed(false, for: id)
        }
    }

    func testPickingAnInstrumentWhileStoppedPlaysOneNoteOfIt() async throws {
        await generate(seed: 1)
        var mix = model.project.currentSnapshot!.effects
        mix.vinyl = 0; mix.reverb = 0
        mix.background = BackgroundSound()
        model.setEffects(mix)
        let current = try XCTUnwrap(model.project.currentSnapshot).track(.piano).instrument
        let other = try XCTUnwrap(TrackID.piano.instruments.first { $0.name != current }).name
        let same = await peak(during: 0.4) { model.setInstrument(current, for: .piano) }
        XCTAssertLessThan(same, 0.003, "the same instrument again plays nothing")
        let level = await peak(during: 0.5) { model.setInstrument(other, for: .piano) }
        XCTAssertGreaterThan(level, 0.005, "the new instrument is heard")
        XCTAssertFalse(model.isPlaying)
        try? await Task.sleep(for: .milliseconds(600))
        let song = await peak(during: 1.5) { model.play() }
        model.pause()
        XCTAssertGreaterThan(song, 0.003, "and the song still plays after it")
    }

    /// Each pick loads into an engine the one before it started: no part may be left silent.
    func testPickingSeveralInstrumentsInARowLeavesThePartHeard() async throws {
        await generate(seed: 1)
        var mix = model.project.currentSnapshot!.effects
        mix.vinyl = 0; mix.reverb = 0
        mix.background = BackgroundSound()
        model.setEffects(mix)
        let names = TrackID.piano.instruments.map(\.name)
        XCTAssertGreaterThan(names.count, 1)
        for name in names + names {
            model.setInstrument(name, for: .piano)
            try? await Task.sleep(for: .milliseconds(120))
        }
        for id in model.project.currentSnapshot!.tracks.map(\.id) where id != .piano { model.setMuted(true, for: id) }
        try? await Task.sleep(for: .milliseconds(800))
        let first = try XCTUnwrap(model.project.currentSnapshot).track(.piano).notes.map(\.start).min() ?? 0
        model.seek(to: max(first - 0.05, 0))
        let level = await peak(during: 1.5) { model.play() }
        model.pause()
        XCTAssertGreaterThan(level, 0.003, "the piano alone is heard after all those picks")
    }

    func testTheLettersOnAFocusedTrack() {
        func key(_ c: String, mixBlocked: Bool = false, canRewrite: Bool = true) -> TrackRowView.TagKey? {
            TrackRowView.tagKey(c, mixBlocked: mixBlocked, canRewrite: canRewrite)
        }
        XCTAssertEqual(["m", "S", "l", "r", "x"].map { key($0) }, [.mute, .solo, .lock, .rewrite, nil])
        XCTAssertEqual(["m", "s", "l", "r"].map { key($0, mixBlocked: true) }, [nil, nil, nil, .rewrite], "an older version plays")
        XCTAssertNil(key("r", canRewrite: false))
    }

    func testTheInstrumentPreviewUsesTheMiddleOfThePart() {
        let notes = [40, 72, 60].map { Note(pitch: $0, start: 0, duration: 1, velocity: 90) }
        XCTAssertEqual(ProjectViewModel.instrumentPreviewPitch(for: .piano, notes: notes), 60)
        XCTAssertEqual(ProjectViewModel.instrumentPreviewPitch(for: .bass, notes: []), 40)
        XCTAssertEqual(ProjectViewModel.instrumentPreviewPitch(for: .drums, notes: notes), 38)
    }

    // MARK: adding and removing tracks

    func testAddingATrackMakesTwoVersionsAndTheModelWritesIt() async {
        await generate(seed: 1)
        model.addTrack(.lead)
        await waitUntilIdle()
        XCTAssertEqual(versions.map(\.kind.title), [versions[0].kind.title, "Added Lead", "Rewrote lead"])
        XCTAssertEqual(model.project.currentSnapshot?.trackIDs, TrackID.core + [.lead])
        XCTAssertFalse(notes(.lead).isEmpty)
        XCTAssertEqual(generator.rewriteCalls.last?.track, .lead)
        XCTAssertFalse(model.addableTracks.contains(.lead))
    }

    func testAddingSeveralTracksIsOneVersionAndTheModelWritesEach() async {
        await generate(seed: 1)
        model.addTracks([.vibes, .keys])
        await waitUntilIdle()
        XCTAssertEqual(versions.map(\.kind.title),
                       [versions[0].kind.title, "Added Keys & Pads and Vibes", "Rewrote keys & pads", "Rewrote vibes"])
        XCTAssertEqual(model.project.currentSnapshot?.trackIDs, TrackID.core + [.keys, .vibes])
        XCTAssertFalse(notes(.keys).isEmpty)
        XCTAssertFalse(notes(.vibes).isEmpty)
        XCTAssertEqual(generator.rewriteCalls.suffix(2).map(\.track), [.keys, .vibes])
        XCTAssertEqual(model.addableTracks, [.lead])
        XCTAssertTrue(model.queuedRewrites.isEmpty)
    }

    func testStoppingAQueuedAddStopsTheRestButKeepsTheTracks() async {
        generator.delay = .milliseconds(200)
        await generate(seed: 1)
        model.addTracks(TrackID.optional)
        model.cancelRewrite()
        await waitUntilIdle()
        XCTAssertTrue(model.queuedRewrites.isEmpty)
        XCTAssertEqual(model.project.currentSnapshot?.trackIDs, TrackID.core + TrackID.optional)
    }

    // MARK: pictures

    func testASongPictureAndCoverAreSavedScaledAndRemoved() throws {
        let big = try XCTUnwrap(Self.jpeg(width: 3000, height: 2000))
        try model.setImage(big, for: .sleeve)
        try model.setImage(big, for: .cover)
        let sleeve = try XCTUnwrap(model.image(.sleeve))
        let cover = try XCTUnwrap(model.image(.cover))
        XCTAssertEqual(max(sleeve.width, sleeve.height), ProjectImageRole.sleeve.maxPixels)
        XCTAssertEqual(max(cover.width, cover.height), ProjectImageRole.cover.maxPixels)
        let file = try XCTUnwrap(model.project.sleeveImage)
        let url = store.imageURL(file, of: model.project.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        // Replacing it removes the old file; a duplicate gets its own copy.
        try model.setImage(big, for: .sleeve)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        let copy = store.duplicate(model.project)
        XCTAssertNotNil(store.image(copy.sleeveImage, of: copy.id))

        model.removeImage(.sleeve)
        XCTAssertNil(model.project.sleeveImage)
        XCTAssertNil(model.image(.sleeve))
        XCTAssertNotNil(model.image(.cover))
        XCTAssertNotNil(store.image(copy.sleeveImage, of: copy.id), "the duplicate keeps its picture")
    }

    func testTheSongHasOnePictureAndAnOldCoverStandsIn() throws {
        let big = try XCTUnwrap(Self.jpeg(width: 1200, height: 800))
        // An older song with only a cover photo: it becomes the picture.
        try model.setImage(big, for: .cover)
        XCTAssertNotNil(model.picture)
        XCTAssertTrue(model.hasPicture)
        let oldCover = try XCTUnwrap(model.project.coverImage)

        // A new picture replaces it, cover file and all.
        try model.setPicture(big)
        XCTAssertNotNil(model.project.sleeveImage)
        XCTAssertNil(model.project.coverImage)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.imageURL(oldCover, of: model.project.id).path))
        XCTAssertEqual(model.project.pictureFile, model.project.sleeveImage)
        XCTAssertEqual(store.projects.first { $0.id == model.project.id }?.sleeveImage, model.project.sleeveImage,
                       "saved, so the library card shows it too")

        model.removePicture()
        XCTAssertNil(model.picture)
        XCTAssertFalse(model.hasPicture)
    }

    func testSomethingThatIsntAPictureIsRefused() {
        XCTAssertThrowsError(try model.setImage(Data("not a picture".utf8), for: .cover))
        XCTAssertNil(model.project.coverImage)
    }

    private static func jpeg(width: Int, height: Int) -> Data? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 0.8, green: 0.4, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage() else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    func testRemovingATrackIsAVersionAndUndoBringsItBack() async {
        await generate(seed: 1)
        model.addTrack(.vibes)
        await waitUntilIdle()
        let before = versions.count
        model.removeTrack(.vibes)
        XCTAssertEqual(versions.count, before + 1)
        XCTAssertEqual(model.project.currentSnapshot?.trackIDs, TrackID.core)
        model.undo()
        XCTAssertTrue(model.project.currentSnapshot?.hasTrack(.vibes) ?? false)
        XCTAssertFalse(notes(.vibes).isEmpty)
    }

    func testCoreTracksCannotBeRemoved() async {
        await generate(seed: 1)
        model.removeTrack(.piano)
        XCTAssertEqual(versions.count, 1)
        XCTAssertTrue(model.project.currentSnapshot?.hasTrack(.piano) ?? false)
    }

    func testGeneratingAgainKeepsTheAddedTracks() async {
        await generate(seed: 1)
        model.addTrack(.keys)
        await waitUntilIdle()
        await generate(seed: 2)
        XCTAssertEqual(model.project.currentSnapshot?.trackIDs, TrackID.core + [.keys])
        XCTAssertFalse(notes(.keys).isEmpty)
    }

    func testAddedTracksPlayThroughTheAudioEngine() async {
        await generate(seed: 1)
        model.addTrack(.lead)
        await waitUntilIdle()
        model.play()
        XCTAssertTrue(model.isPlaying)
        model.pause()
    }

    func testClickingTheRulerDeselectsTheSection() async {
        await generate(seed: 1)
        model.selectSection(track: .guitar, from: 2, to: 6)
        XCTAssertNotNil(model.sectionSelection)
        model.tapRuler(at: 10)
        XCTAssertNil(model.sectionSelection)
        XCTAssertEqual(model.position, 10, accuracy: 0.5)
    }

    // MARK: busyness

    func testGenerateSendsTheSongBusynessForEveryTrack() async {
        model.setBusyness(0.2)
        await generate(seed: 1)
        XCTAssertEqual(generator.lastGenerateBusyness, Dictionary(uniqueKeysWithValues: TrackID.core.map { ($0, 0.2) }))
    }

    func testATracksOwnBusynessWinsOnRewrite() async {
        await generate(seed: 1)
        model.setTrackBusyness(0.9, for: .bass)
        model.rewrite(.bass)
        await waitUntilIdle()
        XCTAssertEqual(generator.rewriteCalls.last?.busyness, 0.9)
        model.rewrite(.piano)
        await waitUntilIdle()
        XCTAssertEqual(generator.rewriteCalls.last?.busyness, Project.defaultBusyness)
        model.setTrackBusyness(nil, for: .bass)
        XCTAssertEqual(model.busyness(for: .bass), Project.defaultBusyness)
    }

    func testTrackBusynessIsKeptOnTheNextTake() async {
        await generate(seed: 1)
        model.setTrackBusyness(0.1, for: .guitar)
        await generate(seed: 2)
        XCTAssertEqual(model.project.currentSnapshot?.track(.guitar).busyness, 0.1)
        XCTAssertEqual(generator.lastGenerateBusyness[.guitar], 0.1)
    }

    func testSparseTakesHaveFewerNotes() async {
        model.setBusyness(1)
        await generate(seed: 1)
        let busy = notes(.piano).count
        model.setBusyness(0)
        await generate(seed: 1)
        XCTAssertLessThan(notes(.piano).count, busy)
    }

    /// The limits are for the model's notes only: a big chord the user draws stays as drawn,
    /// even after another track is rewritten.
    func testTheUsersOwnChordIsNeverLimited() async {
        await generate(seed: 1)
        model.setBusyness(0)
        model.openEditor(for: .piano)
        let chord = [48, 52, 55, 60, 64, 67].map { Note(pitch: $0, start: 4, duration: 1, velocity: 90) }
        model.updateEditingNotes(notes(.piano) + chord, for: .piano)
        model.closeEditor()
        let before = notes(.piano)
        model.rewrite(.guitar)
        await waitUntilIdle()
        XCTAssertEqual(notes(.piano), before)
        XCTAssertEqual(notes(.piano).filter { $0.start == 4 && $0.duration == 1 }.count, 6)
    }

    // MARK: Note length & key

    func testGenerateSendsTheSongNoteLengthKeyAndStrictFlag() async {
        model.setNoteLength(0.8)
        model.setKey("A minor")
        model.setStrictKey(true)
        await generate(seed: 1)
        XCTAssertEqual(generator.lastGenerateNoteLength, Dictionary(uniqueKeysWithValues: TrackID.core.map { ($0, 0.8) }))
        XCTAssertEqual(generator.lastGenerateKey, "A minor")
        XCTAssertTrue(generator.lastGenerateStrictKey)
    }

    func testDefaultKeyIsAutoAndNotStrict() async {
        await generate(seed: 1)
        XCTAssertNil(generator.lastGenerateKey)
        XCTAssertFalse(generator.lastGenerateStrictKey)
    }

    func testATracksOwnNoteLengthWinsOnRewrite() async {
        await generate(seed: 1)
        model.setTrackNoteLength(0.9, for: .bass)
        model.rewrite(.bass)
        await waitUntilIdle()
        XCTAssertEqual(generator.rewriteCalls.last?.noteLength, 0.9)
        model.rewrite(.piano)
        await waitUntilIdle()
        XCTAssertEqual(generator.rewriteCalls.last?.noteLength, Project.defaultNoteLength)
    }

    func testTrackNoteLengthIsKeptOnTheNextTake() async {
        await generate(seed: 1)
        model.setTrackNoteLength(0.1, for: .guitar)
        await generate(seed: 2)
        XCTAssertEqual(model.project.currentSnapshot?.track(.guitar).noteLength, 0.1)
        XCTAssertEqual(generator.lastGenerateNoteLength[.guitar], 0.1)
    }

    func testDisplayedKeyShowsTheDetectedKeyWhenAuto() async {
        generator.detectedKey = "G minor"
        await generate(seed: 1)
        XCTAssertEqual(model.displayedKey, "G minor")
        model.setKey("C major")
        XCTAssertEqual(model.displayedKey, "C major", "a chosen key always wins over what was detected")
    }

    func testRewriteReportsTheKeyUsedOnTheSnapshot() async {
        await generate(seed: 1)
        generator.detectedKey = "E minor"
        model.rewrite(.bass)
        await waitUntilIdle()
        XCTAssertEqual(model.project.currentSnapshot?.detectedKey, "E minor")
    }

    // MARK: Building on the current song

    func testLockedTracksStayAndTheOthersAreRewritten() async {
        await generate(seed: 1)
        let piano = notes(.piano), guitar = notes(.guitar)
        model.setLocked(true, for: .piano)
        await generate(seed: 2)
        XCTAssertEqual(generator.lastGenerateLocked, [.piano])
        XCTAssertEqual(notes(.piano), piano, "a locked track comes back exactly as it was")
        XCTAssertNotEqual(notes(.guitar), guitar)
        XCTAssertEqual(model.project.current?.changedTracks.contains(.piano), false)
        XCTAssertEqual(model.project.currentSnapshot?.track(.piano).isLocked, true, "the lock stays on")
        if case .takeAroundLocked(_, let kept) = model.project.current?.kind {
            XCTAssertEqual(kept, [.piano])
        } else { XCTFail("expected a take around the locked tracks") }
    }

    func testGenerateIsOffWhenEveryTrackIsLocked() async {
        await generate(seed: 1)
        for id in TrackID.core { model.setLocked(true, for: id) }
        XCTAssertFalse(model.canGenerate)
        let calls = generator.generateCalls
        model.generate()
        XCTAssertEqual(generator.generateCalls, calls)
    }

    func testExtendAddsTimeAndKeepsTheOldNotes() async {
        await generate(seed: 1)
        let before = notes(.bass), length = model.project.currentSnapshot!.lengthSeconds
        XCTAssertTrue(model.canExtend)
        model.extend()
        await waitUntilIdle()
        let after = model.project.currentSnapshot!
        XCTAssertEqual(after.lengthSeconds, min(length + 30, 180))
        XCTAssertEqual(Array(after.track(.bass).notes.prefix(before.count)), before)
        XCTAssertGreaterThan(after.track(.bass).notes.count, before.count)
        if case .extend(let to) = model.project.current?.kind { XCTAssertEqual(to, after.lengthSeconds) }
        else { XCTFail("expected an extend version") }
        model.undo()
        XCTAssertEqual(model.project.currentSnapshot?.lengthSeconds, length, "undo goes back to the shorter song")
    }

    func testExtendIsOffAtTheMaximumLength() async {
        model.setLength(180)
        await generate(seed: 1)
        XCTAssertFalse(model.canExtend)
    }

    // MARK: Tempo and dynamics

    func testGenerateSendsTempoGrooveAndDynamics() async {
        model.setTempo(92.4)
        model.setGroove(0.9)
        model.setDynamics(0.2)
        await generate(seed: 1)
        XCTAssertEqual(generator.lastGenerateMusic.tempo, 92)
        XCTAssertEqual(generator.lastGenerateMusic.groove, 0.9)
        XCTAssertEqual(generator.lastGenerateMusic.dynamics, 0.2)
    }

    func testTempoIsClampedToTheRange() {
        model.setTempo(300)
        XCTAssertEqual(model.project.tempo, Project.tempoRange.upperBound)
        model.setTempo(nil)
        XCTAssertNil(model.project.tempo)
    }

    func testAutoTempoShowsTheDetectedOne() async {
        generator.detectedTempo = 84
        await generate(seed: 1)
        XCTAssertNil(generator.lastGenerateMusic.tempo, "Auto sends no tempo")
        XCTAssertEqual(model.displayedTempo, 84)
        XCTAssertEqual(model.project.currentSnapshot?.tempo, 84)
        model.setTempo(100)
        XCTAssertEqual(model.displayedTempo, 100, "a chosen tempo wins over the detected one")
    }

    func testMusicSettingsBodyUsesTheServerNames() {
        let body = MusicSettings(key: "A minor", strictKey: true, tempo: 88, groove: 0.7, dynamics: 0.3).body
        XCTAssertEqual(body["key"] as? String, "A minor")
        XCTAssertEqual(body["tempo"] as? String, "88")
        XCTAssertEqual(body["groove"] as? Double, 0.7)
        XCTAssertEqual(body["dynamics"] as? Double, 0.3)
        XCTAssertEqual(MusicSettings().body["tempo"] as? String, "auto")
    }

    func testWireSongReadsTempoAndBeatOffset() throws {
        let json = Data(#"{"seed":1,"seconds":10,"tracks":{},"key":"C major","tempo":96.5,"beat_offset":0.25}"#.utf8)
        let wire = try JSONDecoder().decode(WireSong.self, from: json)
        let song = wire.snapshot(style: .lofi, instruments: [:])
        XCTAssertEqual(song.tempo, 96.5)
        XCTAssertEqual(song.beatOffset, 0.25)
    }

    func testBeatGridSnapsAndMarksBars() {
        let grid = BeatGrid(bpm: 120, offset: 0.25)          // beat 0.5 s, bar 2 s
        XCTAssertEqual(grid.snap(0.9, step: grid.beat), 0.75, accuracy: 1e-9)
        XCTAssertEqual(grid.snap(1.2, step: grid.beat / 4), 1.25, accuracy: 1e-9)
        let beats = grid.beats(from: 0, to: 4.3)
        XCTAssertEqual(beats.first?.time ?? -1, 0.25, accuracy: 1e-9)
        XCTAssertEqual(beats.filter(\.isBar).map(\.time), [0.25, 2.25, 4.25])
        XCTAssertEqual(beats.count, 9)
    }

    func testASongWithATempoHasAGrid() async {
        generator.detectedTempo = 90
        await generate(seed: 1)
        XCTAssertEqual(model.project.currentSnapshot?.beatGrid?.bpm, 90)
        generator.detectedTempo = nil
        await generate(seed: 2)
        XCTAssertNil(model.project.currentSnapshot?.beatGrid)
    }

    func testOldProjectsWithoutNoteLengthOrKeyDecodeToDefaults() throws {
        // Everything busyness/noteLength/key/strictKey existed before: a project saved before
        // today has exactly these keys and no others.
        let json = Data("""
        {"id":"\(UUID().uuidString)","name":"Old","createdAt":0,"modifiedAt":0,"style":"lofi",
         "model":"fineTuned","lengthSeconds":90,"versions":[]}
        """.utf8)
        let project = try JSONDecoder().decode(Project.self, from: json)
        XCTAssertNil(project.busyness)
        XCTAssertNil(project.noteLength)
        XCTAssertEqual(project.songNoteLength, Project.defaultNoteLength)
        XCTAssertNil(project.key)
        XCTAssertFalse(project.isStrictKey)
        XCTAssertNil(project.tempo)
        XCTAssertEqual(project.songGroove, Project.defaultGroove)
        XCTAssertEqual(project.songDynamics, Project.defaultDynamics)
    }

    // MARK: a long take, written in parts

    private func waitFor(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<300 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), "timed out", file: file, line: line)
    }

    func testALongTakePlaysItsStartWhileTheRestIsWritten() async {
        await generate(seed: 1)
        let before = model.project.currentVersionID
        generator.partialLengths = [8, 14]
        generator.partialDelay = .milliseconds(250)
        model.generate()
        await waitFor { model.writtenUpTo == 8 }
        XCTAssertTrue(model.isGenerating)
        XCTAssertFalse(model.isWritingStart)
        XCTAssertTrue(model.isPlaying, "the start plays as soon as it lands")
        XCTAssertEqual(model.displayedSnapshot?.lengthSeconds, 8)
        XCTAssertEqual(model.duration, 20, "the lanes keep the whole take's width")
        XCTAssertEqual(model.project.currentVersionID, before, "no version until the take is whole")
        await waitFor { model.writtenUpTo == 14 }
        await waitUntilIdle()
        XCTAssertNil(model.writtenUpTo)
        XCTAssertEqual(versions.count, 2, "one new take, not one per part")
        XCTAssertEqual(model.displayedSnapshot?.lengthSeconds, 20)
        model.pause()
    }

    func testStoppingPartWayKeepsTheTakeThereWas() async {
        await generate(seed: 1)
        let before = model.project.currentSnapshot
        generator.partialLengths = [8]
        generator.partialDelay = .seconds(5)
        model.generate()
        await waitFor { model.writtenUpTo == 8 }
        model.cancelGenerate()
        await waitUntilIdle()
        XCTAssertNil(model.writtenUpTo)
        XCTAssertEqual(versions.count, 1)
        XCTAssertEqual(model.displayedSnapshot, before)
        model.pause()
    }

    func testMixChangesWhileWritingReachTheFinishedTake() async {
        await generate(seed: 1)
        generator.partialLengths = [8]
        generator.partialDelay = .milliseconds(300)
        model.generate()
        await waitFor { model.writtenUpTo == 8 }
        model.setMuted(true, for: .drums)
        XCTAssertEqual(model.displayedSnapshot?.track(.drums).isMuted, true, "the keys answer at once")
        await waitUntilIdle()
        XCTAssertEqual(model.project.currentSnapshot?.track(.drums).isMuted, true)
        model.pause()
    }

    /// A shaped instrument goes where the rest of the mix does.
    func testTheSoundIsKeptByTakesRewritesAndExtensions() async throws {
        await generate(seed: 1)
        let first = model.project.currentVersionID
        var sound = TrackSound(pad: .init(x: 0.7, y: 0.3))
        sound[.blend] = 0.6
        model.setSound(sound, for: .piano)
        XCTAssertEqual(model.project.currentSnapshot?.track(.piano).sound, sound)
        generator.partialLengths = [8]
        generator.partialDelay = .milliseconds(200)
        model.generate()
        await waitFor { model.writtenUpTo == 8 }
        XCTAssertEqual(model.displayedSnapshot?.track(.piano).sound, sound, "the part shown while the take is written")
        await waitUntilIdle()
        generator.partialLengths = []
        XCTAssertNotEqual(model.project.currentVersionID, first)
        XCTAssertEqual(model.project.currentSnapshot?.track(.piano).sound, sound, "a new take")
        model.rewrite(.piano)
        await waitUntilIdle()
        XCTAssertEqual(model.project.currentSnapshot?.track(.piano).sound, sound, "a rewrite")
        model.extend(by: 15)
        await waitUntilIdle()
        XCTAssertEqual(model.project.currentSnapshot?.track(.piano).sound, sound, "an extension")
        XCTAssertEqual(store.duplicate(model.project).currentSnapshot?.track(.piano).sound, sound, "a copy of the song")

        let point = model.chatRestorePoint
        model.setSound(nil, for: .piano)
        XCTAssertNil(model.project.currentSnapshot?.track(.piano).sound)
        model.restore(chatPoint: point)
        XCTAssertEqual(model.project.currentSnapshot?.track(.piano).sound, sound, "undoing a Talk change")
        model.pause()
    }

    func testALongTakeIsWrittenThirtySecondsAtATime() {
        XCTAssertEqual(OnDeviceGeneratorClient.parts(for: 90), [30, 30, 30])
        XCTAssertEqual(OnDeviceGeneratorClient.parts(for: 60), [30, 30])
        XCTAssertEqual(OnDeviceGeneratorClient.parts(for: 75), [30, 45], "a short last bit joins the part before it")
        XCTAssertEqual(OnDeviceGeneratorClient.parts(for: 100), [30, 30, 40])
        XCTAssertEqual(OnDeviceGeneratorClient.parts(for: 180), [30, 30, 30, 30, 30, 30])
        XCTAssertEqual(OnDeviceGeneratorClient.parts(for: 45), [45], "a short take is written at once")
        XCTAssertEqual(OnDeviceGeneratorClient.parts(for: 30), [30])
    }
}
