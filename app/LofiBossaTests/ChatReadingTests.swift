import XCTest
@testable import LofiBossa

/// The words first: what they say completely is done at once, and shown while typing.
@MainActor
final class ChatReadingTests: XCTestCase {
    /// Answers when told to, and keeps what it was asked.
    private final class SlowResponder: ChatResponding {
        var asked: [String] = []
        var answer = ChatReply(reply: "")
        var isOpen = false
        func reply(to message: String, song: String, earlier: [String]) async throws -> ChatReply {
            asked.append(message)
            while !isOpen { try await Task.sleep(for: .milliseconds(2)) }
            return answer
        }
        func sort(_ message: String) async -> ChatRoute? { ChatRoute(kind: .change) }
        func prewarm() {}
    }

    private var folder: URL!
    private var model: ProjectViewModel!
    private var responder: SlowResponder!
    private var chat: SongChat!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-reading-\(UUID().uuidString)")
        let store = ProjectStore(root: folder)
        var project = store.create(style: .lofi)
        let version = Version(number: 1, createdAt: .now, kind: .newTake(seed: 17), changedTracks: [], snapshot: try XCTUnwrap(DemoSongs.tutorialSong))
        project.versions = [version]
        project.currentVersionID = version.id
        store.update(project)
        model = ProjectViewModel(project: project, store: store, generator: FakeGeneratorClient())
        responder = SlowResponder()
        chat = SongChat(model: model, responder: responder, taste: TalkTaste(defaults: nil), modelReady: { true })
        model.chat = chat
    }

    override func tearDown() async throws {
        model.teardown()
        chat = nil
        model = nil
        try? FileManager.default.removeItem(at: folder)
    }

    private var song: SongSnapshot { model.project.currentSnapshot! }
    private var last: SongChat.Turn { chat.turns.last! }

    // MARK: Reading

    func testPlainMessagesNeedNoModel() {
        let plain = ["softer drums", "make the drums a bit softer", "batterie plus douce", "Schlagzeug leiser bitte", "mute the guitar", "turn the bass up", "钢琴大声一点",
                     "louder piano and softer drums", "louder piano and add rain", "faster", "more reverb on the piano", "turn the vinyl down", "take out the vinyl",
                     "más lento", "ajoute de la pluie", "togli il vinile", "adiciona chuva", "加点雨声", "füg Regen hinzu", "rewrite the bass", "make it longer", "warmer please"]
        for message in plain { XCTAssertTrue(ChatReading(message).isComplete, "\(message): \(ChatReading(message))") }
        let unclear = ["softer drums with more swing", "drums way too loud and the keys kinda harsh", "softer", "softer drums but dreamy", "don't make the drums softer",
                       "softer drums like a heartbeat", "why is the drum softer?", "drums", "piano like a harp", "less rain-soaked piano, more sun"]
        for message in unclear { XCTAssertFalse(ChatReading(message).isComplete, "\(message): \(ChatReading(message))") }
    }

    func testTakingOutIsNoneOfIt() {
        for message in ["take out the vinyl", "remove the vinyl", "get rid of the vinyl", "no vinyl", "entferne das Vinyl", "togli il vinile", "tira o vinil", "去掉黑胶"] {
            XCTAssertEqual(OfflineChat.changes(from: message)?.map(\.direction), [.off], message)
        }
    }

    func testARequestIsSharedByTheInstrumentsNamedWithIt() {
        for message in ["softer drums and bass", "make the drums and the bass softer", "drums and bass softer", "Schlagzeug und Bass leiser", "batería y bajo más suave", "鼓和贝斯小声一点"] {
            let changes = OfflineChat.changes(from: message) ?? []
            XCTAssertEqual(Set(changes.compactMap(\.track)), [.drums, .bass], message)
            XCTAssertEqual(Set(changes.map(\.action)), [.volume], message)
            XCTAssertTrue(changes.allSatisfy { $0.direction == .less }, message)
        }
        XCTAssertEqual(OfflineChat.changes(from: "softer drums and add rain")?.count, 2)
    }

    func testWhatIsLeftForTheModelKeepsItsOwnWords() {
        let reading = ChatReading("Batteria più piano, e la chitarra più sognante")
        XCTAssertEqual(reading.changes.map(\.track), [.drums])
        XCTAssertEqual(reading.rest, ["la chitarra più sognante"])
    }

    // MARK: Each change when it is ready

    func testThePlainHalfIsDoneWhileTheRestIsWorkedOut() async throws {
        model.setVolume(0.8, for: .drums)
        let task = Task { await chat.send("softer drums, add rain, and the guitar dreamier") }
        for _ in 0..<500 where responder.asked.isEmpty { try await Task.sleep(for: .milliseconds(2)) }
        XCTAssertEqual(responder.asked, ["the guitar dreamier"], "only what is left")
        XCTAssertTrue(chat.isThinking)
        XCTAssertEqual(last.waiting, "the guitar dreamier")
        XCTAssertEqual(last.blocks, [.changes])
        XCTAssertEqual(song.track(.drums).volume, 0.6, accuracy: 0.001)
        XCTAssertFalse(chat.canAdjust(last), "not before all of it is there")
        responder.answer = ChatReply(reply: "", changes: [ChatChange(action: .reverb, track: .guitar), ChatChange(action: .volume, track: .drums, direction: .less)])
        responder.isOpen = true
        await task.value
        XCTAssertEqual(last.state, .answered)
        XCTAssertNil(last.waiting)
        XCTAssertEqual(last.outcome.made.map(\.action), [.volume, .background, .reverb], "one card, and nothing twice")
        XCTAssertEqual(song.track(.drums).volume, 0.6, accuracy: 0.001)
        chat.undo(last.id)
        XCTAssertEqual(song.track(.drums).volume, 0.8, accuracy: 0.001, "one Undo for both halves")
        XCTAssertFalse(last.outcome.made.isEmpty)
    }

    func testUndoneWhileWaitingTheRestIsDropped() async throws {
        let before = song.track(.guitar).effects
        let task = Task { await chat.send("softer drums and the guitar dreamier") }
        for _ in 0..<500 where responder.asked.isEmpty { try await Task.sleep(for: .milliseconds(2)) }
        chat.undo(last.id)
        responder.answer = ChatReply(reply: "", changes: [ChatChange(action: .reverb, track: .guitar)])
        responder.isOpen = true
        await task.value
        XCTAssertEqual(song.track(.guitar).effects, before)
        XCTAssertTrue(last.isUndone)
        XCTAssertFalse(chat.isThinking)
    }

    func testWhatNobodyUnderstoodIsSaid() async {
        responder.isOpen = true
        await chat.send("softer drums and the guitar like a harp")
        XCTAssertEqual(last.outcome.applied.map(\.kind), [.mix, .skipped])
        XCTAssertEqual(last.outcome.applied.last?.after, L("Not understood"))
        XCTAssertTrue(last.canUndo)
    }

    func testAPlaceBelongsToItsOwnClause() async throws {
        let guitar = song.track(.guitar).notes
        await chat.send("softer drums, add rain, and the guitar softer at the end")
        XCTAssertTrue(responder.asked.isEmpty)
        XCTAssertEqual(last.outcome.made.map(\.action), [.volume, .background, .volume])
        XCTAssertEqual(last.outcome.made.map { $0.asked != nil }, [false, false, true])
        XCTAssertNotEqual(song.track(.guitar).notes, guitar)
        chat.undo(last.id)
        XCTAssertEqual(song.track(.guitar).notes.map(\.velocity), guitar.map(\.velocity))
        XCTAssertFalse(model.currentEffects.background.ambience == .rain && last.canUndo)
    }

    // MARK: While typing

    func testTheLineSaysWhatWillHappen() async throws {
        XCTAssertEqual(chat.understood("softer drums").map { $0.words(in: model) }, ["\(TrackID.drums.title), \(L("Softer").lowercased())"])
        let part = try XCTUnwrap(chat.understood("bass a bit quieter at the end").first)
        XCTAssertNotNil(part.part)
        XCTAssertEqual(part.words(in: model), "\(TrackID.bass.title) \(model.label(part.part!)), \(L("A little softer").lowercased())")
        for unsure in ["", "so", "softer", "what key is this in?", "add a saxophone", "something is missing", "make it feel like Lisbon", "dreamier guitar", "drums at the", "undo", "louder vibes"] {
            XCTAssertEqual(chat.understood(unsure), [], unsure)
        }
        // And then that is what is done.
        for message in ["softer drums", "add rain", "louder guitar and softer bass", "slower", "mute the piano", "bass a bit quieter at the end", "softer in the first half", "warmer", "take out the vinyl"] {
            let said = chat.understood(message)
            XCTAssertFalse(said.isEmpty, message)
            await chat.send(message)
            XCTAssertEqual(last.outcome.applied.map(\.action), said.map(\.action), message)
            XCTAssertEqual(last.outcome.applied.map(\.track), said.map(\.track), message)
            XCTAssertEqual(last.outcome.applied.map { $0.asked?.part }, said.map(\.part), message)
        }
        XCTAssertTrue(responder.asked.isEmpty)
    }

    func testTheSelectedSectionIsInTheLine() {
        model.selectSection(track: .piano, from: 8, to: 16)
        XCTAssertEqual(chat.understood("softer piano").first?.part, 8...16)
        XCTAssertNil(chat.understood("softer drums").first?.part)
    }

    func testReadingIsQuickEnoughToTypeWith() {
        let clock = ContinuousClock()
        let time = clock.measure { for _ in 0..<10 { _ = chat.understood("make the bass a bit quieter at the end and add some rain") } }
        XCTAssertLessThan(time / 10, .milliseconds(60), "\(time / 10)")
        print("READING \(time / 10)")
    }

    /// Said completely by the words, so done without the model, which knows only the instruments' sounds.
    @MainActor
    func testASoundForTheWholeBandIsReadCompletely() {
        for (message, sound) in [("Make the band sound like an old tape", "Old Tape"), ("make everyone sound like a synth", "Synth"), ("retro band", "Retro")] {
            let reading = ChatReading(message)
            XCTAssertTrue(reading.isComplete, "\(message): \(reading)")
            XCTAssertEqual(reading.changes.map(\.bandSound?.name), [sound], message)
        }
        XCTAssertEqual(ChatReading("make the band sound like a synth and add rain").changes.count, 2)
        XCTAssertFalse(ChatReading("make the band sound like a synth with more reverb").isComplete, "the reverb isn't lost")
    }
}
