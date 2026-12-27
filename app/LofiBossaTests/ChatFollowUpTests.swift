import XCTest
@testable import LofiBossa

/// Talk's follow-ups: what a short remark points back to, and that the song moves the right way.
@MainActor
final class ChatFollowUpTests: XCTestCase {
    private var folder: URL!
    private var model: ProjectViewModel!
    private var chat: SongChat!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-follow-\(UUID().uuidString)")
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

    private func volume(_ track: TrackID) -> Double { model.project.currentSnapshot!.track(track).volume }

    // MARK: Reading

    private func read(_ message: String, plan: Bool = false) -> ChatFollowUp? {
        var context = ChatFollowUp.Context(tracks: [.drums], hasChange: true)
        if plan {
            context.plan = [ChatMove(id: "a", title: "More reverb", changes: [ChatChange(action: .reverb)], themes: []),
                            ChatMove(id: "b", title: "Softer drums", changes: [ChatChange(action: .volume, track: .drums, direction: .less)], themes: []),
                            ChatMove(id: "c", title: "Add rain", changes: [ChatChange(action: .background)], themes: [])]
            context.hasChange = false
        }
        return ChatFollowUp.byWords(message, after: context)
    }

    func testRemarksInEveryLanguage() {
        let little = ChatFollowUp.more(little: true), more = ChatFollowUp.more(little: false)
        let cases: [(ChatFollowUp, [String])] = [
            (little, ["a bit more", "just a little more please", "noch ein bisschen mehr", "un poco más", "encore un peu plus", "ancora un po' di più", "mais um pouco", "再多一点"]),
            (more, ["more", "not enough", "Even more!", "I barely hear a difference", "mehr", "más", "pas assez", "non basta", "ainda mais", "还不够"]),
            (.tooMuch, ["no, too much", "that's way too much", "too far", "a bit extreme", "a bit less", "the drums, too much", "zu viel", "das ist zu viel", "demasiado", "c'est trop", "è troppo", "é demais", "太多了"]),
            (.putBack, ["actually put it back", "undo", "I liked it before", "go back", "mach es wie vorher", "como estaba", "remets comme avant", "come prima", "desfaz isso", "改回来", "恢复原样"]),
            (.same([.bass]), ["now do the same to the bass", "and the bass", "the bass too", "can you do the same thing on the bass?", "der Bass auch", "y el bajo también", "la même chose pour la basse", "anche il basso", "faz o mesmo com o baixo", "贝斯也一样"]),
            (.whatChanged, ["which one did you change?", "what did we change so far?", "what's different now?", "was hast du geändert?", "¿qué cambiaste?", "qu'est-ce qui a changé ?", "cosa hai cambiato?", "o que mudou?", "改了什么？"]),
            (.why, ["why?", "why did you do that?", "why did you suggest that?", "warum hast du das gemacht?", "¿por qué?", "pourquoi ?", "perché?", "por que você fez isso?", "为什么？"]),
            (.unsure, ["hmm", "Hmm...", "not sure", "tja", "bof", "boh", "嗯"]),
        ]
        for (want, messages) in cases { for message in messages { XCTAssertEqual(read(message), want, message) } }
    }

    func testWhatStandsAloneIsNotARemark() {
        for message in ["a bit more reverb", "add rain", "louder bass", "less drums", "more drums", "undo and add rain", "what key is this in?", "why does it sound sad?",
                        "too much going on", "I'm tired", "bass", "make it happier", "no more", "no más", "is the bass the same?", "rewrite the piano", "bring the drums back"] {
            XCTAssertNil(read(message), message)
        }
        for message in ["a bit more", "too much", "why?", "yes", "the bass too"] {
            XCTAssertNil(ChatFollowUp.byWords(message, after: .init()), "nothing came before: \(message)")
        }
    }

