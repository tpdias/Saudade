import XCTest
@testable import LofiBossa

/// Three ways to a wish: heard before anything changes, and one kept as one change.
@MainActor
final class ChatWaysTests: XCTestCase {
    private var folder: URL!
    private var model: ProjectViewModel!
    private var chat: SongChat!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-ways-\(UUID().uuidString)")
        let store = ProjectStore(root: folder)
        var project = store.create(style: .lofi)
        let version = Version(number: 1, createdAt: .now, kind: .newTake(seed: 17), changedTracks: [], snapshot: try XCTUnwrap(DemoSongs.tutorialSong))
        project.versions = [version]
        project.currentVersionID = version.id
        store.update(project)
        model = ProjectViewModel(project: project, store: store, generator: FakeGeneratorClient())
        chat = SongChat(model: model, responder: nil, taste: TalkTaste(defaults: nil))
        model.chat = chat
    }

    override func tearDown() async throws {
        model.teardown()
        chat = nil
        model = nil
        try? FileManager.default.removeItem(at: folder)
    }

    private let wish = "make it feel like Lisbon at night"
    private var song: SongSnapshot { model.project.currentSnapshot! }

    func testEveryThemeHasThreeWaysThatDiffer() throws {
        for theme in ChatTheme.allCases where ![.fuller, .simpler].contains(theme) {
            let plan = try XCTUnwrap(MoveBook.ways(to: "", [theme], for: model, offered: [], taste: TalkTaste(defaults: nil)), theme.rawValue)
            let mixes = plan.ways.map { MoveBook.mix(after: $0, of: song) }
            XCTAssertEqual(mixes.count, 3)
            XCTAssertFalse(mixes.contains(MixState(song)), theme.rawValue)
            XCTAssertTrue(mixes[0] != mixes[1] && mixes[1] != mixes[2] && mixes[0] != mixes[2], theme.rawValue)
            XCTAssertLessThanOrEqual(plan.ways[0].count, plan.ways[2].count)
            for track in mixes[2].tracks where !song.track(track.id).isMuted {
                XCTAssertFalse(track.isMuted)
                XCTAssertGreaterThan(track.volume, 0.1, "\(theme) \(track.id)")
            }
        }
    }

    func testAWayIsHeardWithoutChangingAnything() async throws {
        let before = model.project
        await chat.send(wish)
        let turn = try XCTUnwrap(chat.turns.last), plan = try XCTUnwrap(turn.plan)
        XCTAssertEqual(plan.title, "Lisbon at night")
        XCTAssertTrue(turn.blocks.contains(.plan))
        XCTAssertNil(plan.way)
        chat.doPlan(turn.id)
        XCTAssertEqual(chat.turns.last?.plan?.state, .offered, "nothing is kept before one is picked")
        for way in ChatWay.allCases {
            chat.hear(way, in: turn.id)
            XCTAssertEqual(model.talkMix, MoveBook.mix(after: plan.changes(way), of: song))
        }
        XCTAssertTrue(model.isPlaying)
        chat.hear(nil, in: turn.id)
        XCTAssertNil(model.talkMix)
        XCTAssertEqual(model.project, before)
    }

    /// What was heard and listed is what is done, and one Undo takes it back.
    func testKeepingOneIsWhatWasHeard() async throws {
        for (theme, say) in [("dark", wish), ("dusty", "make it feel like an old cassette"), ("bright", "make it feel like the beach"), ("dreamy", "make it feel like a dream")] {
            for way in ChatWay.allCases {
                let before = song
                await chat.send(say)
                let id = try XCTUnwrap(chat.turns.last?.id), plan = try XCTUnwrap(chat.turns.last?.plan)
                guard !plan.ways.isEmpty else { XCTFail("no ways: \(say)"); continue }
                let rows = plan.changes(way).compactMap { MoveBook.row($0, in: song) }, heard = MoveBook.mix(after: plan.changes(way), of: song)
                chat.hear(way, in: id)
                chat.doPlan(id)
                let made = chat.turns.last!.outcome.applied
                XCTAssertEqual(MixState(song), heard, "\(theme) \(way)")
                XCTAssertEqual(made.map(\.label), rows.map(\.label))
                XCTAssertEqual(made.map(\.before), rows.map(\.before))
                XCTAssertEqual(made.map(\.after), rows.map(\.after))
                XCTAssertNil(model.talkMix)
                chat.undo(id)
                XCTAssertEqual(song, before, "\(theme) \(way)")
                chat.clear()
            }
        }
    }

    func testAnsweringInWords() async throws {
        await chat.send(wish)
        let first = chat.turns[0].id, plan = try XCTUnwrap(chat.turns[0].plan), before = song
        await chat.send("yes")
        XCTAssertEqual(song, before)
        XCTAssertEqual(chat.turns.last?.suggestions, ChatWay.allCases.map(\.title))
        await chat.send(ChatWay.bold.title)
        XCTAssertEqual(chat.turns[0].plan?.state, .done)
        XCTAssertEqual(MixState(song), MoveBook.mix(after: plan.changes(.bold), of: before))
        chat.undo(first)
        chat.clear()

        await chat.send(wish)
        let again = try XCTUnwrap(chat.turns[0].plan)
        await chat.send("the second one")
        XCTAssertEqual(MixState(song), MoveBook.mix(after: again.changes(.further), of: before))
        chat.undo(chat.turns[0].id)
        chat.clear()

        await chat.send(wish)
        await chat.send("no thanks")
        XCTAssertEqual(chat.turns[0].plan?.state, .declined)
        XCTAssertEqual(song, before)
    }

    func testOnlyFeelingsGetThreeWays() async {
        for message in ["something is missing", "it's boring", "too much going on", "surprise me"] {
            await chat.send(message)
            XCTAssertEqual(chat.turns.last?.plan?.ways ?? [], [], message)
        }
        for message in [wish, "mach eine Stimmung von Regen", "ambiente de lluvia", "une ambiance de pluie", "con un'atmosfera di pioggia", "um clima de chuva", "雨夜的感觉", "give it a rainy mood"] {
            await chat.send(message)
            XCTAssertEqual(chat.turns.last?.plan?.ways.count, 3, message)
        }
    }

    func testTheNameOfAWish() {
        XCTAssertEqual(MoveBook.name(of: "Make it feel like a rainy night in Lisbon."), "Rainy night in Lisbon")
        XCTAssertEqual(MoveBook.name(of: "un ambiente de lluvia"), "Lluvia")
        XCTAssertNil(MoveBook.name(of: "雨夜的感觉"))
        XCTAssertNil(MoveBook.name(of: "make it feel like the longest and slowest train ride there ever was"))
    }
}
