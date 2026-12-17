import XCTest
@testable import LofiBossa

/// The first-launch tutorial: its ready-made song, opened at Generate with no song written, and
/// the steps after it (the note, Talk).
@MainActor
final class OnboardingTests: XCTestCase {
    private var folder: URL!
    private var store: ProjectStore!
    private var wasDone = false

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-onb-\(UUID().uuidString)")
        store = ProjectStore(root: folder)
        wasDone = Onboarding.isDone
        Onboarding.isDone = false
    }

    override func tearDown() async throws {
        Onboarding.isDone = wasDone
        try? FileManager.default.removeItem(at: folder)
    }

    private func waitUntil(_ condition: () -> Bool, timeout: Double = 4, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<Int(timeout * 50) where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), "timed out", file: file, line: line)
    }

    /// Walks the tutorial to its Generate step.
    private func toGenerate(_ session: AppSession) {
        let onboarding = session.onboarding
        onboarding.startIfFirstLaunch(session)
        XCTAssertEqual(onboarding.step, .welcome)
        onboarding.next()
        XCTAssertEqual(onboarding.step, .newSong)
        XCTAssertFalse(onboarding.locksSettings)
        onboarding.newSongOpened()
        XCTAssertEqual(onboarding.step, .mood)
        XCTAssertTrue(onboarding.locksSettings, "the settings are shown but locked: the song is Rainy study's")
        onboarding.moodPicked()
        XCTAssertEqual(onboarding.step, .generate)
    }

    func testTheTutorialSongIsBundled() throws {
        let song = try XCTUnwrap(DemoSongs.tutorialSong, "Demo/tutorial.json is missing")
        XCTAssertEqual(song.lengthSeconds, 90, accuracy: 0.5)
        XCTAssertEqual(song.style, .lofi)
        XCTAssertEqual(song.tempo, 72)
        XCTAssertEqual(Set(song.trackIDs), [.piano, .guitar, .bass, .drums, .keys])
        XCTAssertTrue(song.tracks.allSatisfy { !$0.notes.isEmpty })
        XCTAssertEqual(song.effects.background.ambience, .rain, "it keeps its own mix and rain")
        XCTAssertNotNil(Onboarding.targetNote(in: song.track(Onboarding.noteTrack).notes), "the note step has a note to point at")
    }

    func testGenerateOpensTheReadyMadeSongWithoutWritingOne() async throws {
        let fake = FakeGeneratorClient()
        fake.currentStatus = .starting   // the model is still loading: nothing waits for it
        let session = AppSession(store: store, generator: fake)
        toGenerate(session)

        session.onboarding.generate(name: "  My first song ")
        XCTAssertEqual(store.active.map(\.name), ["My first song"])
        let song = try XCTUnwrap(session.onboarding.song)
        XCTAssertTrue(session.activeModel === song)
        XCTAssertEqual(song.project.versions.count, 1)
        XCTAssertEqual(song.project.currentSnapshot, DemoSongs.tutorialSong)
        XCTAssertEqual(fake.generateCalls, 0, "the tutorial writes no song")
        XCTAssertEqual(session.onboarding.step, .writing)
        XCTAssertTrue(Onboarding.isDone, "a relaunch from here starts as usual")
        session.onboarding.skip()
        XCTAssertEqual(store.active.count, 1, "skipping keeps the song")
    }

    func testTheWritingStepMovesOnByItself() async {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        toGenerate(session)
        session.onboarding.generate(name: "Rainy Study")
        await waitUntil({ session.onboarding.step == .note }, timeout: Onboarding.writingSeconds + 3)
        session.onboarding.skip()
    }

    func testTheNoteStepOpensThePianoRollOnALoopAroundTheNote() throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        toGenerate(session)
        session.onboarding.generate(name: "Rainy Study")
        session.onboarding.next()   // past the writing step
        XCTAssertEqual(session.onboarding.step, .note)
        let song = try XCTUnwrap(session.onboarding.song)
        let snapshot = try XCTUnwrap(song.project.currentSnapshot)
        let note = try XCTUnwrap(snapshot.track(.piano).notes.first { $0.id == session.onboarding.targetNote })
        XCTAssertTrue(Onboarding.noteWindow.contains(note.start))
        XCTAssertTrue(song.isPianoRollOpen)
        XCTAssertEqual(song.editingTrack, .piano)
        XCTAssertEqual(song.tutorialNoteID, note.id)
        let loop = try XCTUnwrap(song.loopRange)
        XCTAssertTrue(loop.contains(note.start), "the loop plays the note back")

        // A finished edit moves on (after the loop has played it back); Next does it at once.
        XCTAssertNotNil(song.onNoteEdit)
        var notes = snapshot.track(.piano).notes
        let i = try XCTUnwrap(notes.firstIndex { $0.id == note.id })
        notes[i].pitch += 2
        song.updateEditingNotes(notes, for: .piano)
        XCTAssertNil(song.onNoteEdit, "the edit was noticed")
        session.onboarding.next()
        XCTAssertEqual(session.onboarding.step, .talk)
        XCTAssertFalse(song.isPianoRollOpen)
        XCTAssertEqual(song.project.versions.count, 2, "the edit is kept as a version")
        XCTAssertNil(song.loopRange)
        XCTAssertEqual(song.inspectorTab, .talk)
        session.onboarding.next()
        XCTAssertEqual(session.onboarding.step, .done)
        session.onboarding.next()
        XCTAssertNil(session.onboarding.step)
    }

    func testALibraryWithSongsGetsNoTutorial() {
        store.create(name: "Old song")
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        session.onboarding.startIfFirstLaunch(session)
        XCTAssertNil(session.onboarding.step)
    }

    func testSkipBeforeGenerateLeavesNothingBehind() {
        let fake = FakeGeneratorClient()
        let session = AppSession(store: store, generator: fake)
        toGenerate(session)
        session.onboarding.skip()
        XCTAssertNil(session.onboarding.step)
        XCTAssertNil(session.onboarding.song)
        XCTAssertTrue(store.active.isEmpty)
        XCTAssertTrue(Onboarding.isDone)
        XCTAssertEqual(fake.generateCalls, 0)
    }

    func testPictureConsentIsRemembered() {
        let was = PictureConsent.isGiven
        defer { PictureConsent.isGiven = was }
        PictureConsent.isGiven = false
        XCTAssertFalse(PictureConsent.isGiven)
        PictureConsent.isGiven = true
        XCTAssertTrue(UserDefaults.standard.bool(forKey: PictureConsent.key))
        // Replaying the tutorial doesn't ask again.
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        session.onboarding.replay(session)
        session.onboarding.skip()
        XCTAssertTrue(PictureConsent.isGiven)
    }

    func testInsertIsOncePerProject() {
        let p = Project(name: "Kept")
        store.insert(p)
        store.insert(p)
        XCTAssertEqual(store.projects.count, 1)
    }
}
