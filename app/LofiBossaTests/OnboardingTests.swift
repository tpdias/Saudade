import SwiftUI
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
        XCTAssertEqual(song.track(.keys).sound?.readyMade(for: .keys)?.name, "Glow", "one instrument is shaped, to find in the Mixer")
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

    /// Walks the tutorial to its Talk step; `reply` answers every message (nil: keywords).
    private func toTalk(_ session: AppSession, reply: ChatReply? = nil) throws -> ProjectViewModel {
        toGenerate(session)
        session.onboarding.generate(name: "Rainy Study")
        session.onboarding.next()   // past the writing step
        let song = try XCTUnwrap(session.onboarding.song)
        song.chat = SongChat(model: song, responder: reply.map(CannedResponder.init), modelReady: { true })
        try moveTheNote(session)
        session.onboarding.next()
        XCTAssertEqual(session.onboarding.step, .talk)
        return song
    }

    /// A reply that changed nothing turns Next on without a "well done"; a later one that did
    /// change something is still celebrated.
    func testOnlyATalkReplyThatChangedTheSongIsCelebrated() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        let song = try toTalk(session)
        let before = onboarding.celebrationCount
        await song.chat.send("zzz qqq")
        await waitUntil({ onboarding.talkHeard })
        XCTAssertEqual(onboarding.talkResult, .nothing)
        XCTAssertEqual(onboarding.celebrationCount, before, "nothing changed: no confetti")

        await song.chat.send("Softer drums")
        await waitUntil({ onboarding.talkResult == .changed(.now) })
        XCTAssertEqual(onboarding.celebrationCount, before + 1)
        XCTAssertEqual(onboarding.celebration?.kind, .talk)
        try? await Task.sleep(for: .seconds(0.7))
        XCTAssertEqual(onboarding.celebrationCount, before + 1, "once per change")
        XCTAssertEqual(onboarding.step, .talk, "no auto-advance")
        onboarding.skip()
    }

    func testAChangeWaitingForATapIsCelebratedOnceMade() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        let song = try toTalk(session, reply: ChatReply(reply: "", changes: [ChatChange(action: .removeTrack, track: .keys)]))
        let before = onboarding.celebrationCount
        await song.chat.send("hmm")
        await waitUntil({ onboarding.talkHeard })
        XCTAssertEqual(onboarding.talkResult, .waiting)
        XCTAssertEqual(onboarding.celebrationCount, before)
        song.chat.confirm(try XCTUnwrap(song.chat.turns.last?.id))
        await waitUntil({ onboarding.talkResult == .changed(.now) })
        XCTAssertEqual(onboarding.celebrationCount, before + 1)
        onboarding.skip()
    }

    func testATalkQuestionIsNotAChange() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        let song = try toTalk(session, reply: ChatReply(reply: "", changes: [], question: "Which track?", choices: ["Drums"]))
        let before = onboarding.celebrationCount
        await song.chat.send("hmm")
        await waitUntil({ onboarding.talkHeard })
        XCTAssertEqual(onboarding.talkResult, .waiting)
        XCTAssertEqual(onboarding.celebrationCount, before)
        onboarding.next()
        XCTAssertEqual(onboarding.step, .done, "Next is on")
        onboarding.skip()
    }

    /// A song setting is saved now and heard in the next take: the step must not say it is heard.
    func testWhenATalkChangeIsHeard() {
        func result(_ applied: [AppliedChange], _ state: SongChat.Turn.State = .answered) -> TalkResult? {
            var turn = SongChat.Turn(message: "x")
            turn.state = state
            turn.outcome.applied = applied
            return TalkResult(turn)
        }
        let mix = AppliedChange(action: .volume, kind: .mix, label: "Drums volume", before: "75", after: "60")
        let tempo = AppliedChange(action: .tempo, kind: .setting, label: "Tempo", before: "72 BPM", after: "80 BPM")
        let rewrite = AppliedChange(action: .rewrite, kind: .writing, track: .bass, label: "Rewriting bass", after: "Writing")
        let atTheEnd = AppliedChange(action: .wobble, kind: .mix, label: "Wobble", before: "0", after: "0")
        let skipped = AppliedChange(action: .volume, kind: .skipped, label: "Volume", after: "Say which track")
        XCTAssertNil(result([], .thinking))
        XCTAssertEqual(result([], .failed("no")), .nothing)
        XCTAssertEqual(result([tempo, mix]), .changed(.now))
        XCTAssertEqual(result([tempo]), .changed(.nextTake))
        XCTAssertEqual(result([rewrite]), .changed(.whenWritten))
        XCTAssertEqual(result([atTheEnd]), .nothing, "0 to 0 is no change")
        XCTAssertEqual(result([skipped]), .nothing)
        var undo = SongChat.Turn(message: "undo")
        undo.state = .answered
        XCTAssertEqual(TalkResult(undo), .nothing, "nothing to take back")
        undo.tookBack = true
        XCTAssertEqual(TalkResult(undo), .changed(.now))
    }

    func testTheTalkStepOffersNoRewrite() throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let song = try toTalk(session)
        XCTAssertFalse(song.chat.starterSuggestions.contains(L("Rewrite the bass")))
        XCTAssertTrue(song.chat.starterSuggestions.contains(L("Softer drums")))
        session.onboarding.skip()
        XCTAssertTrue(song.chat.starterSuggestions.contains(L("Rewrite the bass")), "back after the tutorial")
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

    /// The tutorial never leaves the screen while it runs: with nothing to point at, a card asks
    /// for what's missing.
    func testACardStandsInWhenTheTargetIsGone() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        toGenerate(session)
        onboarding.generate(name: "Rainy Study")
        onboarding.next()
        XCTAssertNil(onboarding.standIn(targetOnScreen: false), "the note step keeps its own words")
        XCTAssertNil(onboarding.standIn(targetOnScreen: true))
        try moveTheNote(session)
        XCTAssertNil(onboarding.standIn(targetOnScreen: false), "done: Next is all that's left")
        onboarding.next()

        onboarding.layout = .compact
        XCTAssertTrue(onboarding.talkIsElsewhere, "the sheet is on its way")
        XCTAssertNil(onboarding.standIn(targetOnScreen: false))
        onboarding.talkSheetChanged(isOpen: true)
        XCTAssertTrue(onboarding.talkIsElsewhere)
        XCTAssertNil(onboarding.standIn(targetOnScreen: false), "the sheet draws the step")
        onboarding.talkSheetChanged(isOpen: false)
        XCTAssertEqual(onboarding.standIn(targetOnScreen: false), .openTalk, "swiped away")
        let song = try XCTUnwrap(onboarding.song)
        song.opensTalk = false
        onboarding.openTalk()
        XCTAssertTrue(song.opensTalk)
        XCTAssertNil(onboarding.standIn(targetOnScreen: false))
        await waitUntil({ onboarding.standIn(targetOnScreen: false) == .openTalk })   // it never opened
        onboarding.skip()
        XCTAssertNil(onboarding.step)
    }

    func testReplayRestartsATutorialStillRunning() throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let song = try toTalk(session)
        session.onboarding.replay(session)
        XCTAssertEqual(session.onboarding.step, .welcome)
        XCTAssertNil(session.onboarding.song)
        XCTAssertFalse(session.onboarding.talkHeard)
        XCTAssertNil(song.chat.onTurnAdded)
        XCTAssertNil(song.tutorialNoteID)
        session.onboarding.skip()
    }

    func testShortcutsWaitForTheTutorial() {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        XCTAssertTrue(onboarding.allowsNewProject && onboarding.allowsWriting)
        onboarding.startIfFirstLaunch(session)
        XCTAssertFalse(onboarding.allowsNewProject || onboarding.allowsWriting)
        onboarding.next()
        XCTAssertTrue(onboarding.allowsNewProject, "what the New Song step asks for")
        XCTAssertFalse(onboarding.allowsWriting)
        onboarding.newSongOpened()
        XCTAssertFalse(onboarding.allowsNewProject)
        onboarding.skip()
        XCTAssertTrue(onboarding.allowsNewProject && onboarding.allowsWriting)
    }

    func testEscAndVoiceOverAreLeftToTheAppWhereTheStepIsDoneInIt() {
        for step in Onboarding.Step.allCases {
            XCTAssertEqual(step.escSkips, step != .note && step != .talk)
        }
        XCTAssertFalse(Onboarding.Step.note.calloutIsModal)
        XCTAssertFalse(Onboarding.Step.talk.calloutIsModal)
        XCTAssertTrue(Onboarding.Step.newSong.calloutIsModal)
    }

    /// Deleted at the end of a gesture, the note comes back once, and the player gets the song
    /// with it: the callback runs after the gesture's own load, and the put-back loads again.
    func testADeletedTutorialNoteComesBackOnceInThePlayerToo() throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        toGenerate(session)
        onboarding.generate(name: "Rainy Study")
        onboarding.next()
        let song = try XCTUnwrap(onboarding.song)
        let before = try XCTUnwrap(song.project.currentSnapshot).track(.piano).notes
        let noticed = try XCTUnwrap(song.onNoteEdit)
        var calls = 0
        song.onNoteEdit = { calls += 1; noticed() }
        let loads = song.audioLoadCount
        song.beginNoteGesture()
        song.updateEditingNotes(before.filter { $0.id != onboarding.targetNote }, for: .piano)
        XCTAssertEqual(calls, 0, "not in the middle of the gesture")
        song.endNoteGesture()
        XCTAssertEqual(calls, 2, "the deletion, then the put-back: no loop")
        XCTAssertEqual(song.audioLoadCount, loads + 2, "the last load has the note again")
        let after = try XCTUnwrap(song.project.currentSnapshot).track(.piano).notes
        XCTAssertEqual(Set(after.map(\.id)), Set(before.map(\.id)))
        XCTAssertFalse(onboarding.noteMoved)
        XCTAssertNotNil(song.onNoteEdit, "still waiting for the move")

        // A drag made of many steps is noticed once, at its end.
        song.beginNoteGesture()
        for semitones in 1...3 {
            var notes = after
            notes[try XCTUnwrap(notes.firstIndex { $0.id == onboarding.targetNote })].pitch += semitones
            song.updateEditingNotes(notes, for: .piano)
        }
        XCTAssertFalse(onboarding.noteMoved)
        song.endNoteGesture()
        XCTAssertTrue(onboarding.noteMoved)
        XCTAssertEqual(onboarding.celebrationCount, 1)
        onboarding.skip()
    }

    /// Stepping back and forward through a deletion (Undo, Redo) never leaves the step without its note.
    func testUndoAndRedoKeepTheTutorialsNote() throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        toGenerate(session)
        onboarding.generate(name: "Rainy Study")
        onboarding.next()
        let song = try XCTUnwrap(onboarding.song)
        func hasNote() throws -> Bool {
            try XCTUnwrap(song.project.currentSnapshot).track(.piano).notes.contains { $0.id == onboarding.targetNote }
        }
        song.updateEditingNotes([], for: .piano)   // Select All, Delete
        XCTAssertTrue(try hasNote(), "put back")
        var steps = 0
        while song.canUndoNoteEdit, steps < 10 { song.undoNoteEdit(); steps += 1; XCTAssertTrue(try hasNote(), "undo \(steps)") }
        XCTAssertEqual(steps, 2)
        steps = 0
        while song.canRedoNoteEdit, steps < 10 { song.redoNoteEdit(); steps += 1; XCTAssertTrue(try hasNote(), "redo \(steps)") }
        XCTAssertEqual(steps, 2)
        XCTAssertFalse(onboarding.noteMoved)
        onboarding.skip()
    }

    func testNoShortcutWritesMusicUnderTheTutorial() async throws {
        let fake = FakeGeneratorClient()
        let session = AppSession(store: store, generator: fake)
        let song = try toTalk(session)
        song.selectedTrack = .bass
        for command in AppSession.WritingCommand.allCases {
            session.write(command)
            XCTAssertFalse(song.isGeneratorBusy, "\(command)")
        }
        session.onboarding.skip()
        session.write(.rewriteTrack)
        XCTAssertTrue(song.isGeneratorBusy, "back after the tutorial")
        await waitUntil({ !song.isGeneratorBusy })
        XCTAssertEqual(fake.rewriteCalls.map(\.track), [.bass])
        session.write(.extend)
        await waitUntil({ !song.isGeneratorBusy })
        XCTAssertEqual(fake.extendCalls.count, 1)
        XCTAssertEqual(fake.generateCalls, 0)
    }

    /// Not Now is an answer, not a failure.
    func testNotNowIsNotAFailure() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        let song = try toTalk(session, reply: ChatReply(reply: "", changes: [ChatChange(action: .removeTrack, track: .keys)]))
        let before = onboarding.celebrationCount
        await song.chat.send("hmm")
        await waitUntil({ onboarding.talkResult == .waiting })
        song.chat.notNow(try XCTUnwrap(song.chat.turns.last?.id))
        await waitUntil({ onboarding.talkResult == .declined })
        XCTAssertEqual(onboarding.celebrationCount, before)
        onboarding.next()
        XCTAssertEqual(onboarding.step, .done, "Next is on")
        onboarding.skip()
    }

    /// Skip is there at every moment of the Talk step: in Talk while a reply is read, and
    /// floating while Talk isn't in view.
    func testSkipIsThereWhileAReplyIsRead() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        let song = try toTalk(session)
        XCTAssertFalse(onboarding.talkIsReading)
        XCTAssertTrue(onboarding.floatsSkip(talkOnScreen: false, inSheet: false), "Talk is still opening")
        song.chat.onTurnAdded?()   // a message went out
        XCTAssertTrue(onboarding.talkIsReading, "Talk draws its own Skip")
        XCTAssertFalse(onboarding.floatsSkip(talkOnScreen: true, inSheet: false), "not two")
        XCTAssertTrue(onboarding.floatsSkip(talkOnScreen: false, inSheet: false), "Talk was closed meanwhile")
        onboarding.talkSheetChanged(isOpen: true)
        XCTAssertFalse(onboarding.floatsSkip(talkOnScreen: false, inSheet: false), "the sheet has it")
        XCTAssertFalse(onboarding.floatsSkip(talkOnScreen: true, inSheet: true))
        onboarding.skip()
        XCTAssertNil(onboarding.step)
        XCTAssertFalse(onboarding.talkIsReading)
        XCTAssertFalse(onboarding.floatsSkip(talkOnScreen: false, inSheet: false))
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

    // MARK: The last card

    /// Walks the tutorial to its last card.
    private func toDone(_ session: AppSession) async throws -> ProjectViewModel {
        let song = try toTalk(session)
        await song.chat.send("Softer drums")
        await waitUntil({ session.onboarding.talkHeard })
        session.onboarding.next()
        XCTAssertEqual(session.onboarding.step, .done)
        return song
    }

    /// Words that take `seconds` to read.
    private struct SlowReader: SongIdeaInterpreting {
        var seconds = 0.3
        func idea(temperature: Double) async throws -> SongIdea {
            try await Task.sleep(for: .seconds(seconds))
            return SongIdea()
        }
    }

    /// On the last card, with words typed and no Apple Intelligence (so what is read is always the same).
    private func toOwnSong(_ fake: FakeGeneratorClient, words: String = "a rainy night drive") async throws
        -> (session: AppSession, first: ProjectViewModel) {
        let session = AppSession(store: store, generator: fake)
        let first = try await toDone(session)
        session.onboarding.inspire.offlineOnly = true
        session.onboarding.inspire.text = words
        first.play()
        return (session, first)
    }

    func testTheirOwnSongIsWrittenFromTheirWords() async throws {
        let fake = FakeGeneratorClient()
        fake.partialLengths = [30]
        fake.partialDelay = .milliseconds(300)
        fake.delay = .milliseconds(300)
        let (session, first) = try await toOwnSong(fake)
        let celebrated = session.onboarding.celebrationCount
        session.onboarding.writeOwnSong()
        session.onboarding.writeOwnSong()   // a double click
        await waitUntil({ session.activeModel !== first && session.activeModel != nil })
        let own = try XCTUnwrap(session.activeModel)
        XCTAssertNil(session.onboarding.step, "the tutorial is over: the app is theirs")
        XCTAssertTrue(Onboarding.isDone)
        XCTAssertTrue(first.isPlaying, "the first song plays on while the new one is written")
        XCTAssertTrue(session.backgroundModel === first)
        XCTAssertTrue(first.startsOver(), "and starts over if it ends before that")
        XCTAssertEqual(own.project.lengthSeconds, Onboarding.ownSongSeconds)

        await waitUntil({ own.writingTake != nil })
        XCTAssertTrue(own.isPlaying, "it plays from its first part")
        XCTAssertFalse(first.isPlaying, "one thing plays at a time")
        XCTAssertEqual(session.onboarding.celebrationCount, celebrated + 1)
        XCTAssertEqual(session.onboarding.celebration?.kind, .ownSong)
        await waitUntil({ !own.isGeneratorBusy })
        XCTAssertEqual(own.project.versions.count, 1)
        XCTAssertEqual(fake.generateCalls, 1)
        XCTAssertEqual(session.onboarding.celebrationCount, celebrated + 1, "once")
        XCTAssertEqual(store.active.count, 2, "both songs are kept")
        own.pause()
    }

    func testAReadyMadeIdeaIsWrittenAtOnce() async throws {
        XCTAssertEqual(Onboarding.ideas.count, 3)
        let fake = FakeGeneratorClient()   // no parts: a take that comes whole plays by itself too
        let (session, first) = try await toOwnSong(fake, words: "")
        let idea = Onboarding.ideas[1]
        session.onboarding.writeOwnSong(from: idea)
        await waitUntil({ session.onboarding.celebration?.kind == .ownSong })
        let own = try XCTUnwrap(session.activeModel)
        XCTAssertFalse(own === first)
        XCTAssertEqual(own.project.name, idea.name)
        XCTAssertEqual(own.project.style, idea.style)
        XCTAssertTrue(own.isPlaying)
        own.pause()
    }

    // MARK: The last card, when things go wrong

    func testAnIdeaWaitsForASlowModel() async throws {
        let fake = FakeGeneratorClient()
        fake.currentStatus = .starting
        let (session, first) = try await toOwnSong(fake)
        XCTAssertTrue(session.onboarding.canWriteOwnSong)
        session.onboarding.writeOwnSong()
        await waitUntil({ session.onboarding.ownSong == .waitingForModel })
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(store.active.count, 1, "no empty song while the model loads")
        XCTAssertEqual(session.onboarding.step, .done)
        XCTAssertTrue(first.isPlaying)
        fake.currentStatus = .ready
        await waitUntil({ session.onboarding.celebration?.kind == .ownSong })
        XCTAssertEqual(fake.generateCalls, 1)
        session.activeModel?.pause()
    }

    func testAModelThatCantLoadLeavesTheRadio() async throws {
        let fake = FakeGeneratorClient()
        fake.currentStatus = .starting
        let (session, first) = try await toOwnSong(fake)
        session.onboarding.writeOwnSong()
        await waitUntil({ session.onboarding.ownSong == .waitingForModel })
        fake.currentStatus = .offline(reason: "couldn't load")
        await waitUntil({ session.onboarding.ownSong == .idle })
        XCTAssertEqual(session.onboarding.step, .done, "the card stays, with the Radio")
        XCTAssertFalse(session.onboarding.canWriteOwnSong)
        XCTAssertEqual(store.active.count, 1)
        XCTAssertTrue(first.isPlaying)
        session.onboarding.skip()
        first.pause()
    }

    func testWithoutTheModelNoSongIsAskedFor() async throws {
        let fake = FakeGeneratorClient()
        fake.currentStatus = .offline(reason: "no model")
        let (session, first) = try await toOwnSong(fake)
        XCTAssertFalse(session.onboarding.canWriteOwnSong)
        session.onboarding.writeOwnSong()
        session.onboarding.writeOwnSong(from: Onboarding.ideas[0])
        XCTAssertEqual(session.onboarding.ownSong, .idle)
        XCTAssertEqual(session.onboarding.step, .done, "not offered: nothing happens")
        session.onboarding.skip()
        first.pause()
    }

    func testASongThatFailsKeepsTheMusicAndTriesAgain() async throws {
        let fake = FakeGeneratorClient()
        fake.failure = FakeGeneratorClient.Failure()
        let (session, first) = try await toOwnSong(fake)
        session.onboarding.writeOwnSong()
        await waitUntil({ session.activeModel?.hasFailed == true })
        let own = try XCTUnwrap(session.activeModel)
        XCTAssertFalse(own === first)
        XCTAssertTrue(first.isPlaying, "a failure isn't met with silence")
        XCTAssertFalse(first.startsOver(), "but it ends as usual now")
        XCTAssertNotEqual(session.onboarding.celebration?.kind, .ownSong)
        fake.failure = nil
        own.retry()
        await waitUntil({ session.onboarding.celebration?.kind == .ownSong })
        XCTAssertTrue(own.isPlaying)
        own.pause()
    }

    func testASongThatFailsPartWaySaysSo() async throws {
        let fake = FakeGeneratorClient()
        fake.partialLengths = [30]
        fake.partialDelay = .milliseconds(200)
        fake.failsAfterParts = true
        let (session, _) = try await toOwnSong(fake)
        session.onboarding.writeOwnSong()
        await waitUntil({ session.activeModel?.hasFailed == true })
        let own = try XCTUnwrap(session.activeModel)
        XCTAssertNil(own.writingTake)
        XCTAssertFalse(own.isPlaying)
        XCTAssertTrue(own.project.versions.isEmpty, "half a song isn't kept as a take")
        fake.failsAfterParts = false
        own.retry()
        await waitUntil({ !own.isGeneratorBusy && !own.project.versions.isEmpty })
        own.pause()
    }

    func testOddWordsNeverMakeASongOrBlockTheCard() async throws {
        let (session, first) = try await toOwnSong(FakeGeneratorClient(), words: "")
        let onboarding = session.onboarding
        for empty in ["", "   \n "] {
            onboarding.inspire.text = empty
            onboarding.writeOwnSong()
            XCTAssertEqual(onboarding.ownSong, .idle, "nothing to read")
        }
        for nonsense in ["zzz qqq", "🙃🙃🙃", "12345 ///"] {
            onboarding.inspire.text = nonsense
            onboarding.writeOwnSong()
            await waitUntil({ onboarding.ownSong == .idle })
            guard case .failed = onboarding.inspire.state else { return XCTFail("\(nonsense): the card should say so") }
            XCTAssertEqual(onboarding.step, .done)
        }
        XCTAssertFalse(onboarding.inspire.setPicture(Data("not a picture".utf8)))
        XCTAssertFalse(onboarding.inspire.hasPicture)
        XCTAssertEqual(store.active.count, 1)
        // The ready-made ideas still work after that.
        onboarding.writeOwnSong(from: Onboarding.ideas[0])
        await waitUntil({ session.activeModel !== first })
        session.activeModel?.pause()
    }

    func testAVeryLongDescriptionIsReadQuickly() async throws {
        let words = "a rainy night " + String(repeating: "and then some more words about it ", count: 30_000)
        let (session, first) = try await toOwnSong(FakeGeneratorClient(), words: words)
        let start = Date()
        session.onboarding.writeOwnSong()
        await waitUntil({ session.activeModel !== first })
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
        XCTAssertLessThan(session.activeModel?.project.name.count ?? 0, 80)
        session.activeModel?.pause()
    }

    func testCancelAndDoneWhileReadingMakeNoSong() async throws {
        let (session, first) = try await toOwnSong(FakeGeneratorClient())
        let onboarding = session.onboarding
        onboarding.inspire.offlineOnly = false
        onboarding.inspire.makeWordsReader = { _ in SlowReader() }
        onboarding.writeOwnSong()
        XCTAssertEqual(onboarding.ownSong, .reading)
        onboarding.cancelOwnSong()
        XCTAssertEqual(onboarding.ownSong, .idle)
        XCTAssertEqual(onboarding.inspire.text, "a rainy night drive", "what was typed is still there")
        XCTAssertTrue(onboarding.inspire.canRead, "and can be sent again")
        onboarding.writeOwnSong()
        XCTAssertEqual(onboarding.ownSong, .reading)
        onboarding.next()   // Done
        XCTAssertNil(onboarding.step)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(store.active.count, 1, "no song after Done")
        XCTAssertTrue(session.activeModel === first)
        first.pause()
    }

    func testReplayingWhileWaitingForTheModelMakesNoSong() async throws {
        let fake = FakeGeneratorClient()
        fake.currentStatus = .starting
        let (session, first) = try await toOwnSong(fake)
        session.onboarding.writeOwnSong()
        await waitUntil({ session.onboarding.ownSong == .waitingForModel })
        session.onboarding.replay(session)
        fake.currentStatus = .ready
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(session.onboarding.step, .welcome)
        XCTAssertEqual(session.onboarding.ownSong, .idle)
        XCTAssertFalse(session.onboarding.inspire.hasWords, "a fresh card")
        XCTAssertEqual(store.active.count, 1)
        XCTAssertEqual(fake.generateCalls, 0)
        session.onboarding.skip()
        session.pauseAll()
        first.pause()
    }

    func testDeletingTheirSongWhileItIsWrittenIsQuiet() async throws {
        let fake = FakeGeneratorClient()
        fake.delay = .milliseconds(400)
        let (session, first) = try await toOwnSong(fake)
        session.onboarding.writeOwnSong()
        await waitUntil({ session.activeModel?.isGenerating == true })
        let own = try XCTUnwrap(session.activeModel)
        session.delete(own.project.id)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertNotEqual(session.onboarding.celebration?.kind, .ownSong)
        XCTAssertFalse(own.isPlaying)
        XCTAssertTrue(first.isPlaying)
        XCTAssertFalse(first.startsOver())
        session.pauseAll()
    }

    func testLeavingTheirSongWhileItIsWrittenDoesntStartIt() async throws {
        let fake = FakeGeneratorClient()
        fake.delay = .milliseconds(400)
        let (session, first) = try await toOwnSong(fake)
        session.onboarding.writeOwnSong()
        await waitUntil({ session.activeModel?.isGenerating == true })
        let own = try XCTUnwrap(session.activeModel)
        session.open(first.project)
        XCTAssertTrue(session.activeModel === first, "the first song, still playing")
        await waitUntil({ !own.project.versions.isEmpty })
        XCTAssertFalse(own.isPlaying)
        XCTAssertTrue(first.isPlaying)
        XCTAssertNotEqual(session.onboarding.celebration?.kind, .ownSong)
        session.pauseAll()
    }

    func testQuittingWhileTheirSongIsWrittenKeepsTheIdea() async throws {
        let fake = FakeGeneratorClient()
        fake.delay = .seconds(5)
        let (session, _) = try await toOwnSong(fake)
        session.onboarding.writeOwnSong()
        await waitUntil({ session.activeModel?.isGenerating == true })
        session.pauseAll()
        session.saveEverything()
        let reopened = ProjectStore(root: folder)
        reopened.load()
        reopened.removeUntouchedLeftovers()
        XCTAssertEqual(reopened.active.count, 2)
        let own = try XCTUnwrap(reopened.active.first { $0.versions.isEmpty }, "the idea's song, ready for Generate")
        XCTAssertEqual(own.lengthSeconds, Onboarding.ownSongSeconds)
        XCTAssertNotNil(own.tempo, "with its settings")
        let next = AppSession(store: reopened, generator: FakeGeneratorClient())
        next.onboarding.startIfFirstLaunch(next)
        XCTAssertNil(next.onboarding.step, "the tutorial doesn't come back")
        session.activeModel?.cancelGenerate()
    }

    func testRadioOnTheLastCardStartsTheRadio() async throws {
        let fake = FakeGeneratorClient()
        let station = RadioStation(generator: fake, settings: RadioSettings(mood: ScenePreset.all[0], budget: .eco),
                                   output: RadioTests.ManualOutput(sampleRate: 100), renderer: RadioTests.FakeRenderer(), seed: 7)
        let session = AppSession(store: store, generator: fake, radio: station)
        let song = try await toDone(session)
        session.onboarding.finishWithRadio()
        XCTAssertNil(session.onboarding.step)
        XCTAssertEqual(session.selection, .radio)
        XCTAssertNotEqual(station.state, .idle)
        XCTAssertFalse(song.isPlaying, "one thing plays at a time")
        station.pause()
    }

    // MARK: Rain from the first click

    func testRainPlaysFromStartUntilTheSong() throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        onboarding.startIfFirstLaunch(session)
        XCTAssertFalse(onboarding.openingSound.isOn, "nothing plays before the first click")
        onboarding.next()
        XCTAssertTrue(onboarding.openingSound.isOn)
        onboarding.newSongOpened()
        onboarding.moodPicked()
        onboarding.generate(name: "Rainy Study")
        XCTAssertTrue(onboarding.openingSound.isOn, "still there while the song is made ready")
        onboarding.next()
        XCTAssertFalse(onboarding.openingSound.isOn, "the song takes over")
        XCTAssertEqual(onboarding.song?.startsOver(), true, "which doesn't run out under the tutorial")
        onboarding.skip()
        session.pauseAll()
    }

    func testTheTutorialsSongStartsOverAtItsEnd() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let song = try await toDone(session)
        song.play()
        song.seek(to: song.duration - 0.2)
        await waitUntil({ song.position < 10 }, timeout: 6)
        XCTAssertTrue(song.isPlaying, "no silence under the last card")
        session.onboarding.skip()
        song.seek(to: song.duration - 0.2)
        await waitUntil({ !song.isPlaying }, timeout: 6)
        XCTAssertEqual(song.position, 0, "after the tutorial it ends as usual")
    }

    func testTheTrackpadStaysQuietUnderTests() {
        XCTAssertFalse(Haptics.areOn)
    }

    func testSkippingACallOrASongStopsTheRain() throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        onboarding.startIfFirstLaunch(session)
        onboarding.next()
        onboarding.skip()
        XCTAssertFalse(onboarding.openingSound.isOn)
        onboarding.replay(session)
        onboarding.next()
        XCTAssertTrue(onboarding.openingSound.isOn)
        session.pauseAll()
        XCTAssertFalse(onboarding.openingSound.isOn, "a call, or headphones out")
        onboarding.skip()
    }

    func testSkippingOrFinishingSaysHowToReplay() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        session.onboarding.startIfFirstLaunch(session)
        XCTAssertNil(session.toast)
        session.onboarding.skip()
        XCTAssertEqual(session.toast?.message, Onboarding.replayHint)
        session.toast = nil
        XCTAssertNil(session.toast, "once")
        session.onboarding.replay(session)
        XCTAssertNil(session.toast)
        session.onboarding.skip()

        // Never over a message with an Undo: it waits.
        let other = AppSession(store: store, generator: FakeGeneratorClient())
        other.onboarding.replay(other)
        other.toast = Toast("Moved to Recently Deleted", action: .init("Undo", identifier: "toast-undo") {})
        other.onboarding.skip()
        XCTAssertEqual(other.toast?.action?.identifier, "toast-undo")
        other.toast = nil
        XCTAssertEqual(other.toast?.message, Onboarding.replayHint)
    }

    func testReplayFromTheMenuWaitsForANewSongSheet() {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        session.newProject()
        XCTAssertFalse(session.canReplayTutorial)
        session.replayTutorial()
        XCTAssertNil(session.onboarding.step)
        XCTAssertTrue(session.isCreatingProject, "what was being filled in stays")
        session.isCreatingProject = false
        session.replayTutorial()
        XCTAssertEqual(session.onboarding.step, .welcome)
        session.onboarding.skip()
    }

    /// Replayed while a song plays: that one stops when the tutorial's starts.
    func testTheTutorialsSongStopsTheOneInTheMiniPlayer() throws {
        let kept = store.createTutorialSong(from: ProjectDraft(), snapshot: try XCTUnwrap(DemoSongs.tutorialSong))
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        session.togglePlayInBackground(kept)
        let playing = try XCTUnwrap(session.backgroundModel)
        try XCTSkipUnless(playing.isPlaying, "no audio here")
        session.onboarding.replay(session)
        session.onboarding.next()
        session.onboarding.newSongOpened()
        session.onboarding.generate(name: "Again")
        session.onboarding.next()
        XCTAssertEqual(session.onboarding.step, .note)
        XCTAssertNil(session.backgroundModel)
        XCTAssertFalse(playing.isPlaying)
        session.onboarding.skip()
    }

    // MARK: Writing music under the tutorial

    /// Every button that writes calls one of these, on every layout.
    func testNoButtonWritesMusicUnderTheTutorial() async throws {
        let fake = FakeGeneratorClient()
        let session = AppSession(store: store, generator: fake)
        let song = try toTalk(session)
        XCTAssertNotNil(song.writingBlocker)
        let versions = song.project.versions.count
        song.generate()
        song.extend()
        song.rewrite(.bass)
        song.addTracks([.lead])
        song.selectSection(track: .bass, from: 0, to: 4)
        song.rewriteSection()
        XCTAssertFalse(song.isGeneratorBusy)
        XCTAssertEqual(song.project.versions.count, versions, "no empty track either")
        XCTAssertEqual(fake.generateCalls + fake.extendCalls.count + fake.rewriteCalls.count, 0)
        session.onboarding.skip()
        XCTAssertNil(song.writingBlocker)
        song.rewrite(.bass)
        XCTAssertEqual(song.rewritingTrack, .bass, "back after the tutorial")
        await waitUntil({ !song.isGeneratorBusy })
    }

    /// What was asked for before a replay is still written, all of it.
    func testRewritesInLineCarryOnUnderAReplay() async throws {
        let fake = FakeGeneratorClient()
        fake.delay = .milliseconds(100)
        let project = store.createTutorialSong(from: ProjectDraft(), snapshot: try XCTUnwrap(DemoSongs.tutorialSong))
        let session = AppSession(store: store, generator: fake)
        session.open(project)
        let song = try XCTUnwrap(session.activeModel)
        song.rewrite(.bass)
        song.rewrite(.guitar)
        session.onboarding.replay(session)
        await waitUntil({ !song.isGeneratorBusy })
        XCTAssertEqual(fake.rewriteCalls.map(\.track), [.bass, .guitar])
        session.onboarding.skip()
    }

    /// Try Again under the tutorial keeps the failure, so it can be used afterwards.
    func testTryAgainWaitsForTheTutorial() async throws {
        let fake = FakeGeneratorClient()
        fake.failure = FakeGeneratorClient.Failure()
        let project = store.createTutorialSong(from: ProjectDraft(), snapshot: try XCTUnwrap(DemoSongs.tutorialSong))
        let session = AppSession(store: store, generator: fake)
        session.open(project)
        let song = try XCTUnwrap(session.activeModel)
        song.rewrite(.bass)
        await waitUntil({ song.hasFailed })
        fake.failure = nil
        session.onboarding.replay(session)
        song.retry()
        XCTAssertTrue(song.hasFailed)
        session.onboarding.skip()
        song.retry()
        XCTAssertEqual(song.rewritingTrack, .bass)
        await waitUntil({ !song.isGeneratorBusy })
    }

    /// The Talk step asks for a request in the person's own words: one that writes is written.
    func testWhatIsAskedForInTalkIsWritten() async throws {
        let fake = FakeGeneratorClient()
        let session = AppSession(store: store, generator: fake)
        let onboarding = session.onboarding
        let song = try toTalk(session, reply: ChatReply(reply: "", changes: [ChatChange(action: .newTake)]))
        await song.chat.send("hmm")
        await waitUntil({ onboarding.talkResult == .waiting })
        XCTAssertFalse(song.isGeneratorBusy, "it asks first")
        fake.delay = .milliseconds(1000)
        song.chat.confirm(try XCTUnwrap(song.chat.turns.last?.id))
        XCTAssertTrue(song.isGenerating)
        await waitUntil({ onboarding.talkResult == .changed(.whenWritten) })
        XCTAssertNotNil(song.writingBlocker, "only what Talk was asked for")
        onboarding.next()
        XCTAssertEqual(onboarding.step, .done)
        await waitUntil({ !song.isGeneratorBusy })
        XCTAssertEqual(fake.generateCalls, 1)
        onboarding.skip()
    }

    func testTalkSaysSoWhenTheModelCannotWrite() async throws {
        let fake = FakeGeneratorClient()
        fake.currentStatus = .offline(reason: "no model")
        let session = AppSession(store: store, generator: fake)
        let onboarding = session.onboarding
        let song = try toTalk(session, reply: ChatReply(reply: "", changes: [ChatChange(action: .newTake)]))
        let before = onboarding.celebrationCount
        await song.chat.send("hmm")
        await waitUntil({ onboarding.talkHeard })
        XCTAssertEqual(onboarding.talkResult, .nothing)
        XCTAssertNil(song.chat.turns.last?.outcome.confirmation, "it doesn't ask for what it can't do")
        XCTAssertEqual(song.chat.turns.last?.outcome.applied.map(\.kind), [.skipped])
        XCTAssertEqual(onboarding.celebrationCount, before)
        XCTAssertFalse(song.isGeneratorBusy)
        onboarding.skip()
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

    // MARK: The Mixer's invitation

    func testTheTutorialsSongInvitesToTheMixerOnce() throws {
        let name = "MixerInvitationTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        toGenerate(session)
        session.onboarding.generate(name: "First")
        let song = try XCTUnwrap(session.onboarding.song)
        let invitation = MixerInvitation(defaults: defaults)
        invitation.offer(on: song)
        XCTAssertFalse(invitation.shows(on: song), "not while the tutorial is running")
        session.onboarding.skip()
        XCTAssertTrue(invitation.shows(on: song))
        XCTAssertTrue(MixerInvitation(defaults: defaults).shows(on: song), "still there after a relaunch")
        let other = store.createTutorialSong(from: ProjectDraft(), snapshot: try XCTUnwrap(DemoSongs.tutorialSong))
        XCTAssertNotEqual(invitation.songID, other.id)

        song.openMixer()
        XCTAssertFalse(invitation.shows(on: song))
        song.closeMixer()
        invitation.answer()
        invitation.offer(on: song)
        XCTAssertFalse(MixerInvitation(defaults: defaults).shows(on: song), "answered once, never again")
    }
}

/// Answers every message with the same reply.
@MainActor
private final class CannedResponder: ChatResponding {
    let answer: ChatReply
    init(_ answer: ChatReply) { self.answer = answer }
    func reply(to message: String, song: String, earlier: [String]) async throws -> ChatReply { answer }
    func prewarm() {}
}
