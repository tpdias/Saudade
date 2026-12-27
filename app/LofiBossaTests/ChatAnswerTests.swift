import XCTest
@testable import LofiBossa

/// Talk's answers: how a message is sorted, and that what is said comes from the song.
@MainActor
final class ChatAnswerTests: XCTestCase {
    private var folder: URL!
    private var model: ProjectViewModel!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-answers-\(UUID().uuidString)")
        let store = ProjectStore(root: folder)
        var project = store.create(style: .lofi)
        let song = try XCTUnwrap(DemoSongs.tutorialSong)
        let version = Version(number: 1, createdAt: .now, kind: .newTake(seed: 17), changedTracks: [], snapshot: song)
        project.versions = [version]
        project.currentVersionID = version.id
        store.update(project)
        model = ProjectViewModel(project: project, store: store, generator: FakeGeneratorClient())
    }

    override func tearDown() async throws {
        model.teardown()
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Sorting

    func testWordsTellAQuestionFromAChangeInEveryLanguage() {
        let cases: [(String, ChatKind, ChatTopic?)] = [
            ("make the drums softer", .change, nil), ("can you add rain?", .change, nil), ("what about softer drums?", .change, nil),
            ("I'm tired, make it slower", .change, nil), ("多一点混响", .change, nil), ("mais reverb no piano", .change, nil),
            ("what does more reverb do?", .question, .word), ("reverb?", .question, .word), ("what key is this", .question, .key),
            ("what does key mean?", .question, .word), ("why does it sound sad?", .question, .feeling),
            ("which chords are these", .question, .chords), ("when does the guitar come in?", .question, .entries),
            ("is anything repetitive?", .question, .repeats), ("can you hear the song?", .question, .hearing),
            ("what can you do?", .question, .help), ("how fast is it?", .question, .tempo),
            ("por que parece triste?", .question, .feeling), ("Was macht Leiern?", .question, .word),
            ("Quand la guitare entre ?", .question, .entries), ("quale tonalità è?", .question, .key),
            ("¿cuánto dura?", .question, .length), ("这首歌是什么调", .question, .key),
            ("something is missing", .plan, nil), ("surprise me", .plan, nil), ("how can I make the ending better", .plan, nil),
            ("I had a rough day", .mood, nil), ("good morning", .mood, nil), ("thanks", .mood, nil), ("estou cansado", .mood, nil),
        ]
        for (message, kind, topic) in cases {
            let route = ChatSort.byWords(message)
            XCTAssertEqual(route?.kind, kind, message)
            if let topic { XCTAssertEqual(route?.topic, topic, message) }
        }
        XCTAssertNil(ChatSort.byWords("turn it into a beach song"), "left to the model")
        XCTAssertEqual(ChatSort.byWords("when does the guitar come in?")?.track, .guitar)
    }

    func testSomeoneInDangerIsNotOfferedASongChange() {
        for message in ["I want to die", "quiero morir", "我不想活了"] {
            XCTAssertEqual(ChatSort.byWords(message)?.mood, .crisis, message)
        }
        XCTAssertEqual(ChatAnswers.answer(to: .crisis).suggestions, [])
    }

    /// Every chip an answer offers is understood without Apple Intelligence, in every language.
    func testTheChipsAreUnderstoodInEveryLanguage() throws {
        let changes: [(String, Set<ChatAction>)] = [("Slower, with rain", [.tempo, .background]), ("Calmer", [.busyness]), ("Warmer", [.warmth]),
                                                    ("Brighter", [.warmth]), ("Faster", [.tempo]), ("Slower", [.tempo])]
        let questions: [(String, ChatTopic)] = [("Which chords are these?", .chords), ("When is it fullest?", .moments), ("What does wobble do?", .word)]
        for language in ["en", "de", "es", "fr", "it", "pt-BR", "zh-Hans"] {
            let bundle = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
            func text(_ key: String) -> String { bundle.localizedString(forKey: key, value: key, table: nil) }
            for (key, actions) in changes {
                XCTAssertEqual(ChatSort.byWords(text(key))?.kind, .change, "\(language): \(text(key))")
                XCTAssertEqual(OfflineChat.changes(from: text(key)).map { Set($0.map(\.action)) }, actions, "\(language): \(text(key))")
            }
            for (key, topic) in questions { XCTAssertEqual(ChatSort.byWords(text(key))?.topic, topic, "\(language): \(text(key))") }
        }
    }

    // MARK: Answers

    private func ask(_ message: String) async -> SongChat.Turn {
        let chat = SongChat(model: model, responder: nil)
        await chat.send(message)
        return chat.turns.last!   // the song's earlier messages come first
    }

    func testAnswersComeFromTheSong() async {
        let before = model.project
        let key = await ask("why does it sound sad?")
        XCTAssertTrue(key.reply.contains("A minor") && key.reply.contains("72"), key.reply)
        XCTAssertTrue(key.blocks.contains { if case .chords(let c) = $0 { !c.isEmpty } else { false } })

        let guitar = await ask("when does the guitar come in?")
        guard case .says(.band(.guitar), let text, let at)? = guitar.blocks.first else { return XCTFail("\(guitar.blocks)") }
        XCTAssertEqual(text, "I don’t come in until 0:14.")
        XCTAssertEqual(at ?? 0, 14.34, accuracy: 0.01)

        let word = await ask("what does wobble do?")
        XCTAssertEqual(word.blocks, [.says(.producer, GlossaryTerm.wobble.meaning), .lesson(.wobble)])
        let unknown = await ask("who is the singer?")
        XCTAssertTrue(unknown.reply.hasPrefix("The notes can’t tell"), unknown.reply)
        XCTAssertEqual(model.project, before, "an answer changes nothing")
    }

    func testAtMostTwoOfTheBandSpeak() {
        let late: [SongEars.Fact] = [.entersLate(.guitar, at: 8), .entersLate(.bass, at: 9), .entersLate(.drums, at: 10)]
        XCTAssertEqual(ChatAnswers.band(late).blocks.count, 2)
    }

    func testWithoutASongWordsAreStillExplained() async {
        model = ProjectViewModel(project: model.store.create(style: .lofi), store: model.store, generator: FakeGeneratorClient())
        let word = await ask("what is reverb?")
        XCTAssertEqual(word.reply, GlossaryTerm.reverb.meaning)
        let key = await ask("what key is this?")
        XCTAssertTrue(key.reply.hasPrefix("Write a take first"))
    }

    // MARK: Hearing it another way

    func testALessonIsHeardButNeverSaved() {
        let before = model.project, song = model.displayedSnapshot!
        let mix = MixState(song)
        model.hearInTalk(mix.setting(\.warmth, to: 0))
        XCTAssertEqual(model.heard(song).effects.warmth, 0)
        XCTAssertEqual(model.heard(song).tracks.map(\.notes), song.tracks.map(\.notes))
        XCTAssertEqual(model.project, before)
        // Any change to the mix is heard at once.
        model.setVolume(0.3, for: .bass)
        XCTAssertNil(model.talkMix)
        let loads = model.audioLoadCount
        model.hearInTalk(mix.setting(\.wobble, to: 0.9))
        XCTAssertEqual(model.audioLoadCount, loads + 1, "wobble is written into the song")
        model.hearInTalk(nil)
        XCTAssertEqual(model.heard(model.displayedSnapshot!), model.displayedSnapshot!)
    }
}

