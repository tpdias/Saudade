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

    /// Moves the note step's note up a tone, as a drag does.
    private func moveTheNote(_ session: AppSession) throws {
        let song = try XCTUnwrap(session.onboarding.song)
        var notes = try XCTUnwrap(song.project.currentSnapshot).track(.piano).notes
        let i = try XCTUnwrap(notes.firstIndex { $0.id == session.onboarding.targetNote })
        notes[i].pitch += 2
        song.updateEditingNotes(notes, for: .piano)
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
        XCTAssertEqual(song.selectedNoteIDs, [note.id], "selected, so the first drag moves it (iPhone)")
        let loop = try XCTUnwrap(song.loopRange)
        XCTAssertTrue(loop.contains(note.start), "the loop plays the note back")

        // Next waits for the drag; a finished edit turns it on (no moving on by itself: the loop
        // keeps playing the change).
        session.onboarding.next()
        XCTAssertEqual(session.onboarding.step, .note, "Next waits for the note to be moved")
        XCTAssertFalse(session.onboarding.noteMoved)
        XCTAssertNotNil(song.onNoteEdit)
        var notes = snapshot.track(.piano).notes
        let i = try XCTUnwrap(notes.firstIndex { $0.id == note.id })
        notes[i].pitch += 2
        song.updateEditingNotes(notes, for: .piano)
        XCTAssertNil(song.onNoteEdit, "the edit was noticed")
        XCTAssertTrue(session.onboarding.noteMoved)
        XCTAssertEqual(session.onboarding.step, .note, "no auto-advance after the drag")
        session.onboarding.next()
        XCTAssertEqual(session.onboarding.step, .talk)
        XCTAssertFalse(song.isPianoRollOpen)
        XCTAssertEqual(song.project.versions.count, 2, "the edit is kept as a version")
        XCTAssertNil(song.loopRange)
        XCTAssertEqual(song.inspectorTab, .talk)
        XCTAssertTrue(song.opensTalk, "Talk is brought into view (iPad inspector, iPhone sheet)")
        session.onboarding.next()
        XCTAssertEqual(session.onboarding.step, .talk, "Next waits for a Talk change")
        session.onboarding.skip()
        XCTAssertNil(session.onboarding.step, "Skip always works")
    }

    /// A step the user *does* (moving the note, hearing a Talk change) is celebrated once; a step
    /// that's only a button press (Start, Next, Generate) never is.
    func testOnlyTheStepsTheUserDoesAreCelebrated() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        toGenerate(session)
        onboarding.generate(name: "Rainy Study")
        onboarding.next()   // past the writing step
        XCTAssertEqual(onboarding.step, .note)
        XCTAssertEqual(onboarding.celebrationCount, 0, "Start, Next and Generate are only buttons")
        XCTAssertNil(onboarding.celebration)

        let song = try XCTUnwrap(onboarding.song)
        song.chat = SongChat(model: song, responder: nil)   // keywords: no Apple Intelligence in a test
        var notes = try XCTUnwrap(song.project.currentSnapshot).track(.piano).notes
        let i = try XCTUnwrap(notes.firstIndex { $0.id == onboarding.targetNote })
        notes[i].pitch += 2
        song.updateEditingNotes(notes, for: .piano)
        XCTAssertEqual(onboarding.celebration?.kind, .note, "moving the note is celebrated")
        XCTAssertEqual(onboarding.celebrationCount, 1)
        notes[i].pitch += 1
        song.updateEditingNotes(notes, for: .piano)
        XCTAssertEqual(onboarding.celebrationCount, 1, "once per step")

        onboarding.next()
        XCTAssertEqual(onboarding.step, .talk)
        await song.chat.send("Softer drums")
        await waitUntil({ onboarding.celebration?.kind == .talk })
        XCTAssertEqual(onboarding.celebrationCount, 2, "hearing the Talk change is celebrated")
        XCTAssertTrue(onboarding.talkHeard)
        try? await Task.sleep(for: .seconds(1))
        XCTAssertEqual(onboarding.step, .talk, "no auto-advance: the user presses Next")
        onboarding.next()
        XCTAssertEqual(onboarding.step, .done)
        onboarding.next()
        XCTAssertNil(onboarding.step)
        XCTAssertEqual(onboarding.celebrationCount, 2, "Done is only a button")
    }

    /// The Talk callout steps aside the moment a message is added, not on the next poll, so it
    /// never lands on the new message.
    func testTheTalkCalloutStepsAsideAsSoonAsAMessageIsSent() throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        toGenerate(session)
        onboarding.generate(name: "Rainy Study")
        onboarding.next()   // past the writing step
        try moveTheNote(session)
        onboarding.next()   // past the note step
        XCTAssertEqual(onboarding.step, .talk)
        XCTAssertFalse(onboarding.talkSent)
        let song = try XCTUnwrap(onboarding.song)
        let added = try XCTUnwrap(song.chat.onTurnAdded)
        added()
        XCTAssertTrue(onboarding.talkSent)
        onboarding.skip()
        XCTAssertNil(song.chat.onTurnAdded, "the hook goes with the tutorial")
    }

    /// Next on the Talk step turns on once any reply is in (one the reader didn't understand,
    /// or one that failed), so nobody is stuck.
    func testAnyTalkReplyTurnsNextOn() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        toGenerate(session)
        onboarding.generate(name: "Rainy Study")
        onboarding.next()   // past the writing step
        try moveTheNote(session)
        onboarding.next()
        XCTAssertEqual(onboarding.step, .talk)
        let song = try XCTUnwrap(onboarding.song)
        song.chat = SongChat(model: song, responder: nil)
        await song.chat.send("zzz qqq")   // nothing the keyword reader knows
        await waitUntil({ onboarding.talkHeard })
        onboarding.next()
        XCTAssertEqual(onboarding.step, .done)
        onboarding.skip()
    }

    /// Only a new pitch on the highlighted note is the step done: not its length, not another note.
    func testTheNoteStepNeedsTheHighlightedNotesPitchToChange() throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        toGenerate(session)
        onboarding.generate(name: "Rainy Study")
        onboarding.next()
        let song = try XCTUnwrap(onboarding.song)
        func notes() throws -> [Note] { try XCTUnwrap(song.project.currentSnapshot).track(.piano).notes }
        func edit(_ change: (inout [Note], Int) -> Void) throws {
            var n = try notes()
            change(&n, try XCTUnwrap(n.firstIndex { $0.id == onboarding.targetNote }))
            song.updateEditingNotes(n, for: .piano)
        }
        try edit { $0[$1].duration += 0.5 }
        XCTAssertFalse(onboarding.noteMoved, "a resize")
        try edit { $0[$1 == 0 ? 1 : 0].pitch += 1 }
        XCTAssertFalse(onboarding.noteMoved, "another note")
        try edit { $0.remove(at: $1) }
        XCTAssertFalse(onboarding.noteMoved)
        XCTAssertTrue(try notes().contains { $0.id == onboarding.targetNote }, "deleted, it comes back")
        XCTAssertEqual(onboarding.celebrationCount, 0)
        try edit { $0[$1].pitch += 1 }
        XCTAssertTrue(onboarding.noteMoved)
        XCTAssertEqual(onboarding.celebrationCount, 1)
        onboarding.skip()
    }

    func testTheWholeHighlightIsTheNotes() {
        let note = CGRect(x: 100, y: 50, width: 12, height: 20)
        XCTAssertTrue(TutorialHighlight.contains(CGPoint(x: 111, y: 60), noteRect: note), "its right end, where a drag resizes")
        XCTAssertTrue(TutorialHighlight.contains(CGPoint(x: 121, y: 60), noteRect: note), "the ring around it")
        XCTAssertFalse(TutorialHighlight.contains(CGPoint(x: 123, y: 60), noteRect: note))
    }

    /// The done card promises Generate New Take only once the model can write: a cold first
    /// launch is still loading it when the tutorial ends.
    func testTheDoneCardFollowsTheModel() {
        typealias R = Onboarding.ModelReadiness
        XCTAssertEqual(R(.ready), .ready)
        XCTAssertEqual(R(.starting), .loading)
        XCTAssertEqual(R(.loadingModel), .loading)
        XCTAssertEqual(R(.offline(reason: "no model")), .unavailable)
        XCTAssertEqual(R(nil), .unavailable)
    }

    func testTheChimeIsTheSongsHomeChord() {
        XCTAssertEqual(CelebrationChime.pitches(key: "A minor"), [69, 72, 76, 81])   // A C E A
        XCTAssertEqual(CelebrationChime.pitches(key: "C major"), [72, 76, 79, 84])   // C E G C
        XCTAssertEqual(CelebrationChime.pitches(key: "F# major"), [66, 70, 73, 78])
        XCTAssertEqual(CelebrationChime.pitches(key: nil), [72, 76, 79, 84], "no key: C major")
        XCTAssertEqual(CelebrationChime.gap(bpm: 96), 60 / 96 / 8, accuracy: 0.001)
        XCTAssertEqual(CelebrationChime.gap(bpm: 72), 0.08, "a quick run, never a melody")
        XCTAssertEqual(CelebrationChime.gap(bpm: 200), 0.05, "never a blur")
        // The "da": the home chord an octave up, its top a third above the run's last note.
        XCTAssertEqual(CelebrationChime.chord(key: "A minor"), [81, 84, 88])   // A C E
        XCTAssertEqual(CelebrationChime.chord(key: "C major"), [84, 88, 91])   // C E G
        for key in ["A minor", "C major", "F# major", "Bb minor"] {
            let (root, minor) = CelebrationChime.parse(key)
            let inChord = Set([0, minor ? 3 : 4, 7].map { ($0 + root) % 12 })
            for p in CelebrationChime.pitches(key: key) + CelebrationChime.chord(key: key) {
                XCTAssertTrue(inChord.contains(p % 12), "\(p) is in \(key)'s home chord")
            }
        }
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
