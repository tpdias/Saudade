import XCTest
@testable import LofiBossa

/// Talk's straight answers: what the app doesn't have, how the app works, and one question when a message is unclear.
@MainActor
final class ChatLimitTests: XCTestCase {
    private var folder: URL!
    private var model: ProjectViewModel!
    private var chat: SongChat!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-limits-\(UUID().uuidString)")
        let store = ProjectStore(root: folder)
        var project = store.create(style: .lofi)
        let song = try XCTUnwrap(DemoSongs.tutorialSong)
        let version = Version(number: 1, createdAt: .now, kind: .newTake(seed: 17), changedTracks: [], snapshot: song)
        project.versions = [version]
        project.currentVersionID = version.id
        store.update(project)
        model = ProjectViewModel(project: project, store: store, generator: FakeGeneratorClient())
        chat = SongChat(model: model, responder: nil, taste: TalkTaste(defaults: nil))
    }

    override func tearDown() async throws {
        model.teardown()
        chat = nil
        model = nil
        try? FileManager.default.removeItem(at: folder)
    }

    private func bundles() throws -> [(String, (String) -> String)] {
        try ["en", "de", "es", "fr", "it", "pt-BR", "zh-Hans"].map { language in
            let bundle = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
            return (language, { bundle.localizedString(forKey: $0, value: $0, table: nil) })
        }
    }

    func testWhatTheAppDoesntHave() {
        let cases: [(ChatLimit?, [String])] = [
            (.instrument(closest: .lead), ["add a saxophone", "can you add a flute?", "ein Saxophon bitte", "añade una trompeta", "ajoute un violon", "aggiungi un flauto", "põe um saxofone", "加一段萨克斯"]),
            (.instrument(closest: .keys), ["add an organ", "coloca uma sanfona"]),
            (.instrument(closest: .vibes), ["some bells please"]),
            (.voice, ["can you add vocals?", "add lyrics", "füg Gesang hinzu", "加人声"]),
            (.arrangement, ["add a drum fill before the chorus"]),
            (.genre, ["make it techno", "turn it into rock"]),
            (nil, ["more chorus on the guitar", "add a lead", "você pode deixar mais calmo?", "who is the singer?", "this rocks", "make the guitar sound like a violin", "softer drums", "fill the empty space"]),
        ]
        for (want, messages) in cases { for message in messages { XCTAssertEqual(ChatLimit.asked(in: message), want, message) } }
    }

    func testAMissingInstrumentGetsTheClosestAndChangesNothing() async {
        let song = model.project
        await chat.send("add a saxophone")
        let turn = chat.turns.last!
        XCTAssertTrue(turn.reply.contains(TrackID.lead.inlineTitle), turn.reply)
        XCTAssertEqual(turn.suggestions, [L("Add a lead")])
        XCTAssertEqual(model.project, song)
        await chat.send(turn.suggestions[0])
        XCTAssertEqual(chat.turns.last?.outcome.confirmation?.changes.map(\.track), [.lead])
    }

    func testTheRestOfTheMessageIsStillDone() async {
        let drums = model.project.currentSnapshot!.track(.drums).volume
        await chat.send("softer drums and add a saxophone")
        XCTAssertLessThan(model.project.currentSnapshot!.track(.drums).volume, drums)
        XCTAssertTrue(chat.turns.last!.said.count == 1, "and it says what it can't do")
    }

    func testQuestionsAboutTheApp() async {
        let cases: [(ChatHelp, [String])] = [
            (.export, ["how do I export this?", "how can I share it?", "wie kann ich das exportieren?", "¿cómo lo guardo?", "comment exporter ?", "come lo esporto?", "como eu salvo isso?", "怎么导出？"]),
            (.takes, ["where are my versions?"]), (.mixer, ["where is the mixer?"]), (.radio, ["what is the radio?"]), (.undo, ["how do I undo?"]), (.notes, ["how do I edit notes?"]),
        ]
        for (want, messages) in cases {
            for message in messages {
                await chat.send(message)
                XCTAssertEqual(chat.turns.last?.reply, want.answer.spoken, message)
            }
        }
        XCTAssertFalse(model.opensExport)
        await chat.send(L("Open Export"))
        XCTAssertTrue(model.opensExport)
    }

    func testABareInstrumentAsksWhatToDo() async {
        let bass = model.project.currentSnapshot!.track(.bass).volume
        await chat.send("bass")
        XCTAssertNotNil(chat.turns.last?.question)
        XCTAssertEqual(chat.turns.last?.choices, [L("Louder"), L("Softer"), L("New notes")])
        await chat.send(L("Softer"))
        XCTAssertLessThan(model.project.currentSnapshot!.track(.bass).volume, bass)
    }

    func testAChangeWithoutAnInstrumentAsksWhich() async {
        let guitar = model.project.currentSnapshot!.track(.guitar).volume
        await chat.send("softer")
        XCTAssertNotNil(chat.turns.last?.question)
        XCTAssertTrue(chat.turns.last!.choices.contains(TrackID.guitar.title))
        await chat.send(TrackID.guitar.title)
        XCTAssertEqual(model.project.currentSnapshot!.track(.guitar).volume, guitar - 0.2, accuracy: 0.001)
        XCTAssertNil(chat.turns.last?.question)
    }

    /// Another request instead of an answer is that request.
    func testAnOpenQuestionDoesntHoldTheChat() async {
        await chat.send("bass")
        await chat.send("add ocean waves")
        XCTAssertEqual(model.currentEffects.background.ambience, .ocean)
        await chat.send("louder")
        XCTAssertNotNil(chat.turns.last?.question, "the bass is no longer the subject")
    }

    func testEveryChipIsUnderstoodInEveryLanguage() throws {
        for (language, text) in try bundles() {
            let adds: [(String, TrackID)] = [("Add a lead", .lead), ("Add vibes", .vibes), ("Add keys", .keys)]
            for (key, track) in adds { XCTAssertEqual(OfflineChat.changes(from: text(key)), [ChatChange(action: .addTrack, track: track, direction: .set)], "\(language): \(text(key))") }
            for (key, action) in [("Louder", ChatAction.volume), ("Softer", .volume), ("New notes", .rewrite)] {
                XCTAssertEqual(OfflineChat.changes(from: text(key), about: .bass)?.map(\.action), [action], "\(language): \(text(key))")
            }
            for (key, action) in [("Louder: %@", ChatAction.volume), ("New notes: %@", .rewrite)] {
                for track in TrackID.allCases {
                    let name = text(track == .keys ? "Keys & Pads" : track.rawValue.capitalized)
                    let chip = text(key).replacingOccurrences(of: "%@", with: name)
                    let changes = OfflineChat.changes(from: chip)
                    XCTAssertEqual(changes?.map(\.action), [action], "\(language): \(chip)")
                    XCTAssertEqual(changes?.first?.track, track, "\(language): \(chip)")
                }
            }
        }
    }

    func testRemovingAPart() {
        XCTAssertEqual(OfflineChat.changes(from: "remove the vibes"), [ChatChange(action: .removeTrack, track: .vibes, direction: .set)])
        XCTAssertEqual(OfflineChat.changes(from: "take out the drums"), [ChatChange(action: .mute, track: .drums, direction: .off)])
        XCTAssertEqual(OfflineChat.changes(from: "tira o vinil"), [ChatChange(action: .vinyl, direction: .off)])
        XCTAssertEqual(OfflineChat.changes(from: "add reverb to the keys")?.map(\.action), [.reverb])
    }
}
