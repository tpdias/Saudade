import XCTest
@testable import LofiBossa

/// Work the app once lost: edits made while an older version plays or while the model writes,
/// the take from before a piano-roll session, and the length picked for the next take.
@MainActor
final class SongSafetyTests: XCTestCase {
    private var folder: URL!
    private var store: ProjectStore!
    private var generator: FakeGeneratorClient!
    private var session: AppSession!
    private var model: ProjectViewModel!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-safety-\(UUID().uuidString)")
        store = ProjectStore(root: folder)
        generator = FakeGeneratorClient()
        session = AppSession(store: store, generator: generator)
        var project = store.create(name: "Safe", style: .bossa)
        project.lengthSeconds = 20
        store.update(project)
        session.open(project)
        session.syncActiveModel()
        model = try XCTUnwrap(session.activeModel)
        await generate(seed: 1)
    }

    override func tearDown() async throws {
        model.teardown()
        model = nil; session = nil   // XCTest keeps this test until the run ends: its engine would play on
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: helpers

    private func waitUntilIdle(file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<400 where model.isGeneratorBusy { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.isGeneratorBusy, "still busy", file: file, line: line)
    }

    private func generate(seed: UInt32) async {
        model.pinSeed(seed)
        model.generate()
        await waitUntilIdle()
    }

    private var versions: [Version] { model.project.versions }
    private func notes(_ track: TrackID) -> [Note] { model.project.currentSnapshot?.track(track).notes ?? [] }
    private func movedUp(_ notes: [Note], _ index: Int = 0) -> [Note] {
        var out = notes; out[index].pitch += 2; return out
    }
    /// Pitches and times: what survives being saved (note ids are made fresh on load).
    private func tune(_ notes: [Note]) -> [String] { notes.map { "\($0.pitch)@\($0.start)" } }
    private func savedVersions() throws -> [Version] {
        let reloaded = ProjectStore(root: folder)
        reloaded.load()
        return try XCTUnwrap(reloaded.projects.first { $0.id == model.project.id }).versions
    }

    // MARK: 1. While an older version plays

    func testNotesCantBeEditedWhileListeningToAnOlderVersion() async {
        await generate(seed: 2)
        let current = versions[1].snapshot
        model.listen(to: versions[0])
        model.openEditor(for: .piano)
        XCTAssertFalse(model.isPianoRollOpen)
        model.updateEditingNotes(movedUp(versions[0].snapshot.track(.piano).notes), for: .piano)
        XCTAssertEqual(versions[1].snapshot, current, "the older version's notes replaced the current ones")
    }

    func testTheMixCantBeChangedWhileListeningToAnOlderVersion() async {
        await generate(seed: 2)
        var mix = model.currentEffects
        mix.warmth = 0.11
        model.setEffects(mix)
        let current = versions[1].snapshot
        model.listen(to: versions[0])
        // What a knob does: one value changed on the mix shown (the older version's).
        var shown = model.currentEffects
        shown.reverb = 0.9
        model.setEffects(shown)
        model.setBackground(BackgroundSound(ambience: .rain, level: 0.4))
        model.setMuted(true, for: .piano)
        model.setVolume(0.1, for: .bass)
        model.setInstrument("Electric Piano", for: .piano)
        model.setLocked(true, for: .drums)
        model.resetEffectsToStyleDefault()
        XCTAssertEqual(versions[1].snapshot, current)
        XCTAssertEqual(versions.count, 2)
    }

    func testListeningWithTheRollOpenKeepsTheEditsAsAVersion() async {
        await generate(seed: 2)
        let before = notes(.piano), edited = movedUp(before)
        model.openEditor(for: .piano)
        model.updateEditingNotes(edited, for: .piano)
        model.listen(to: versions[0])
        XCTAssertFalse(model.isPianoRollOpen)
        XCTAssertEqual(model.listeningVersionID, versions[0].id)
        XCTAssertEqual(versions[1].snapshot.track(.piano).notes, before)
        XCTAssertEqual(notes(.piano), edited)
    }

    // MARK: 2. While the model writes

    func testARewriteKeepsTheMixChangedMeanwhile() async {
        generator.delay = .milliseconds(150)
        model.rewrite(.bass)
        model.setVolume(0.2, for: .piano)
        model.setMuted(true, for: .bass)
        var mix = model.currentEffects
        mix.warmth = 0.11
        model.setEffects(mix)
        await waitUntilIdle()
        XCTAssertEqual(versions.last?.kind, .rewrite(.bass))
        XCTAssertNotEqual(notes(.bass), versions[0].snapshot.track(.bass).notes)
        XCTAssertEqual(model.project.currentSnapshot?.track(.piano).volume, 0.2)
        XCTAssertEqual(model.project.currentSnapshot?.track(.bass).isMuted, true)
        XCTAssertEqual(model.project.currentSnapshot?.effects.warmth, 0.11)
    }

    func testARewriteKeepsAnotherTracksNotesEditedMeanwhile() async {
        let before = notes(.piano), edited = movedUp(before)
        generator.delay = .milliseconds(150)
        model.rewrite(.bass)
        model.openEditor(for: .piano)
        XCTAssertTrue(model.isPianoRollOpen, "only the track being written is blocked")
        model.updateEditingNotes(edited, for: .piano)
        await waitUntilIdle()
        XCTAssertEqual(notes(.piano), edited)
        let written = notes(.bass)
        let again = movedUp(edited, 1)
        model.updateEditingNotes(again, for: .piano)
        model.closeEditor()
        // Every state is a version of its own, and none has the notes from before the session put into it.
        XCTAssertEqual(versions.map(\.kind).dropFirst(), [.noteEdit(.piano), .rewrite(.bass), .noteEdit(.piano)])
        XCTAssertEqual(versions.map { $0.snapshot.track(.piano).notes }, [before, edited, edited, again])
        XCTAssertEqual(notes(.bass), written)
    }

    func testTheTrackBeingWrittenCantBeEdited() async {
        generator.delay = .milliseconds(150)
        let bass = notes(.bass)
        model.rewrite(.bass)
        model.openEditor(for: .bass)
        XCTAssertFalse(model.isPianoRollOpen)
        model.updateEditingNotes(movedUp(bass), for: .bass)
        XCTAssertEqual(notes(.bass), bass)
        await waitUntilIdle()
    }

    func testEveryWriteClosesTheRollAsAVersionFirst() async {
        generator.delay = .milliseconds(100)
        let writes: [(String, () -> Void)] = [
            ("rewrite", { self.model.rewrite(.piano) }), ("extend", { self.model.extend() }), ("generate", { self.model.generate() }),
        ]
        for (name, write) in writes {
            let before = notes(.piano), edited = movedUp(before), count = versions.count
            model.openEditor(for: .piano)
            model.updateEditingNotes(edited, for: .piano)
            write()
            XCTAssertFalse(model.isPianoRollOpen, name)
            XCTAssertEqual(versions.count, count + 1, name)
            XCTAssertEqual(versions[count - 1].snapshot.track(.piano).notes, before, name)
            XCTAssertEqual(versions.last?.snapshot.track(.piano).notes, edited, name)
            await waitUntilIdle()
            let written = notes(.piano)
            XCTAssertNotEqual(written, edited, name)
            model.closeEditor()
            XCTAssertEqual(notes(.piano), written, "\(name): old notes went into the new version")
            XCTAssertEqual(versions.count, count + 2, name)
        }
    }

    func testASectionRewriteKeepsTheMixChangedMeanwhile() async {
        let before = notes(.bass)
        generator.delay = .milliseconds(150)
        model.selectSection(track: .bass, from: 4, to: 8)
        model.rewriteSection()
        model.setVolume(0.2, for: .bass)
        await waitUntilIdle()
        XCTAssertEqual(model.project.currentSnapshot?.track(.bass).volume, 0.2)
        XCTAssertNotEqual(notes(.bass), before)
        XCTAssertEqual(notes(.bass).filter { $0.start < 4 || $0.start >= 8 }, before.filter { $0.start < 4 || $0.start >= 8 })
    }

    func testExtendKeepsTheMixChangedMeanwhile() async {
        generator.delay = .milliseconds(150)
        model.extend()
        model.setVolume(0.2, for: .piano)
        model.setInstrument("Electric Piano", for: .piano)
        model.setLocked(true, for: .drums)
        var mix = model.currentEffects
        mix.warmth = 0.11
        model.setEffects(mix)
        await waitUntilIdle()
        let song = model.project.currentSnapshot
        XCTAssertEqual(song?.lengthSeconds, 50)
        XCTAssertEqual(song?.track(.piano).volume, 0.2)
        XCTAssertEqual(song?.track(.piano).instrument, "Electric Piano")
        XCTAssertEqual(song?.track(.drums).isLocked, true)
        XCTAssertEqual(song?.effects.warmth, 0.11)
    }

    func testNoNotesAreEditedWhileTheWholeSongIsWritten() async {
        generator.delay = .milliseconds(100)
        for write in [{ self.model.extend() }, { self.model.generate() }] {
            write()
            let before = notes(.piano)
            model.openEditor(for: .piano)
            XCTAssertFalse(model.isPianoRollOpen)
            model.updateEditingNotes(movedUp(before), for: .piano)
            XCTAssertEqual(notes(.piano), before)
            XCTAssertNotNil(model.noteEditBlocker(for: .piano))
            await waitUntilIdle()
            XCTAssertNil(model.noteEditBlocker(for: .piano))
        }
    }

    /// Undo during a rewrite can go back to a different take, which the new notes weren't written for.
    func testARewriteLandsInTheTakeItWasWrittenForAfterUndo() async {
        await generate(seed: 2)
        generator.delay = .milliseconds(150)
        model.rewrite(.bass)
        model.setVolume(0.2, for: .piano)
        model.undoVersion()
        await waitUntilIdle()
        XCTAssertEqual(versions.count, 3)
        XCTAssertEqual(model.project.currentSnapshot?.seed, 2)
        XCTAssertEqual(notes(.piano), versions[1].snapshot.track(.piano).notes)
        XCTAssertEqual(model.project.currentSnapshot?.track(.piano).volume, 0.2)
    }

    /// Taking a chat turn back can move to an earlier version while a roll is open on the later one.
    func testUndoingAChatTurnClosesTheRollBeforeChangingVersion() async {
        let point = model.chatRestorePoint
        let first = notes(.piano)
        await generate(seed: 2)
        let second = notes(.piano), edited = movedUp(second)
        model.openEditor(for: .piano)
        model.updateEditingNotes(edited, for: .piano)
        model.restore(chatPoint: point)
        model.closeEditor()
        XCTAssertEqual(notes(.piano), first)
        XCTAssertEqual(versions.map { $0.snapshot.track(.piano).notes }, [first, second, edited])
    }

    // MARK: 3. Leaving with the piano roll open

    /// Edits the piano with the roll left open, leaves with `leave`, and checks what is on disk.
    private func checkBothTakesAreSaved(_ leave: () -> Void, line: UInt = #line) throws {
        let before = notes(.piano), edited = movedUp(before)
        model.openEditor(for: .piano)
        model.updateEditingNotes(edited, for: .piano)
        leave()
        store.flushPendingSaves()
        let saved = try savedVersions().map { tune($0.snapshot.track(.piano).notes) }
        XCTAssertEqual(saved, [tune(before), tune(edited)], line: line)
    }

    func testTeardownKeepsTheTakeFromBeforeTheEdits() throws {
        try checkBothTakesAreSaved { model.teardown() }
    }

    func testGoingBackToTheLibraryKeepsTheTakeFromBeforeTheEdits() throws {
        try checkBothTakesAreSaved { session.selection = .allProjects }
    }

    func testLeavingWhileItPlaysKeepsTheTakeFromBeforeTheEdits() throws {
        model.play()
        try checkBothTakesAreSaved { session.selection = .allProjects }
        XCTAssertTrue(session.backgroundModel === model)
        session.stopBackground()
    }

    func testLeavingWhileAnotherTrackIsWrittenKeepsTheTakeFromBeforeTheEdits() async throws {
        generator.delay = .milliseconds(300)
        model.rewrite(.bass)
        try checkBothTakesAreSaved { session.selection = .allProjects }
        await waitUntilIdle()
    }

    func testQuittingKeepsTheTakeFromBeforeTheEdits() throws {
        try checkBothTakesAreSaved { session.saveEverything() }
    }

    /// iOS saves on every trip to the background: the roll stays open, and nothing is added twice.
    func testTheRollStaysOpenAfterSavingInTheBackground() throws {
        let before = notes(.piano), edited = movedUp(before), again = movedUp(edited, 1)
        model.openEditor(for: .piano)
        model.updateEditingNotes(edited, for: .piano)
        session.saveEverything()
        session.saveEverything()
        XCTAssertTrue(model.isPianoRollOpen)
        XCTAssertTrue(model.canUndoNoteEdit)
        model.updateEditingNotes(again, for: .piano)
        model.closeEditor()
        XCTAssertEqual(versions.map { $0.snapshot.track(.piano).notes }, [before, edited, again])
    }

    // MARK: 4. The length of the next take

    func testOnlyNewTakesAndExtendsChangeTheNextLength() async {
        model.setLength(60)
        model.setMuted(true, for: .piano)
        model.openEditor(for: .piano)
        model.updateEditingNotes(movedUp(notes(.piano)), for: .piano)
        model.closeEditor()
        XCTAssertEqual(model.project.lengthSeconds, 60, "a note edit")
        model.selectSection(track: .bass, from: 4, to: 8)
        model.deleteSection()
        XCTAssertEqual(model.project.lengthSeconds, 60, "a section edit")
        model.rewrite(.bass)
        await waitUntilIdle()
        XCTAssertEqual(model.project.lengthSeconds, 60, "a rewrite")
        model.addTrack(.vibes)
        await waitUntilIdle()
        model.removeTrack(.vibes)
        XCTAssertEqual(model.project.lengthSeconds, 60, "adding and removing a track")
        model.listen(to: versions[0])
        model.restoreListeningVersion()
        XCTAssertEqual(model.project.lengthSeconds, 60, "a restore")
        model.extend()
        await waitUntilIdle()
        XCTAssertEqual(model.project.lengthSeconds, 50, "extending sets it")
        model.setLength(30)
        await generate(seed: 3)
        XCTAssertEqual(model.project.lengthSeconds, 30)
        XCTAssertEqual(model.project.currentSnapshot?.lengthSeconds, 30, "the length picked is the one written")
    }
}
