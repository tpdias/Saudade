import XCTest
@testable import LofiBossa

/// A scripted chat model: returns (or throws) what the test sets.
@MainActor
final class FakeChatResponder: ChatResponding {
    var next: Result<ChatReply, Error> = .success(ChatReply(reply: ""))
    var song: String?
    var earlier: [String] = []
    var calls = 0
    func reply(to message: String, song: String, earlier: [String]) async throws -> ChatReply {
        calls += 1
        self.song = song
        self.earlier = earlier
        return try next.get()
    }
    func prewarm() {}
}

/// Talk to your song: the keyword matcher, how changes are applied, the turns, and Undo.
@MainActor
final class ChatTests: XCTestCase {
    private var folder: URL!
    private var store: ProjectStore!
    private var generator: FakeGeneratorClient!
    private var model: ProjectViewModel!
    private var responder: FakeChatResponder!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-chat-\(UUID().uuidString)")
        store = ProjectStore(root: folder)
        generator = FakeGeneratorClient()
        var project = store.create(style: .lofi)
        project.lengthSeconds = 20
        store.update(project)
        model = ProjectViewModel(project: project, store: store, generator: generator)
        responder = FakeChatResponder()
    }

    override func tearDown() async throws {
        model.teardown()
        model = nil   // XCTest keeps this test until the run ends: its engine would play on
        try? FileManager.default.removeItem(at: folder)
    }

    private func waitUntilIdle() async {
        for _ in 0..<400 where model.isGeneratorBusy { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func generate() async {
        model.pinSeed(1)
        model.generate()
        for _ in 0..<400 where model.isGeneratorBusy || model.project.currentSnapshot == nil {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    private func chat(modelReady: Bool = true) -> SongChat {
        SongChat(model: model, responder: responder, modelReady: { modelReady })
    }

    private func track(_ id: TrackID) -> Track? { model.project.currentSnapshot?.tracks.first { $0.id == id } }

    // MARK: Keywords

    func testKeywordsSplitAMessageIntoItsRequests() {
        XCTAssertEqual(OfflineChat.changes(from: "Softer drums and add some rain"), [
            ChatChange(action: .volume, track: .drums, direction: .less),
            ChatChange(action: .background, direction: .set, value: "rain"),
        ])
        XCTAssertEqual(OfflineChat.changes(from: "a bit slower"), [ChatChange(action: .tempo, direction: .less, amount: .little)])
        XCTAssertEqual(OfflineChat.changes(from: "rewrite the bass"), [ChatChange(action: .rewrite, track: .bass, direction: .set)])
        XCTAssertEqual(OfflineChat.changes(from: "Undo")?.first?.action, .undo)
        XCTAssertEqual(OfflineChat.changes(from: "no rain")?.first, ChatChange(action: .background, direction: .off))
        XCTAssertEqual(OfflineChat.changes(from: "less vinyl"), [ChatChange(action: .vinyl, direction: .less)])
        XCTAssertEqual(OfflineChat.changes(from: "make it longer")?.first?.action, .extend)
        XCTAssertEqual(OfflineChat.changes(from: "mute the guitar"), [ChatChange(action: .mute, track: .guitar, direction: .off)])
        XCTAssertNil(OfflineChat.changes(from: "hello there"))
    }

    func testKeywordsInEveryLanguage() {
        let cases: [(String, ChatAction, TrackID?)] = [
            ("Schlagzeug leiser", .volume, .drums),
            ("más lento, por favor", .tempo, nil),
            ("ajoute de la pluie", .background, nil),
            ("più veloce", .tempo, nil),
            ("bateria mais baixo", .volume, .drums),
            ("鼓小声一点", .volume, .drums),
            ("reescribe el bajo", .rewrite, .bass),
        ]
        for (text, action, track) in cases {
            let first = OfflineChat.changes(from: text)?.first
            XCTAssertEqual(first?.action, action, text)
            XCTAssertEqual(first?.track, track, text)
        }
    }

    // MARK: Applying

    func testMixChangesAreMadeAtOnceAndReported() async {
        await generate()
        let drums = track(.drums)!.volume
        let outcome = ChatApplier.apply([ChatChange(action: .volume, track: .drums, direction: .less),
                                         ChatChange(action: .background, direction: .set, value: "rain")], to: model)
        XCTAssertEqual(track(.drums)!.volume, ((drums - 0.2) * 100).rounded() / 100, accuracy: 0.001)
        XCTAssertEqual(model.currentEffects.background.ambience, .rain)
        XCTAssertEqual(outcome.made.map(\.kind), [.mix, .mix])
        XCTAssertEqual(outcome.made[0].after, ChatApplier.pct(track(.drums)!.volume))
        XCTAssertEqual(outcome.made[1].after, Ambience.rain.title)
        XCTAssertFalse(outcome.heardInNextTake)
    }

    func testAmountsAreClampedToTheirRange() async {
        await generate()
        model.setTempo(136)
        let out = ChatApplier.apply([ChatChange(action: .tempo, direction: .more, amount: .lot)], to: model)
        XCTAssertEqual(model.project.tempo, Project.tempoRange.upperBound)
        XCTAssertEqual(out.made.first?.kind, .setting)
        XCTAssertTrue(out.heardInNextTake)
        for _ in 0..<5 { _ = ChatApplier.apply([ChatChange(action: .volume, track: .bass, direction: .less, amount: .lot)], to: model) }
        XCTAssertEqual(track(.bass)!.volume, 0)
        XCTAssertEqual(ChatApplier.step(0.9, ChatChange(action: .vinyl, direction: .set, value: "40")), 0.4)
        XCTAssertEqual(ChatApplier.step(0.3, ChatChange(action: .vinyl, direction: .off)), 0)
    }

    func testChangesThatCantBeMadeAreSkippedWithAReason() async {
        let before = ChatApplier.apply([ChatChange(action: .rewrite, track: .bass, direction: .set)], to: model)
        XCTAssertEqual(before.applied.first?.kind, .skipped)
        XCTAssertTrue(before.made.isEmpty)
        await generate()
        let out = ChatApplier.apply([ChatChange(action: .volume, direction: .less),
                                     ChatChange(action: .volume, track: .vibes, direction: .less),
                                     ChatChange(action: .key, direction: .set, value: "banana")], to: model)
        XCTAssertEqual(out.applied.map(\.kind), [.skipped, .skipped, .skipped])
        XCTAssertTrue(out.applied.allSatisfy { $0.after?.isEmpty == false })
    }

    func testMixChangesAreSkippedWhileAnOlderVersionPlays() async {
        await generate()
        let older = model.project.versions[0]
        await generate()
        let current = model.project.currentSnapshot
        model.listen(to: older)
        let out = ChatApplier.apply([ChatChange(action: .volume, track: .bass, direction: .less, amount: .lot),
                                     ChatChange(action: .vinyl, direction: .more),
                                     ChatChange(action: .background, direction: .set, value: "rain")], to: model)
        XCTAssertEqual(out.applied.map(\.kind), [.skipped, .skipped, .skipped])
        XCTAssertEqual(out.applied.map(\.after), Array(repeating: model.mixBlocker, count: 3))
        XCTAssertEqual(model.project.currentSnapshot, current)
    }

    func testKeysAndModes() {
        XCTAssertEqual(ChatApplier.key(for: ChatChange(action: .key, direction: .set, value: "A minor"), from: nil), "A minor")
        XCTAssertEqual(ChatApplier.key(for: ChatChange(action: .key, direction: .set, value: "Bb"), from: "C minor"), "A# minor")
        XCTAssertEqual(ChatApplier.key(for: ChatChange(action: .key, direction: .set, value: "f#"), from: nil), "F# major")
        XCTAssertEqual(ChatApplier.key(for: ChatChange(action: .mode, direction: .set, value: "minor"), from: "D major"), "D minor")
        XCTAssertNil(ChatApplier.key(for: ChatChange(action: .key, direction: .set, value: "H"), from: nil))
    }

    func testBigChangesWaitForATap() async {
        await generate()
        let versions = model.project.versions.count
        let out = ChatApplier.apply([ChatChange(action: .style, direction: .set, value: "bossa"),
                                     ChatChange(action: .vinyl, direction: .more)], to: model)
        XCTAssertEqual(out.confirmation?.changes.first?.action, .style)
        XCTAssertEqual(out.made.map(\.action), [.vinyl])
        XCTAssertEqual(model.project.style, .lofi)
        XCTAssertEqual(model.project.versions.count, versions)

        let done = ChatApplier.apply(out.confirmation!.changes, to: model, confirmed: true)
        XCTAssertEqual(model.project.style, .bossa)
        XCTAssertTrue(done.startedTake)
        await waitUntilIdle()
        XCTAssertEqual(model.project.versions.count, versions + 1)
        XCTAssertEqual(model.project.currentSnapshot?.style, .bossa)
    }

    func testRewritesGoThroughTheLine() async {
        await generate()
        generator.delay = .milliseconds(300)
        let out = ChatApplier.apply([ChatChange(action: .rewrite, track: .bass, direction: .set),
                                     ChatChange(action: .rewrite, track: .piano, direction: .set)], to: model)
        XCTAssertEqual(out.rewrites, [.bass, .piano])
        XCTAssertEqual(out.made.map(\.after), [L("Writing"), L("#2 in line")])
        XCTAssertEqual(model.rewritingTrack, .bass)
        XCTAssertEqual(model.rewriteSlot(of: .piano), 1)
        model.cancelGenerate()
        await waitUntilIdle()
    }

    // MARK: Turns

    func testATurnsReplyIsWrittenFromWhatHappened() async {
        await generate()
        responder.next = .success(ChatReply(reply: "Softened the drums.", changes: [ChatChange(action: .volume, track: .drums, direction: .less)],
                                            suggestions: ["Add rain"]))
        let chat = chat()
        await chat.send("softer drums")
        let turn = chat.turns[0]
        XCTAssertEqual(turn.state, .answered)
        XCTAssertEqual(turn.reply, SongChat.summary(of: turn.outcome))
        XCTAssertTrue(turn.reply.contains(turn.outcome.made[0].label))
        XCTAssertFalse(turn.usedKeywords)
        XCTAssertEqual(turn.suggestions, ["Add rain"])
        XCTAssertTrue(turn.canUndo)
        XCTAssertTrue(responder.song?.contains("drums volume") == true)
    }

    func testTheReplyIsWrittenFromWhatHappenedWhenSomethingWasSkipped() async {
        await generate()
        responder.next = .success(ChatReply(reply: "Softened the vibes.", changes: [ChatChange(action: .volume, track: .vibes, direction: .less)]))
        let chat = chat()
        await chat.send("softer vibes")
        XCTAssertNotEqual(chat.turns[0].reply, "Softened the vibes.")
        XCTAssertFalse(chat.turns[0].canUndo)
    }

    func testAddingATrackAsksFirst() async {
        await generate()
        responder.next = .success(ChatReply(reply: "Added vibes.", changes: [
            ChatChange(action: .volume, track: .drums, direction: .less), ChatChange(action: .addTrack, track: .vibes)]))
        let chat = chat()
        await chat.send("softer drums")
        let turn = chat.turns[0]
        XCTAssertEqual(turn.outcome.made.map(\.action), [.volume])
        XCTAssertEqual(turn.outcome.confirmation?.changes.map(\.action), [.addTrack])
        XCTAssertEqual(turn.outcome.confirmation?.button, L("Add"))
    }

    func testWithoutTheModelKeywordsAreUsed() async {
        await generate()
        let chat = chat(modelReady: false)
        await chat.send("a bit slower")
        XCTAssertEqual(responder.calls, 0)
        XCTAssertTrue(chat.turns[0].usedKeywords)
        XCTAssertNotNil(chat.keywordNote)
        XCTAssertEqual(chat.turns[0].outcome.made.first?.action, .tempo)
        XCTAssertTrue(chat.turns[0].reply.contains(L("Heard in the next take.")))
    }

    func testEachModelProblem() async {
        await generate()
        let chat = chat()
        responder.next = .failure(InterpretProblem.declined)
        await chat.send("write me a poem")
        XCTAssertEqual(chat.turns[0].state, .failed(L("Couldn’t help with that. Try asking about the music.")))

        for problem in [InterpretProblem.modelUnavailable, .tooSlow, .unsupportedLanguage, .failed] {
            responder.next = .failure(problem)
            await chat.send("louder piano")
            let turn = chat.turns.last!
            XCTAssertTrue(turn.usedKeywords, "\(problem)")
            XCTAssertEqual(turn.outcome.made.first?.track, .piano, "\(problem)")
        }

        responder.next = .failure(InterpretProblem.tooSlow)
        await chat.send("sing me something")
        XCTAssertEqual(chat.turns.last?.reply, L("Couldn’t match that. Try one of these:"))
        XCTAssertFalse(chat.turns.last!.suggestions.isEmpty)
    }

    func testAnUnclearRequestAsksAndChangesNothing() async {
        await generate()
        let before = model.project
        responder.next = .success(ChatReply(reply: "", question: "Which track carries the melody?", choices: ["Piano", "Guitar"]))
        let chat = chat()
        await chat.send("make the melody brighter")
        XCTAssertEqual(chat.turns[0].question, "Which track carries the melody?")
        XCTAssertEqual(chat.turns[0].choices, ["Piano", "Guitar"])
        XCTAssertEqual(model.project.currentSnapshot, before.currentSnapshot)
    }

    func testEarlierTurnsGoToTheModel() async {
        await generate()
        let chat = chat()
        responder.next = .success(ChatReply(reply: "Louder.", changes: [ChatChange(action: .volume, track: .piano, direction: .more)]))
        await chat.send("louder piano")
        await chat.send("more")
        XCTAssertEqual(responder.earlier.count, 1)
        XCTAssertTrue(responder.earlier[0].contains("louder piano"))
    }

    // MARK: Undo

    func testUndoPutsBackTheMixTheSettingsAndTheVersion() async {
        await generate()
        let before = model.project
        responder.next = .success(ChatReply(reply: "Done.", changes: [
            ChatChange(action: .volume, track: .drums, direction: .less),
            ChatChange(action: .tempo, direction: .less),
            ChatChange(action: .tape, direction: .more),
            ChatChange(action: .rename, direction: .set, value: "Late Bus"),
        ]))
        let chat = chat()
        await chat.send("softer drums, slower, more tape, call it Late Bus")
        XCTAssertNotEqual(model.project.name, before.name)
        chat.undo(chat.turns[0].id)
        XCTAssertEqual(track(.drums)?.volume, before.currentSnapshot?.tracks.first { $0.id == .drums }?.volume)
        XCTAssertEqual(model.project.tempo, before.tempo)
        XCTAssertEqual(model.currentEffects, before.currentSnapshot?.effects)
        XCTAssertEqual(model.project.name, before.name)
        XCTAssertTrue(chat.turns[0].isUndone)
        XCTAssertFalse(chat.turns[0].canUndo)
    }

    func testUndoGoesBackToTheVersionAndKeepsNewTakesInVersions() async {
        await generate()
        let first = model.project.currentVersionID
        responder.next = .success(ChatReply(reply: "", changes: [ChatChange(action: .extend, direction: .set)]))
        let chat = chat()
        await chat.send("longer")
        await waitUntilIdle()
        XCTAssertEqual(model.project.versions.count, 2)
        chat.undo(chat.turns[0].id)
        XCTAssertEqual(model.project.currentVersionID, first)
        XCTAssertEqual(model.project.versions.count, 2)
    }

    func testUndoTakesTheTurnsRewritesOutOfTheLine() async {
        await generate()
        generator.delay = .milliseconds(400)
        model.rewrite(.guitar)   // not the chat's: stays
        responder.next = .success(ChatReply(reply: "", changes: [ChatChange(action: .rewrite, track: .bass, direction: .set)]))
        let chat = chat()
        await chat.send("rewrite the bass")
        XCTAssertEqual(model.rewriteSlot(of: .bass), 1)
        chat.undo(chat.turns[0].id)
        XCTAssertNil(model.rewriteSlot(of: .bass))
        XCTAssertEqual(model.rewritingTrack, .guitar)
        model.cancelGenerate()
        await waitUntilIdle()
    }

    func testUndoingAnEarlierTurnTakesBackTheLaterOnes() async {
        await generate()
        let volume = track(.piano)!.volume
        let chat = chat()
        responder.next = .success(ChatReply(reply: "", changes: [ChatChange(action: .volume, track: .piano, direction: .less)]))
        await chat.send("softer piano")
        await chat.send("even softer piano")
        chat.undo(chat.turns[0].id)
        XCTAssertEqual(track(.piano)!.volume, volume)
        XCTAssertTrue(chat.turns.allSatisfy(\.isUndone))
    }

    func testSayingUndoTakesBackTheLastTurn() async {
        await generate()
        let volume = track(.piano)!.volume
        let chat = chat(modelReady: false)
        await chat.send("louder piano")
        XCTAssertNotEqual(track(.piano)!.volume, volume)
        await chat.send("undo")
        XCTAssertEqual(track(.piano)!.volume, volume)
        XCTAssertEqual(chat.turns[1].reply, L("Took back the last change."))
        await chat.send("undo")
        XCTAssertEqual(chat.turns[2].reply, L("Nothing to take back."))
    }

    func testConfirmingAndDeclining() async {
        await generate()
        let chat = chat()
        responder.next = .success(ChatReply(reply: "", changes: [ChatChange(action: .newTake, direction: .set)]))
        await chat.send("new take")
        XCTAssertNotNil(chat.turns[0].outcome.confirmation)
        chat.notNow(chat.turns[0].id)
        XCTAssertNil(chat.turns[0].outcome.confirmation)
        XCTAssertEqual(model.project.versions.count, 1)

        await chat.send("new take")
        chat.confirm(chat.turns[1].id)
        await waitUntilIdle()
        XCTAssertEqual(model.project.versions.count, 2)
        XCTAssertTrue(chat.turns[1].canUndo)
    }

    // MARK: The real model

    /// Runs only where Apple Intelligence is on.
    func testTheOnDeviceModelChangesTheSong() async throws {
        try XCTSkipUnless(SongIdeaModel.isAvailable, "Apple Intelligence isn't available here")
        await generate()
        let drums = track(.drums)!.volume
        let chat = SongChat(model: model)
        await chat.send("make the drums softer and add some rain")
        let turn = chat.turns[0]
        let summary = "reply: \(turn.reply)\nchanges: \(turn.outcome.applied.map { "\($0.kind) \($0.label) \($0.before ?? "") → \($0.after ?? "")" })\nkeywords: \(turn.usedKeywords)"
        let attachment = XCTAttachment(string: summary)
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertLessThan(track(.drums)!.volume, drums, summary)
        XCTAssertEqual(model.currentEffects.background.ambience, .rain, summary)
    }

    func testTheStarterChipsForAChangeHeardAtOnceAreUnderstood() {
        for chip in ["Softer drums", "Add rain", "Ocean waves instead", "Rain instead", "More wobble"] {
            let changes = OfflineChat.changes(from: chip)
            XCTAssertNotNil(changes, chip)
            XCTAssertFalse(changes?.contains { $0.action == .tempo } ?? true, chip)
        }
    }
}
