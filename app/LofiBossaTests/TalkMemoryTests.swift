import XCTest
@testable import LofiBossa

/// The chat kept with its song, what Talk learns from it, and the one note the band may leave.
@MainActor
final class TalkMemoryTests: XCTestCase {
    private var folder: URL!
    private var store: ProjectStore!
    private var model: ProjectViewModel!
    private var taste: TalkTaste!
    private var chat: SongChat { model.chat }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-talk-\(UUID().uuidString)")
        store = ProjectStore(root: folder)
        var project = store.create(style: .lofi)
        let version = Version(number: 1, createdAt: .now, kind: .newTake(seed: 17), changedTracks: [], snapshot: try XCTUnwrap(DemoSongs.tutorialSong))
        project.versions = [version]
        project.currentVersionID = version.id
        store.update(project)
        model = ProjectViewModel(project: project, store: store, generator: FakeGeneratorClient())
        taste = TalkTaste(defaults: nil)
        model.chat = SongChat(model: model, responder: nil, taste: taste)
    }

    override func tearDown() async throws {
        model.teardown()
        try? FileManager.default.removeItem(at: folder)
    }

    /// The same song opened again.
    private func reopened() -> SongChat { SongChat(model: model, responder: nil, taste: taste) }

    // MARK: Saved chats

    func testAChatIsThereWhenTheSongIsOpenedAgain() async throws {
        await chat.send("softer drums")
        await chat.send("something is missing")
        await chat.send("what key is it in?")
        let again = reopened()
        XCTAssertEqual(again.turns.map(\.message), ["softer drums", "something is missing", "what key is it in?"])
        XCTAssertEqual(again.turns[0].blocks, [.says(.producer, chat.turns[0].reply)])
        XCTAssertTrue(again.turns[1].blocks.contains { if case .says(.band, _, at: .some) = $0 { true } else { false } })
        XCTAssertFalse(again.turns.contains(where: \.canUndo), "Undo ends with the session")
        XCTAssertFalse(again.turns.contains { $0.blocks.contains(.plan) })
        // Saved again without being changed.
        await again.send("add rain")
        XCTAssertEqual(reopened().turns.prefix(3).map(\.blocks), again.turns.prefix(3).map(\.blocks))
    }

    func testAnUndoneChangeIsRememberedAsUndone() async throws {
        await chat.send("softer drums")
        chat.undo(chat.turns[0].id)
        let label = try XCTUnwrap(chat.turns[0].outcome.made.first?.label)
        XCTAssertEqual(reopened().turns[0].blocks, [.says(.producer, L("Taken back: \(label)."))])
    }

    func testHowSomeoneIsDoingIsNeverSaved() async throws {
        await chat.send("I had a rough day")
        XCTAssertTrue(chat.turns[0].isPrivate)
        let file = folder.appendingPathComponent(model.project.id.uuidString).appendingPathComponent("talk.json")
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("rough"))
        XCTAssertTrue(reopened().turns.isEmpty)
    }

    func testMomentsOfAnOlderTakeAreNotOffered() async throws {
        await chat.send("something is missing")
        let saved = try XCTUnwrap(store.talk(of: model.project.id)).turns[0]
        func moments(_ turn: SongChat.Turn) -> Int { turn.said.count { if case .says(_, _, at: .some) = $0 { true } else { false } } }
        XCTAssertGreaterThan(moments(saved.restored(current: saved.version)), 0)
        XCTAssertEqual(moments(saved.restored(current: UUID())), 0)
    }

    func testClearingTheChatLeavesTheSong() async {
        await chat.send("softer drums")
        let song = model.project
        chat.clear()
        XCTAssertTrue(reopened().turns.isEmpty)
        XCTAssertEqual(model.project, song)
    }

    func testAChatIsNotWrittenForADeletedSong() {
        store.permanentlyDelete(model.project)
        store.saveTalk(SavedTalk(), of: model.project.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent(model.project.id.uuidString).path))
    }

    func testADamagedChatCostsNothingElse() throws {
        let dir = folder.appendingPathComponent(model.project.id.uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: dir.appendingPathComponent("talk.json"))
        XCTAssertTrue(reopened().turns.isEmpty)
    }

    // MARK: Taste

    func testKeptChangesAreLearnedAndUndoneOnesUnlearned() async {
        await chat.send("more vinyl")
        XCTAssertTrue(taste.liked.isEmpty, "once isn't a taste")
        await chat.send("more vinyl")
        XCTAssertEqual(taste.liked, [L("More: \(ChatApplier.effectTitle(.vinyl))")])
        for _ in 0..<2 {
            await chat.send("softer drums")
            chat.undo(chat.turns.last!.id)
        }
        XCTAssertEqual(taste.disliked, [L("Less: \(L("\(TrackID.drums.title) volume"))")])
        taste.clear()
        XCTAssertTrue(taste.liked.isEmpty && taste.disliked.isEmpty)
    }

    func testTurnedOffNothingIsLearnedOrUsed() async throws {
        await chat.send("more vinyl")
        await chat.send("more vinyl")
        let vinyl = ChatMove(id: "more vinyl", title: "", changes: [ChatChange(action: .vinyl, direction: .more)], themes: [.dusty])
        XCTAssertEqual(taste.leaning(vinyl), 1)
        taste.isOn = false
        let before = taste.scores
        XCTAssertEqual(taste.leaning(vinyl), 0)
        await chat.send("more tape")
        XCTAssertEqual(taste.scores, before)
    }

    func testAPlanOffersWhatIsLikedAndSkipsWhatIsTakenBack() {
        let song = model.displayedSnapshot!
        let moves = MoveBook.moves(for: song, ears: SongEars(song), canWrite: false, canAdd: false)
        let plain = MoveBook.pick(moves, for: [.dusty], taste: taste)
        let key = "\(plain[0].changes[0].action.rawValue)||more"
        taste.tookBack([key])
        XCTAssertFalse(MoveBook.pick(moves, for: [.dusty], taste: taste).prefix(1).contains { $0.id == plain[0].id })
        taste.clear()
        taste.kept([key]); taste.kept([key])
        XCTAssertTrue(MoveBook.pick(moves, for: [.dusty], taste: taste).contains { $0.id == plain[0].id && $0.isLiked })
    }

    func testTasteIsKeptBetweenLaunches() throws {
        let name = "lfb-talk-taste-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let first = TalkTaste(defaults: defaults)
        XCTAssertTrue(first.isOn && first.leavesNotes)
        first.kept(["vinyl||more"])
        first.leavesNotes = false
        let second = TalkTaste(defaults: defaults)
        XCTAssertEqual(second.scores, ["vinyl||more": 1])
        XCTAssertFalse(second.leavesNotes)
        XCTAssertTrue(second.isOn)
        second.clear()
        XCTAssertTrue(TalkTaste(defaults: defaults).scores.isEmpty)
    }

    // MARK: Quiet notes

    func testEachTakeGetsOneNoteAtMost() {
        chat.leaveNote()
        XCTAssertNotNil(chat.currentNote)
        chat.dismissNote()
        chat.leaveNote()
        XCTAssertNil(chat.currentNote, "put away is put away")
        let again = reopened()
        again.leaveNote()
        XCTAssertNil(again.currentNote, "also when the song is opened again")
    }

    func testANoteOpensInTheChatWithAPlan() {
        let song = model.project
        chat.leaveNote()
        chat.openNote()
        XCTAssertNil(chat.currentNote)
        XCTAssertEqual(chat.turns.count, 1)
        XCTAssertTrue(chat.turns[0].blocks.contains(.plan))
        XCTAssertEqual(model.project, song)
    }

    func testANoteDoesNotRepeatWhatWasSaid() async {
        chat.leaveNote()
        XCTAssertNotNil(chat.currentNote)
        await chat.send("something is missing")
        XCTAssertNil(chat.currentNote)
    }

    func testNotesCanBeTurnedOff() {
        taste.leavesNotes = false
        chat.leaveNote()
        XCTAssertNil(chat.currentNote)
        // Turned off while one waits.
        taste.leavesNotes = true
        chat.leaveNote()
        XCTAssertNotNil(chat.currentNote)
        taste.leavesNotes = false
        XCTAssertNil(chat.currentNote)
    }

    func testTheTutorialGetsNoNotesAndTeachesNothing() async {
        model.isTutorialOn = { true }
        chat.leaveNote()
        XCTAssertNil(chat.currentNote)
        await chat.send("more vinyl")
        XCTAssertTrue(taste.scores.isEmpty)
    }
}