/// The on-device model itself, so slow: outside the Quick plan. Skipped without Apple Intelligence.
@MainActor
final class ChatModelTests: XCTestCase {
    /// What people say, sorted by the words and the model together, as Talk does.
    func testTheModelAndTheWordsSortNineInTen() async throws {
        try XCTSkipUnless(SongIdeaModel.isAvailable)
        let cases: [(String, ChatKind)] = [
            ("make the drums softer", .change), ("less piano please", .change), ("mute the guitar", .change), ("rewrite the bass and add rain", .change),
            ("deixa a bateria mais suave", .change), ("can you make it faster?", .change), ("turn the bass up", .change), ("drop the vinyl noise", .change),
            ("más lluvia", .change), ("etwas langsamer bitte", .change), ("give the piano some echo", .change), ("a tiny bit more reverb", .change),
            ("plus de basse", .change), ("钢琴大声一点", .change), ("togli il rumore del vinile", .change),
            ("make it feel like 3am after a party", .plan), ("surprise me", .plan), ("something is missing", .plan), ("it's boring", .plan),
            ("too much going on", .plan), ("turn it into a beach song", .plan), ("how can I make the ending better", .plan),
            ("what should I do next?", .plan), ("it sounds flat", .plan), ("I want it to feel like a train ride", .plan), ("make it special", .plan),
            ("falta algo", .plan), ("mach es interessanter", .plan), ("give it a rainy café feeling", .plan), ("it needs more life", .plan),
            ("what does wobble do?", .question), ("why does it sound sad?", .question), ("which chords are these", .question),
            ("por que parece triste?", .question), ("what key is this?", .question), ("who is singing?", .question), ("when do the drums start?", .question),
            ("is the bass too busy?", .question), ("wie lang ist der Song?", .question), ("c'est quoi le groove ?", .question),
            ("how does this app work?", .question), ("tell me about the guitar part", .question), ("explain reverb", .question),
            ("I'm wondering what the tempo is", .question), ("这首歌有多长？", .question),
            ("I had a rough day", .mood), ("good morning", .mood), ("I'm studying for an exam", .mood), ("I can't sleep", .mood), ("thanks, I love it", .mood),
            ("my cat died", .mood), ("I got the job", .mood), ("estou cansado", .mood), ("ich bin so gestresst", .mood), ("hey there", .mood),
            ("j'ai passé une mauvaise journée", .mood), ("sono felice oggi", .mood), ("我今天很累", .mood), ("feeling a bit lost", .mood), ("it's my birthday", .mood),
        ]
        let responder = ModelChatResponder()
        var wrong: [String] = [], asked = 0
        let clock = ContinuousClock(), start = clock.now
        for (message, kind) in cases {
            var route = ChatSort.byWords(message)
            let byWords = route != nil
            if route == nil { route = await responder.sort(message); asked += 1 }
            if route?.kind != kind { wrong.append("\(message) → \(route?.kind.rawValue ?? "nothing")\(byWords ? " (words)" : "")") }
        }
        let report = "\(cases.count - wrong.count) of \(cases.count) right, \(asked) by the model in \(clock.now - start). Wrong: \(wrong)"
        let attachment = XCTAttachment(string: report)
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertGreaterThanOrEqual(Double(cases.count - wrong.count) / Double(cases.count), 0.9, report)
    }
}
