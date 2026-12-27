import XCTest
@testable import LofiBossa

/// Talk's plans: which moves are offered, that they do what they say, and that one Undo takes them back.
@MainActor
final class ChatPlanTests: XCTestCase {
    private var folder: URL!
    private var generator: FakeGeneratorClient!
    private var model: ProjectViewModel!

    override func setUp() async throws { try open(XCTUnwrap(DemoSongs.tutorialSong)) }

    private func open(_ song: SongSnapshot) {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-plan-\(UUID().uuidString)")
        let store = ProjectStore(root: folder)
        var project = store.create(style: song.style)
        let version = Version(number: 1, createdAt: .now, kind: .newTake(seed: 17), changedTracks: [], snapshot: song)
        project.versions = [version]
        project.currentVersionID = version.id
        store.update(project)
        generator = FakeGeneratorClient()
        model = ProjectViewModel(project: project, store: store, generator: generator)
    }

    override func tearDown() async throws {
        model.teardown()
        try? FileManager.default.removeItem(at: folder)
    }

    private func moves(_ song: SongSnapshot, canWrite: Bool = true, canAdd: Bool = true) -> [ChatMove] {
        MoveBook.moves(for: song, ears: SongEars(song), canWrite: canWrite, canAdd: canAdd)
    }

    // MARK: The book