    func testAnswersToAPlan() {
        let cases: [(ChatFollowUp?, [String])] = [
            (.pick([1], keep: false), ["I don't like the second idea", "not the second one", "skip number 2", "without the drums", "ohne das zweite", "la segunda no", "pas la deuxième", "senza la seconda", "sem a segunda", "不要第二个"]),
            (.pick([2], keep: false), ["not the last one", "leave out the rain"]),
            (.pick([0], keep: true), ["just the first one", "only the first", "do the first one", "nur das erste", "solo la primera", "só a primeira"]),
            (.yes, ["yes", "ok, do it", "Sounds good!", "ja", "sí", "oui", "va bene", "pode ser", "好的"]),
            (.no, ["no", "no thanks", "nein danke", "non merci", "não", "算了"]),
            (nil, ["the second half is boring", "louder bass", "what is the second one?"]),
        ]
        for (want, messages) in cases { for message in messages { XCTAssertEqual(read(message, plan: true), want, message) } }
    }

    func testTheChipsAreUnderstoodInEveryLanguage() throws {
        for language in ["en", "de", "es", "fr", "it", "pt-BR", "zh-Hans"] {
            let bundle = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
            for (key, want) in [("A bit more", ChatFollowUp.more(little: true)), ("Too much", .tooMuch), ("Put it back", .putBack)] {
                let text = bundle.localizedString(forKey: key, value: key, table: nil)
                XCTAssertEqual(read(text), want, "\(language): \(text)")
            }
        }
    }

    // MARK: The conversations that went wrong

    func testSofterThenMoreThenTooMuchThenTheBassThenBack() async {
        let drums = volume(.drums), bass = volume(.bass)
        await chat.send("softer drums")
        XCTAssertEqual(volume(.drums), drums - 0.2, accuracy: 0.001)
        await chat.send("a bit more")
        XCTAssertEqual(volume(.drums), drums - 0.3, accuracy: 0.001)
        await chat.send("no, too much")
        XCTAssertEqual(volume(.drums), drums - 0.15, accuracy: 0.011, "halfway back to where it began")
        let now = volume(.drums)
        await chat.send("now do the same to the bass")
        XCTAssertEqual(volume(.bass), bass - (drums - now), accuracy: 0.001)
        XCTAssertEqual(chat.turns.last?.outcome.applied.count, 1, "once")
        XCTAssertEqual(volume(.drums), now)
        await chat.send("actually put it back")
        XCTAssertEqual(volume(.bass), bass)
        XCTAssertEqual(volume(.drums), now, "only the last change")
    }

    func testTooMuchEndsWhereItBegan() async {
        let drums = volume(.drums)
        await chat.send("softer drums")
        for _ in 0..<5 { await chat.send("too much") }
        XCTAssertEqual(volume(.drums), drums, accuracy: 0.001)
    }

    func testATempoAndAnInstrumentsToneGoOnToo() async {
        let tempo = model.displayedTempo!
        await chat.send("faster")
        await chat.send("too much")
        XCTAssertEqual(model.project.tempo!, tempo + 4, accuracy: 0.6)
        await chat.send("less treble on the piano")
        let tone = model.value(of: .high, for: .piano)
        XCTAssertLessThan(tone, 0)
        await chat.send("more")
        XCTAssertLessThan(model.value(of: .high, for: .piano), tone)
    }

    func testEvenSofterIsAboutTheSameInstrument() async {
        let drums = volume(.drums)
        await chat.send("softer drums")
        await chat.send("even softer")
        XCTAssertEqual(volume(.drums), drums - 0.4, accuracy: 0.001)
    }

    func testTooMuchOfASwitchTakesItBack() async {
        await chat.send("mute the guitar")
        await chat.send("too much")
        XCTAssertFalse(model.project.currentSnapshot!.track(.guitar).isMuted)
    }

