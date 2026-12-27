import SwiftUI
import XCTest
@testable import LofiBossa

/// The first-launch tutorial, from the note step on; what comes before is in `OnboardingSongTests`.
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

    /// The first step, with words matched simply: no Apple Intelligence in a test.
    private func start(_ session: AppSession) {
        session.onboarding.startIfFirstLaunch(session)
        XCTAssertEqual(session.onboarding.step, .feeling)
        session.onboarding.inspire.offlineOnly = true
        session.onboarding.hearsFirst = false
    }

    /// Walks the tutorial to its note step on the ready-made song, as on a device that can't write
    /// music: its notes are always the same. The model is back afterwards.
    private func toNote(_ session: AppSession) {
        let onboarding = session.onboarding
        start(session)
        let fake = session.generator as? FakeGeneratorClient
        let status = fake?.currentStatus
        fake?.currentStatus = .offline(reason: "no model")
        onboarding.writeIt()
        if let status { fake?.currentStatus = status }
        XCTAssertEqual(onboarding.band, .earlier(.noModel))
        onboarding.next()
        XCTAssertEqual(onboarding.step, .arrive)
        onboarding.next()
        XCTAssertEqual(onboarding.step, .note)
        XCTAssertEqual(onboarding.noteTrack, .piano)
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
        XCTAssertEqual(TutorialNote.pick(in: song)?.track, .piano, "the note step has a note to point at")
    }

    func testTheNoteStepOpensThePianoRollOnALoopAroundTheNote() throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        toNote(session)
        let song = try XCTUnwrap(session.onboarding.song)
        let snapshot = try XCTUnwrap(song.project.currentSnapshot)
        let note = try XCTUnwrap(snapshot.track(.piano).notes.first { $0.id == session.onboarding.targetNote })
        XCTAssertTrue(TutorialNote.window.contains(note.start))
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
    /// that's only a button press (Write It, Next) never is.
    func testOnlyTheStepsTheUserDoesAreCelebrated() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        toNote(session)
        XCTAssertEqual(onboarding.step, .note)
        XCTAssertEqual(onboarding.celebrationCount, 0, "Write It and Next are only buttons, and this song isn't theirs")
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
        XCTAssertEqual(onboarding.step, .yours)
        XCTAssertEqual(onboarding.celebration?.kind, .finale, "the one large one, at the end")
        onboarding.next()
        XCTAssertNil(onboarding.step)
        XCTAssertEqual(onboarding.celebrationCount, 3, "Done is only a button")
    }

    /// The answer to a moved note comes after the loop has played it.
    func testAMovedNoteIsHeardBeforeItIsAnswered() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        toNote(session)
        onboarding.hearsFirst = true
        let song = try XCTUnwrap(onboarding.song)
        try moveTheNote(session)
        XCTAssertTrue(onboarding.noteMoved, "Next is on at once")
        XCTAssertEqual(onboarding.celebrationCount, 0)
        await waitUntil({ onboarding.celebrationCount == 1 }, timeout: 11)
        let note = try XCTUnwrap(song.project.currentSnapshot?.track(.piano).notes.first { $0.id == onboarding.targetNote })
        XCTAssertGreaterThan(song.position, note.start)
        XCTAssertEqual(onboarding.celebration?.kind, .note)
        onboarding.skip()
        session.pauseAll()
    }

    func testMovingOnLeavesTheAnswerBehind() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        toNote(session)
        onboarding.hearsFirst = true
        try moveTheNote(session)
        onboarding.next()
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(onboarding.celebrationCount, 0)
        onboarding.skip()
        session.pauseAll()
    }

    func testAnAnswerIsTwoNotesOnTheBeat() {
        XCTAssertEqual(CelebrationChime.answer(key: "A minor"), [76, 81])
        XCTAssertEqual(CelebrationChime.answer(key: "A major"), [76, 81], "neither major nor minor")
        let grid = BeatGrid(bpm: 60, offset: 0.25)
        XCTAssertEqual(CelebrationChime.untilNextBeat(at: 1, grid: grid), 0.25, accuracy: 0.001)
        XCTAssertEqual(CelebrationChime.untilNextBeat(at: 0, grid: grid), 0.25, accuracy: 0.001)
        XCTAssertEqual(CelebrationChime.untilNextBeat(at: 1.24, grid: grid), 1.01, accuracy: 0.001, "too close to make")
        XCTAssertEqual(CelebrationChime.untilNextBeat(at: 3, grid: nil), 0)
    }

    func testLessIsAnsweredInSilence() {
        func change(_ action: ChatAction, _ before: String?, _ after: String?) -> Bool {
            AppliedChange(action: action, kind: .mix, label: "", before: before, after: after).isGentler
        }
        XCTAssertTrue(change(.volume, "75%", "60%"))
        XCTAssertTrue(change(.tempo, "90 BPM", "78 BPM"))
        XCTAssertTrue(change(.mute, "On", "Muted"))
        XCTAssertFalse(change(.volume, "60%", "75%"))
        XCTAssertFalse(change(.reverb, "40%", "20%"))
    }

    /// The Talk callout steps aside the moment a message is added, not on the next poll, so it
    /// never lands on the new message.
    func testTheTalkCalloutStepsAsideAsSoonAsAMessageIsSent() throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        toNote(session)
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
        toNote(session)
        try moveTheNote(session)
        onboarding.next()
        XCTAssertEqual(onboarding.step, .talk)
        let song = try XCTUnwrap(onboarding.song)
        song.chat = SongChat(model: song, responder: nil)
        await song.chat.send("zzz qqq")   // nothing the keyword reader knows
        await waitUntil({ onboarding.talkHeard })
        onboarding.next()
        XCTAssertEqual(onboarding.step, .yours)
        onboarding.skip()
    }

    /// Walks the tutorial to its Talk step; `reply` answers every message (nil: keywords).
    private func toTalk(_ session: AppSession, reply: ChatReply? = nil) throws -> ProjectViewModel {
        toNote(session)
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
        await song.chat.send("zzz")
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
        await song.chat.send("zzz")
        await waitUntil({ onboarding.talkHeard })
        XCTAssertEqual(onboarding.talkResult, .waiting)
        XCTAssertEqual(onboarding.celebrationCount, before)
        onboarding.next()
        XCTAssertEqual(onboarding.step, .yours, "Next is on")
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
        toNote(session)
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
        toNote(session)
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
        XCTAssertEqual(session.onboarding.step, .feeling)
        XCTAssertNil(session.onboarding.song)
        XCTAssertFalse(session.onboarding.talkHeard)
        XCTAssertNil(song.chat.onTurnAdded)
        XCTAssertNil(song.tutorialNoteID)
        session.onboarding.skip()
    }

    func testEscAndVoiceOverAreLeftToTheAppWhereTheStepIsDoneInIt() {
        for step in Onboarding.Step.allCases {
            XCTAssertEqual(step.escSkips, step != .note && step != .talk)
        }
        XCTAssertFalse(Onboarding.Step.note.calloutIsModal)
        XCTAssertFalse(Onboarding.Step.talk.calloutIsModal)
        XCTAssertTrue(Onboarding.Step.arrive.calloutIsModal)
    }

    /// Deleted at the end of a gesture, the note comes back once, and the player gets the song
    /// with it: the callback runs after the gesture's own load, and the put-back loads again.
    func testADeletedTutorialNoteComesBackOnceInThePlayerToo() throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        toNote(session)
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
        toNote(session)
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
        await song.chat.send("zzz")
        await waitUntil({ onboarding.talkResult == .waiting })
        song.chat.notNow(try XCTUnwrap(song.chat.turns.last?.id))
        await waitUntil({ onboarding.talkResult == .declined })
        XCTAssertEqual(onboarding.celebrationCount, before)
        onboarding.next()
        XCTAssertEqual(onboarding.step, .yours, "Next is on")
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
        XCTAssertEqual(session.onboarding.step, .yours)
        return song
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

    // MARK: The place's sound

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
        onboarding.choose(.sea)
        onboarding.skip()
        XCTAssertFalse(onboarding.openingSound.isOn)
        onboarding.replay(session)
        onboarding.choose(.sea)
        XCTAssertTrue(onboarding.openingSound.isOn)
        session.pauseAll()
        XCTAssertFalse(onboarding.openingSound.isOn, "a call, or headphones out")
        XCTAssertFalse(onboarding.isMusicOn)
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
        XCTAssertEqual(session.onboarding.step, .feeling)
        session.onboarding.skip()
    }

    /// While the tutorial's note is held the band steps back; it returns once the note has played.
    func testTheBandStepsBackForTheNote() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient()), onboarding = session.onboarding
        onboarding.hearsFirst = false
        onboarding.replay(session)
        session.generatorIsMissing()
        onboarding.writeIt()
        onboarding.next()
        onboarding.next()
        XCTAssertEqual(onboarding.step, .note)
        let song = try XCTUnwrap(onboarding.song), snapshot = try XCTUnwrap(song.displayedSnapshot), id = try XCTUnwrap(song.editingTrack)
        let other = try XCTUnwrap(snapshot.tracks.first { $0.id != id })
        song.pause()
        song.beginNoteGesture()
        XCTAssertTrue(song.isInNoteGesture)
        await waitUntil { song.bandLevel == 0.5 }
        XCTAssertEqual(song.heard(snapshot).track(other.id).volume, other.volume / 2, accuracy: 0.001)
        XCTAssertEqual(song.heard(snapshot).track(id).volume, snapshot.track(id).volume)
        XCTAssertEqual(song.displayedSnapshot, snapshot, "only heard, never saved")
        song.endNoteGesture()
        await waitUntil { song.bandLevel == 1 }

        song.beginNoteGesture()
        await waitUntil { song.bandLevel == 0.5 }
        song.endNoteGesture()
        onboarding.skip()
        await waitUntil { song.bandLevel == 1 }
        song.beginNoteGesture()
        XCTAssertEqual(song.bandLevel, 1, "only in the tutorial")
        song.endNoteGesture()
    }

    /// Talk's change waits for the next bar in the tutorial; the lane it is in lights up as it is heard.
    func testTalksChangeComesInWithTheBar() async throws {
        let project = store.createTutorialSong(from: ProjectDraft(), snapshot: try XCTUnwrap(DemoSongs.tutorialSong))
        let song = ProjectViewModel(project: project, store: store, generator: FakeGeneratorClient())
        song.changesOnTheBar = true
        song.play()
        try XCTSkipUnless(song.isPlaying, "no audio here")
        let outcome = song.hearTalkChange { ChatApplier.apply([ChatChange(action: .volume, track: .drums, direction: .less)], to: song) }
        XCTAssertFalse(outcome.realChanges.isEmpty)
        XCTAssertTrue(song.changeIsComing, "made, and not heard yet")
        XCTAssertEqual(song.flashing, [])
        await waitUntil { song.flashing == [.drums] }
        XCTAssertFalse(song.changeIsComing)
        await waitUntil { song.flashing.isEmpty }
        song.changesOnTheBar = false
        _ = song.hearTalkChange { ChatApplier.apply([ChatChange(action: .volume, track: .drums, direction: .less)], to: song) }
        XCTAssertFalse(song.changeIsComing, "anywhere else at once")
        song.teardown()
    }

    /// The last page says what they made one at a time, then celebrates, then says what comes next.
    func testTheEndingBuildsUp() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient()), onboarding = session.onboarding
        toNote(session)
        try moveTheNote(session)
        onboarding.next()
        XCTAssertEqual(onboarding.step, .talk)
        let celebrated = onboarding.celebrationCount
        onboarding.hearsFirst = true
        onboarding.skipStep()
        XCTAssertEqual(onboarding.step, .yours)
        XCTAssertEqual(onboarding.made, [.memory, .note])
        XCTAssertEqual(onboarding.saidCount, 0)
        await waitUntil { onboarding.saidCount == 1 }
        XCTAssertEqual(onboarding.celebrationCount, celebrated)
        await waitUntil { onboarding.saidCount == 2 }
        await waitUntil { onboarding.celebrationCount == celebrated + 1 }
        XCTAssertEqual(onboarding.celebration?.kind, .finale)
        XCTAssertFalse(onboarding.isEndTold, "nothing beside it")
        await waitUntil { onboarding.isEndTold }
        onboarding.next()
        XCTAssertNil(onboarding.step)
        session.pauseAll()
    }

    /// Done in the middle of it leaves nothing behind.
    func testTheEndingCanBeLeftEarly() async throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient()), onboarding = session.onboarding
        toNote(session)
        onboarding.skipStep()
        onboarding.hearsFirst = true
        onboarding.skipStep()
        let celebrated = onboarding.celebrationCount
        onboarding.next()
        XCTAssertNil(onboarding.step)
        try? await Task.sleep(for: .milliseconds(1500))
        XCTAssertEqual(onboarding.celebrationCount, celebrated)
        session.pauseAll()
    }

    func testTheNotesNameHasNoOctave() {
        XCTAssertEqual(TutorialNoteMark.name(67), "G")
        XCTAssertEqual(TutorialNoteMark.name(5), "F")
    }

    /// Replayed while a song plays: that one stops when the tutorial's starts.
    func testTheTutorialsSongStopsTheOneInTheMiniPlayer() throws {
        let kept = store.createTutorialSong(from: ProjectDraft(), snapshot: try XCTUnwrap(DemoSongs.tutorialSong))
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        session.togglePlayInBackground(kept)
        let playing = try XCTUnwrap(session.backgroundModel)
        try XCTSkipUnless(playing.isPlaying, "no audio here")
        session.onboarding.replay(session)
        session.generatorIsMissing()
        session.onboarding.writeIt()
        session.onboarding.next()
        XCTAssertEqual(session.onboarding.step, .arrive)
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
        await song.chat.send("zzz")
        await waitUntil({ onboarding.talkResult == .waiting })
        XCTAssertFalse(song.isGeneratorBusy, "it asks first")
        fake.delay = .milliseconds(1000)
        song.chat.confirm(try XCTUnwrap(song.chat.turns.last?.id))
        XCTAssertTrue(song.isGenerating)
        await waitUntil({ onboarding.talkResult == .changed(.whenWritten) })
        XCTAssertNotNil(song.writingBlocker, "only what Talk was asked for")
        onboarding.next()
        XCTAssertEqual(onboarding.step, .yours)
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
        await song.chat.send("zzz")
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
        toNote(session)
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

private extension AppSession {
    func generatorIsMissing() { (generator as? FakeGeneratorClient)?.currentStatus = .offline(reason: "no model") }
}

/// Answers every message with the same reply.
@MainActor
private final class CannedResponder: ChatResponding {
    let answer: ChatReply
    init(_ answer: ChatReply) { self.answer = answer }
    func reply(to message: String, song: String, earlier: [String]) async throws -> ChatReply { answer }
    func prewarm() {}
}