    func testOnlyMovesThatWouldChangeTheSongAreOffered() {
        var song = model.displayedSnapshot!
        song.effects.background = BackgroundSound()
        XCTAssertTrue(moves(song).contains { $0.id == "rain" })
        XCTAssertFalse(moves(song).contains { $0.id == "no background" })
        song.effects.background.ambience = .rain
        song.effects.background.level = 0.4
        XCTAssertFalse(moves(song).contains { $0.id == "rain" })
        XCTAssertTrue(moves(song).contains { $0.id == "no background" })
        XCTAssertFalse(moves(song).contains { $0.id == "add keys" }, "it has keys")
        XCTAssertTrue(moves(song).contains { $0.id == "add vibes" })
        XCTAssertFalse(moves(song, canWrite: false).contains(where: \.writes))
        song.tracks[song.tracks.firstIndex { $0.id == .drums }!].isMuted = true
        XCTAssertFalse(moves(song).contains { $0.id == "softer drums" })
        let ids = moves(song).map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testEveryMoveHeardAtOnceSoundsAsItWasPreviewed() throws {
        for style in MusicStyle.allCases {
            let song = try XCTUnwrap(DemoSongs.song(for: style))
            for move in moves(song) where !move.writes {
                open(song)
                let preview = MoveBook.mix(after: [move], of: model.displayedSnapshot!)
                let outcome = ChatApplier.apply(move.changes, to: model, confirmed: true)
                XCTAssertFalse(outcome.realChanges.isEmpty, "\(style) \(move.id) changes nothing")
                XCTAssertEqual(MixState(model.displayedSnapshot!), preview, "\(style) \(move.id)")
                model.teardown()
            }
        }
    }

    func testAPlanFitsTheWishAndWritesOnceAtMost() {
        let all = moves(model.displayedSnapshot!)
        for theme in ChatTheme.allCases {
            let plan = MoveBook.pick(all, for: [theme])
            XCTAssertEqual(plan.count, 3, "\(theme)")
            XCTAssertTrue(plan.contains { $0.themes.contains(theme) }, "\(theme)")
            XCTAssertLessThanOrEqual(plan.filter(\.writes).count, 1)
            XCTAssertFalse(plan.dropLast().contains(where: \.writes), "new notes come last")
        }
        let first = MoveBook.pick(all, for: [.dreamy]).map(\.id)
        XCTAssertNotEqual(MoveBook.pick(all, for: [.dreamy], offered: Set(first)).map(\.id), first, "asked again, something else")
    }

    func testWishesAreReadInEveryLanguage() {
        let cases: [(String, ChatTheme)] = [("something is missing", .fuller), ("it's boring", .lively), ("too much going on", .simpler), ("falta algo", .fuller),
                                            ("make it feel like 3am after a party", .lively), ("etwas fehlt", .fuller), ("c'est trop chargé", .simpler),
                                            ("è noiosa", .lively), ("少了点什么", .fuller), ("like an old cassette", .dusty)]
        for (wish, theme) in cases { XCTAssertTrue(ChatTheme.named(in: wish).contains(theme), "\(wish): \(ChatTheme.named(in: wish))") }
    }

    // MARK: In the chat

    func testAPlanIsHeardThenDoneThenTakenBackInOneGo() async throws {
        let chat = SongChat(model: model, responder: nil)
        chat.suggestsRewrites = false
        let before = model.project
        await chat.send("something is missing")
        var turn = chat.turns[0]
        XCTAssertTrue(turn.blocks.contains(.plan))
        XCTAssertEqual(model.project, before, "nothing changes before the tap")
        let plan = try XCTUnwrap(turn.plan)

        // One step is left out.
        chat.toggle(plan.moves[0].id, in: turn.id)
        XCTAssertEqual(chat.turns[0].plan?.chosen.count, plan.moves.count - 1)
        let preview = MoveBook.mix(after: chat.turns[0].plan!.chosen, of: model.displayedSnapshot!)
        chat.doPlan(turn.id)
        turn = chat.turns[0]
        XCTAssertEqual(turn.plan?.state, .done)
        XCTAssertFalse(turn.blocks.contains(.plan))
        XCTAssertTrue(turn.blocks.contains(.changes))
        XCTAssertEqual(MixState(model.displayedSnapshot!), preview)
        XCTAssertEqual(turn.mixBefore, before.currentSnapshot.map(MixState.init))

        chat.undo(turn.id)
        XCTAssertEqual(model.displayedSnapshot, before.currentSnapshot)
        XCTAssertNil(chat.turns[0].mixBefore)
    }

    func testAPlanWithNewNotesWritesThemWithoutAskingAgain() async throws {
        let chat = SongChat(model: model, responder: nil)
        await chat.send("something is missing")
        let turn = chat.turns[0]
        let writing = try XCTUnwrap(turn.plan?.moves.last)
        XCTAssertTrue(writing.writes)
        chat.doPlan(turn.id)
        XCTAssertNil(chat.turns[0].outcome.confirmation)
        XCTAssertTrue(chat.turns[0].outcome.made.contains { $0.kind == .writing })
        for _ in 0..<400 where model.isGeneratorBusy { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.isGeneratorBusy)
    }

    func testNotNowLeavesTheSongAlone() async {
        let chat = SongChat(model: model, responder: nil)
        let before = model.project
        await chat.send("surprise me")
        chat.declinePlan(chat.turns[0].id)
        chat.doPlan(chat.turns[0].id)
        XCTAssertEqual(model.project, before)
        XCTAssertFalse(chat.turns[0].blocks.contains(.plan))
    }

    func testASliderInTheChatMovesTheSameKnobAndIsUndoneWithIt() async throws {
        let chat = SongChat(model: model, responder: nil)
        model.chat = chat
        let before = model.displayedSnapshot!.track(.drums).volume
        await chat.send("softer drums")
        let change = try XCTUnwrap(chat.turns[0].outcome.applied.first)
        XCTAssertNotNil(ChatKnob(change))
        chat.tune(change.id, in: chat.turns[0].id, to: 0.33)
        XCTAssertEqual(model.displayedSnapshot!.track(.drums).volume, 0.33)
        XCTAssertEqual(chat.turns[0].outcome.applied[0].after, "33")
        chat.undo(chat.turns[0].id)
        XCTAssertEqual(model.displayedSnapshot!.track(.drums).volume, before)
        await chat.send("add rain")
        XCTAssertNil(ChatKnob(chat.turns[1].outcome.applied[0]))
    }
}