    func testWhatChangedIsReadFromTheChanges() async {
        await chat.send("what did we change so far?")
        XCTAssertEqual(chat.turns.last?.reply, L("Nothing in the song has changed in this chat."))
        let before = ChatApplier.pct(volume(.drums))
        await chat.send("softer drums")
        await chat.send("a bit more")
        await chat.send("less vinyl")
        await chat.send("undo")
        let song = model.project
        await chat.send("which one did you change?")
        let reply = chat.turns.last!.reply
        XCTAssertTrue(reply.contains("\(before) → \(ChatApplier.pct(volume(.drums)))"), reply)
        XCTAssertFalse(reply.contains("Vinyl"), "taken back: \(reply)")
        await chat.send("why did you do that?")
        XCTAssertTrue(chat.turns.last!.reply.contains("a bit more"), chat.turns.last!.reply)
        XCTAssertEqual(model.project, song, "an answer changes nothing")
    }

    func testAPlanTakesAnswersInWords() async throws {
        await chat.send("something is missing")
        let plan = try XCTUnwrap(chat.turns.last?.plan), song = model.project
        await chat.send("I don't like the second idea")
        let next = try XCTUnwrap(chat.turns.last?.plan)
        XCTAssertFalse(next.moves.contains(plan.moves[1]))
        XCTAssertTrue(next.moves.contains(plan.moves[0]))
        for move in next.moves where !plan.moves.contains(move) { XCTAssertFalse(move.themes.isDisjoint(with: plan.themes), "\(move.id) doesn’t fit the wish") }
        XCTAssertEqual(chat.turns.count(where: { $0.plan?.state == .offered }), 1)
        XCTAssertEqual(model.project, song)
        await chat.send("why did you suggest that?")
        XCTAssertFalse(chat.turns.last!.reply.isEmpty)
        XCTAssertFalse(chat.turns.last!.reply.contains("A minor"), chat.turns.last!.reply)
        await chat.send("just the first one")
        let done = try XCTUnwrap(chat.turns.first { $0.plan?.state == .done })
        XCTAssertEqual(done.plan?.chosen.count, 1)
        XCTAssertTrue(done.canUndo)
    }

    func testYesAndNoAnswerAQuestion() async {
        let responder = FakeChatResponder()
        responder.next = .success(ChatReply(reply: "", changes: [ChatChange(action: .removeTrack, track: .keys, direction: .set)]))
        let chat = SongChat(model: model, responder: responder, taste: TalkTaste(defaults: nil), modelReady: { true })
        await chat.send("take the keys out")
        XCTAssertNotNil(chat.turns[0].outcome.confirmation)
        await chat.send("no")
        XCTAssertNil(chat.turns[0].outcome.confirmation)
        XCTAssertTrue(model.project.currentSnapshot!.hasTrack(.keys))
        await chat.send("take the keys out")
        await chat.send("yes")
        XCTAssertFalse(model.project.currentSnapshot!.hasTrack(.keys))
        XCTAssertEqual(responder.calls, 2, "yes and no never reach the model")
    }

    func testTheModelCannotMoveAKnobTwice() async {
        let responder = FakeChatResponder(), bass = volume(.bass)
        let change = ChatChange(action: .volume, track: .bass, direction: .less)
        responder.next = .success(ChatReply(reply: "", changes: [change, change, change]))
        let chat = SongChat(model: model, responder: responder, taste: TalkTaste(defaults: nil), modelReady: { true })
        await chat.send("quieter bass")
        XCTAssertEqual(volume(.bass), bass - 0.2, accuracy: 0.001)
    }

    func testAskingPolitelyIsARequest() {
        XCTAssertEqual(ChatSort.byWords("can you make it happier then?")?.kind, .plan)
        XCTAssertNil(ChatSort.byWords("could you do something about the piano?"))
        XCTAssertEqual(ChatSort.byWords("can you tell me what key this is?")?.topic, .key)
        XCTAssertEqual(ChatSort.byWords("can you hear the song?")?.topic, .hearing)
        XCTAssertEqual(OfflineChat.changes(from: "too much reverb"), [ChatChange(action: .reverb, direction: .less)])
        XCTAssertEqual(OfflineChat.changes(from: "the drums are too loud"), [ChatChange(action: .volume, track: .drums, direction: .less)])
        XCTAssertEqual(OfflineChat.changes(from: "bass is too quiet"), [ChatChange(action: .volume, track: .bass, direction: .more)])
    }
}
