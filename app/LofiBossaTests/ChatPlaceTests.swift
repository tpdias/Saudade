import XCTest
@testable import LofiBossa

/// Talk about a part of the song: "the ending", "at 0:20", "this part". Nothing outside it changes.
@MainActor
final class ChatPlaceTests: XCTestCase {
    private var folder: URL!
    private var model: ProjectViewModel!
    private var generator: FakeGeneratorClient!
    private var chat: SongChat!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-places-\(UUID().uuidString)")
        let store = ProjectStore(root: folder)
        var project = store.create(style: .lofi)
        let song = try XCTUnwrap(DemoSongs.tutorialSong)
        let version = Version(number: 1, createdAt: .now, kind: .newTake(seed: 17), changedTracks: [], snapshot: song)
        project.versions = [version]
        project.currentVersionID = version.id
        store.update(project)
        generator = FakeGeneratorClient()
        model = ProjectViewModel(project: project, store: store, generator: generator)
        chat = SongChat(model: model, responder: nil, taste: TalkTaste(defaults: nil))
    }

    override func tearDown() async throws {
        model.teardown()
        chat = nil
        model = nil
        try? FileManager.default.removeItem(at: folder)
    }

    private var song: SongSnapshot { model.project.currentSnapshot! }
    private func range(_ place: ChatPlace) throws -> ClosedRange<Double> {
        let ears = SongEars(song, key: model.displayedKey, tempo: model.displayedTempo)
        return try XCTUnwrap(place.range(bars: ears.bars, length: song.lengthSeconds, selection: model.sectionSelection?.range))
    }
    private func plain(_ notes: [Note]) -> [String] { notes.map { "\($0.pitch) \($0.start) \($0.velocity)" }.sorted() }

    /// Every note outside the part, and the whole mix, as they were.
    private func assertOnlyChanged(_ part: ClosedRange<Double>, of tracks: Set<TrackID>, since old: SongSnapshot, _ message: String, line: UInt = #line) {
        for track in old.tracks {
            let now = song.track(track.id)
            let before = tracks.contains(track.id) ? track.notes.filter { !NoteEditing.notes([$0], in: part).isEmpty ? false : true } : track.notes
            let after = tracks.contains(track.id) ? now.notes.filter { NoteEditing.notes([$0], in: part).isEmpty } : now.notes
            XCTAssertEqual(plain(after), plain(before), "\(message): \(track.id) changed elsewhere", line: line)
            XCTAssertEqual(now.volume, track.volume, line: line)
            XCTAssertEqual(now.isMuted, track.isMuted, line: line)
        }
        XCTAssertEqual(song.effects, old.effects, line: line)
    }

    func testPlacesInEveryLanguage() {
        let cases: [(ChatPlace?, [String])] = [
            (.ending, ["make the ending calmer", "softer at the end", "das Ende ruhiger", "el final más tranquilo", "la fin plus calme", "il finale più calmo", "o final mais calmo", "结尾安静一点"]),
            (.intro, ["softer drums in the intro", "Schlagzeug am Anfang leiser", "batería más suave al principio", "batterie plus douce au début", "batteria più piano all'inizio", "bateria mais baixo no começo", "开头的鼓小声一点"]),
            (.firstHalf, ["mute the guitar in the first half", "Gitarre in der ersten Hälfte stumm", "silencia la guitarra en la primera mitad", "coupe la guitare dans la première moitié", "silenzia la chitarra nella prima metà", "silencia o violão na primeira metade", "前半段吉他静音"]),
            (.at(20), ["the part at 0:20 is too busy", "0:20 的钢琴小声一点", "leiser bei 0:20"]),
            (.between(10, 18), ["softer from 0:10 to 0:18", "0:10–0:18 softer"]),
            (.last(10), ["softer drums in the last 10 seconds", "最后10秒小声一点"]),
            (.here, ["make this part softer", "diesen Teil leiser", "这段小声一点"]),
            (nil, ["softer start on the guitar", "softer drums", "a longer song", "more reverb", "make it end differently"]),
        ]
        for (want, messages) in cases { for message in messages { XCTAssertEqual(ChatPlace.named(in: message)?.place, want, message) } }
    }

    func testSofterThereAndNowhereElse() async throws {
        let old = song, part = try range(.ending)
        await chat.send("softer drums at the end")
        assertOnlyChanged(part, of: [.drums], since: old, "softer drums at the end")
        let before = NoteEditing.notes(old.track(.drums).notes, in: part), after = NoteEditing.notes(song.track(.drums).notes, in: part)
        XCTAssertFalse(before.isEmpty)
        XCTAssertEqual(after.count, before.count)
        XCTAssertLessThan(after.map(\.velocity).reduce(0, +), before.map(\.velocity).reduce(0, +))
        XCTAssertNil(chat.turns.last?.mixBefore, "the mix is the same: nothing to compare")
        XCTAssertNil(ChatKnob(chat.turns.last!.outcome.applied[0]), "no slider for the whole track's volume")
        chat.undo(chat.turns.last!.id)
        XCTAssertEqual(plain(song.track(.drums).notes), plain(old.track(.drums).notes))
    }

    func testACalmerEndingIsTheWholeBand() async throws {
        let old = song, part = try range(.ending)
        await chat.send("make the ending calmer")
        assertOnlyChanged(part, of: Set(old.tracks.map(\.id)), since: old, "calmer ending")
        XCTAssertNotEqual(plain(song.track(.drums).notes), plain(old.track(.drums).notes))
        XCTAssertEqual(model.project.songBusyness, 0.5, accuracy: 0.001, "the next take's setting stays")
    }

    func testSilentInTheFirstHalf() async throws {
        let old = song, part = try range(.firstHalf)
        await chat.send("mute the guitar in the first half")
        assertOnlyChanged(part, of: [.guitar], since: old, "mute the guitar")
        XCTAssertTrue(NoteEditing.notes(song.track(.guitar).notes, in: part).isEmpty)
        XCTAssertEqual(chat.turns.last?.outcome.applied.map(\.kind), [.mix])
    }

    func testNewNotesInAPart() async throws {
        let part = try range(.ending)
        await chat.send("new notes for the bass at the end")
        XCTAssertEqual(model.rewritingTrack, .bass)
        XCTAssertEqual(model.rewritingRange, part)
        await waitUntil({ !self.model.isGeneratorBusy })
    }

    func testTooBusyAsksAboutTheBusiest() async throws {
        let old = song, part = try range(.at(20))
        await chat.send("the part at 0:20 is too busy")
        let turn = chat.turns.last!
        XCTAssertNotNil(turn.question)
        XCTAssertEqual(turn.choices, [L("Softer"), L("Silent"), L("New notes")])
        XCTAssertEqual(plain(song.tracks.flatMap(\.notes)), plain(old.tracks.flatMap(\.notes)), "it asks first")
        let track = try XCTUnwrap(turn.about)
        await chat.send(L("Silent"))
        assertOnlyChanged(part, of: [track], since: old, "silent")
        XCTAssertTrue(NoteEditing.notes(song.track(track).notes, in: part).isEmpty)
    }

    func testWhatOnlyWorksOnAllOfItAsks() async {
        let old = model.project
        for message in ["more reverb at the end", "slower in the second half"] {
            await chat.send(message)
            XCTAssertEqual(chat.turns.last?.choices, [L("Whole Song"), L("Not Now")], message)
            XCTAssertEqual(model.project, old, message)
        }
        await chat.send(L("Not Now"))
        XCTAssertEqual(model.project, old)
        await chat.send("more reverb at the end")
        await chat.send("yes")
        XCTAssertGreaterThan(model.currentEffects.reverb, old.currentSnapshot!.effects.reverb)
    }

    func testFollowUpsStayInThePart() async throws {
        let old = song, part = try range(.ending)
        func loudness(_ track: TrackID) -> Int { NoteEditing.notes(song.track(track).notes, in: part).map(\.velocity).reduce(0, +) }
        let start = loudness(.drums)
        await chat.send("softer drums at the end")
        let once = loudness(.drums)
        await chat.send("a bit more")
        XCTAssertLessThan(loudness(.drums), once)
        await chat.send("put it back")
        XCTAssertEqual(loudness(.drums), once)
        await chat.send("too much")
        XCTAssertGreaterThan(loudness(.drums), once)
        XCTAssertLessThan(loudness(.drums), start)
        await chat.send("do the same to the bass")
        assertOnlyChanged(part, of: [.drums, .bass], since: old, "same to the bass")
    }

    func testTheSelectedSection() async throws {
        model.selectSection(track: .piano, from: 8, to: 16)
        let old = song, part = try XCTUnwrap(model.sectionSelection).range
        await chat.send("softer")
        assertOnlyChanged(part, of: [.piano], since: old, "softer, with a section selected")
        XCTAssertNotNil(chat.turns.last?.selection)
        // Another instrument by name is all of it, as before.
        let drums = song.track(.drums).volume
        await chat.send("softer drums")
        XCTAssertLessThan(song.track(.drums).volume, drums)
        model.clearSectionSelection()
        let still = model.project
        await chat.send("make this part softer")
        XCTAssertEqual(model.project, still, "which part?")
    }

    func testSofterInEveryGender() {
        for message in ["batterie plus douce", "batteria più bassa", "batería más baja", "bateria mais baixa", "鼓安静一点"] {
            let changes = OfflineChat.changes(from: message) ?? []
            XCTAssertEqual(changes.map(\.action), [.volume], message)
            XCTAssertEqual(changes.first?.track, .drums, message)
            XCTAssertEqual(changes.first?.direction, .less, message)
        }
    }

    func testTurnedUpAndDown() {
        XCTAssertEqual(OfflineChat.changes(from: "turn the vinyl down"), [ChatChange(action: .vinyl, direction: .less)])
        XCTAssertEqual(OfflineChat.changes(from: "turn the drums down"), [ChatChange(action: .volume, track: .drums, direction: .less)])
        XCTAssertEqual(OfflineChat.changes(from: "turn the bass up"), [ChatChange(action: .volume, track: .bass, direction: .more)])
        XCTAssertEqual(OfflineChat.changes(from: "turn it into a beach song"), nil)
    }

    func testPlainLoudnessNeedsNoModel() {
        for message in ["softer drums", "make the drums a bit softer", "batterie plus douce", "Schlagzeug leiser bitte", "mute the guitar", "turn the bass up", "钢琴大声一点", "louder piano and softer drums"] {
            XCTAssertNotNil(OfflineChat.loudnessOnly(message), message)
        }
        for message in ["softer drums with more swing", "drums way too loud and the keys kinda harsh", "louder piano and add rain", "softer", "softer drums but dreamy"] {
            XCTAssertNil(OfflineChat.loudnessOnly(message), message)
        }
    }

    /// Already at its loudest: said, not shown as "100 → 100".
    func testAKnobAtItsEndIsNoChange() async {
        model.setVolume(1, for: .piano)
        await chat.send("louder piano")
        XCTAssertEqual(chat.turns.last?.outcome.applied.map(\.kind), [.skipped])
    }

    func testBeyondTheEnd() async {
        let old = model.project
        await chat.send("softer drums at 9:00")
        XCTAssertEqual(model.project, old)
        XCTAssertNil(chat.turns.last?.question)
    }

    private func waitUntil(_ done: @escaping () -> Bool) async {
        for _ in 0..<100 where !done() { try? await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(done())
    }
}
