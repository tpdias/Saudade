import XCTest
@testable import LofiBossa

/// A change in Talk is shown: Less, More and Undo on its card, a mark on the song, and suggestions
/// that are only things the app can do.
@MainActor
final class ChatShownTests: XCTestCase {
    private var folder: URL!
    private var model: ProjectViewModel!
    private var chat: SongChat!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-shown-\(UUID().uuidString)")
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

    private var song: SongSnapshot { model.project.currentSnapshot! }
    private var drums: Track { song.track(.drums) }
    private var last: SongChat.Turn { chat.turns.last! }
    private func loudness(_ song: SongSnapshot) -> [Int] { song.track(.drums).notes.sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) }.map(\.velocity) }

    // MARK: Less and More

    func testLessAndMoreMoveTheKnobOfTheSameChange() async {
        model.setVolume(0.8, for: .drums)
        await chat.send("softer drums")
        XCTAssertEqual(drums.volume, 0.6, accuracy: 0.001)
        chat.adjust(last.id, .more)
        XCTAssertEqual(drums.volume, 0.5, accuracy: 0.001)
        XCTAssertEqual(last.outcome.applied.map(\.after), ["50"])
        XCTAssertEqual(last.outcome.applied.map(\.before), ["80"])
        chat.adjust(last.id, .less)
        XCTAssertEqual(drums.volume, 0.65, accuracy: 0.001)
        XCTAssertEqual(chat.turns.count, 1)
        chat.undo(last.id)
        XCTAssertEqual(drums.volume, 0.8, accuracy: 0.001, "one Undo for all of it")
        XCTAssertFalse(chat.canAdjust(last))
    }

    func testLessNeverTakesItAllBackAndMoreStopsAtTheEnd() async {
        model.setVolume(0.8, for: .drums)
        await chat.send("softer drums")
        for _ in 0..<12 where chat.canAdjust(last, .less) { chat.adjust(last.id, .less) }
        XCTAssertLessThan(drums.volume, 0.8)
        XCTAssertFalse(chat.canAdjust(last, .less))
        XCTAssertTrue(chat.canAdjust(last, .more))
        for _ in 0..<30 where chat.canAdjust(last, .more) { chat.adjust(last.id, .more) }
        XCTAssertEqual(drums.volume, 0)
        XCTAssertFalse(chat.canAdjust(last, .more))
    }

    func testTempoAndSoundControlsTooButNotOnAndOff() async {
        await chat.send("slower")
        let tempo = model.displayedTempo!
        chat.adjust(last.id, .more)
        XCTAssertLessThan(model.displayedTempo!, tempo)
        await chat.send("softer start on the piano")
        XCTAssertTrue(chat.canAdjust(last, .more))
        await chat.send("mute the guitar")
        XCTAssertFalse(chat.canAdjust(last))
        XCTAssertTrue(last.canUndo)
    }

    func testOnlyTheNewestCardIsAdjusted() async {
        await chat.send("softer drums")
        let first = last.id, volume = drums.volume
        await chat.send("add rain")
        chat.adjust(first, .more)
        XCTAssertEqual(drums.volume, volume)
    }

    func testLessAndMoreOfAPartStartFromItsOwnNotes() async {
        let old = loudness(song)
        await chat.send("softer drums at the end")
        let some = loudness(song), versions = model.project.versions.count
        chat.adjust(last.id, .more)
        XCTAssertLessThan(loudness(song).reduce(0, +), some.reduce(0, +))
        XCTAssertEqual(last.outcome.applied[0].after, L("Much softer"))
        XCTAssertFalse(chat.canAdjust(last, .more))
        chat.adjust(last.id, .less)
        XCTAssertEqual(loudness(song), some, "back to exactly what it was")
        chat.adjust(last.id, .less)
        XCTAssertEqual(last.outcome.applied[0].after, L("A little softer"))
        XCTAssertFalse(chat.canAdjust(last, .less))
        XCTAssertEqual(model.project.versions.count, versions + 3)
        // The mix set by hand since is kept.
        model.setVolume(0.31, for: .bass)
        chat.adjust(last.id, .more)
        XCTAssertEqual(song.track(.bass).volume, 0.31)
        chat.undo(last.id)
        XCTAssertEqual(loudness(song), old)
    }

    func testNotesEditedByHandAreLeftAlone() async {
        await chat.send("softer drums at the end")
        XCTAssertTrue(chat.canAdjust(last, .more))
        XCTAssertTrue(model.changePart(0...4, of: [.piano], title: "By hand") { NoteEditing.removing($0.notes, range: 0...4) })
        XCTAssertFalse(chat.canAdjust(last))
    }

    // MARK: The mark

    func testAChangedPartIsMarkedOnItsLane() async throws {
        await chat.send("softer drums at the end")
        let mark = try XCTUnwrap(model.talkMark)
        XCTAssertEqual(mark.tracks, [.drums])
        XCTAssertEqual(mark.range, last.outcome.applied[0].asked?.part)
        XCTAssertEqual(mark.text, L("Softer"))
        XCTAssertTrue(model.flashing.isEmpty, "the part, not the whole lane")
        chat.adjust(last.id, .more)
        XCTAssertEqual(model.talkMark?.text, L("Much softer"))
        chat.undo(last.id)
        XCTAssertNil(model.talkMark)
        await chat.send("softer at the end")
        XCTAssertEqual(model.talkMark?.tracks, Set(song.tracks.filter { !$0.isMuted }.map(\.id)))
        await chat.send("softer drums")
        XCTAssertNil(model.talkMark, "the whole lane lights up instead")
    }

    func testTheMarkIsBroughtIntoViewWhenZoomedIn() async throws {
        model.zoomTimeline(to: 4, anchor: 0)
        await chat.send("softer drums at the end")
        let part = try XCTUnwrap(model.talkMark?.range)
        XCTAssertLessThanOrEqual(model.timeline.start, part.lowerBound + 0.01)
        XCTAssertGreaterThan(model.timeline.end(duration: model.duration), part.lowerBound)
    }

    // MARK: Suggestions

    func testEverySuggestionDoesWhatItSays() async {
        let start = model.project
        func fresh(_ message: String) async {
            model.restore(chatPoint: start)
            chat = SongChat(model: model, responder: nil, taste: TalkTaste(defaults: nil))
            await chat.send(message)
        }
        for message in ["softer drums", "louder bass", "warmer", "more reverb", "add rain", "slower", "softer drums at the end", "mute the guitar"] {
            await fresh(message)
            let suggestions = last.suggestions
            XCTAssertFalse(suggestions.isEmpty, message)
            XCTAssertLessThanOrEqual(suggestions.count, 3, message)
            XCTAssertEqual(Set(suggestions).count, suggestions.count, message)
            for suggestion in suggestions {
                await fresh(message)
                XCTAssertEqual(last.suggestions, suggestions, message)
                await chat.send(suggestion)
                XCTAssertFalse(last.outcome.made.isEmpty, "\(message) → \(suggestion): \(last.reply)")
                XCTAssertTrue(last.outcome.made.allSatisfy { $0.kind == .mix }, "\(suggestion) is heard at once")
            }
        }
    }

    func testTheSameForItsPartner() async {
        await chat.send("softer drums")
        let same = L("Same for the \(TrackID.bass.inlineTitle)")
        XCTAssertEqual(last.suggestions.first, same)
        let bass = song.track(.bass).volume
        await chat.send(same)
        XCTAssertEqual(song.track(.bass).volume, bass - 0.2, accuracy: 0.011)
        XCTAssertNotEqual(last.suggestions.first, L("Same for the \(TrackID.drums.inlineTitle)"), "not back and forth")
    }

    func testSameForIsReadInEveryLanguage() throws {
        for language in ["de", "es", "fr", "it", "pt-BR", "zh-Hans"] {
            let bundle = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
            let titles: [TrackID: String] = [.piano: "Piano", .guitar: "Guitar", .bass: "Bass", .drums: "Drums", .keys: "Keys & Pads", .lead: "Lead", .vibes: "Vibes"]
            for track in TrackID.allCases {
                let name = bundle.localizedString(forKey: titles[track]!, value: nil, table: nil)
                let chip = String(format: bundle.localizedString(forKey: "Same for the %@", value: nil, table: nil), name)
                let other: TrackID = track == .drums ? .bass : .drums
                XCTAssertEqual(ChatFollowUp.byWords(chip, after: .init(tracks: [other], hasChange: true)), .same([track]), "\(language): \(chip)")
            }
        }
    }
}
