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
