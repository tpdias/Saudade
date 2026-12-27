import XCTest
@testable import LofiBossa

/// The Band Meeting: who speaks and when, and that the song is left as it was.
@MainActor
final class BandMeetingTests: XCTestCase {
    private var folder: URL!
    private var model: ProjectViewModel!
    private var chat: SongChat { model.chat }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-meeting-\(UUID().uuidString)")
        let store = ProjectStore(root: folder)
        var project = store.create(style: .lofi)
        let version = Version(number: 1, createdAt: .now, kind: .newTake(seed: 17), changedTracks: [], snapshot: try XCTUnwrap(DemoSongs.tutorialSong))
        project.versions = [version]
        project.currentVersionID = version.id
        store.update(project)
        model = ProjectViewModel(project: project, store: store, generator: FakeGeneratorClient())
        model.chat = SongChat(model: model, responder: nil)
        chat.meetingPace = 0
    }

    override func tearDown() async throws {
        model.teardown()
        try? FileManager.default.removeItem(at: folder)
    }

    private func waitForTheEnd() async {
        for _ in 0..<300 where chat.meeting != nil { try? await Task.sleep(for: .milliseconds(5)) }
    }

    func testRemarksFollowTheSongAndLeaveRoomForEachOther() throws {
        for song in try [DemoSongs.song(for: .lofi), DemoSongs.song(for: .bossa), DemoSongs.tutorialSong].map({ try XCTUnwrap($0) }) {
            let stops = BandMeeting(SongEars(song)).stops
            XCTAssertTrue((2...BandMeeting.maxStops).contains(stops.count), "\(stops.count)")
            for (a, b) in zip(stops, stops.dropFirst()) { XCTAssertGreaterThanOrEqual(b.at - a.at, 3) }
            for id in TrackID.allCases { XCTAssertLessThanOrEqual(stops.count { $0.track == id }, 2) }
            XCTAssertTrue(stops.allSatisfy { (0..<song.lengthSeconds).contains($0.at) })
            // It fits the challenge's three minutes with room to spare.
            XCTAssertLessThanOrEqual(Double(stops.count) * (BandMeeting.lead + BandMeeting.stay), 40)
        }
    }

    func testItIsAskedForInEveryLanguage() throws {
        for language in ["en", "de", "es", "fr", "it", "pt-BR", "zh-Hans"] {
            let bundle = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
            XCTAssertTrue(BandMeeting.isAsked(bundle.localizedString(forKey: "What does the band think?", value: nil, table: nil)), language)
        }
        XCTAssertFalse(BandMeeting.isAsked("make the band louder"))
    }

    func testTheMeetingEndsInAPlanAndLeavesTheSongAsItWas() async {
        let before = model.project
        await chat.send("What does the band think?")
        await waitForTheEnd()
        let said = chat.turns[0].said
        let stops = BandMeeting(SongEars(model.displayedSnapshot!)).stops
        XCTAssertEqual(said.count { if case .says(.band, _, _) = $0 { true } else { false } }, stops.count)
        XCTAssertEqual(chat.turns[0].plan?.state, .offered)
        XCTAssertNil(model.spotlight)
        XCTAssertNil(model.talkMix)
        XCTAssertEqual(model.project, before)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.position, 0, accuracy: 0.01)
    }

    func testThinkingIsNotThin() {
        XCTAssertEqual(ChatTheme.named(in: "What does the band think?"), [])
        XCTAssertEqual(ChatTheme.named(in: "it sounds thin"), [.fuller])
    }

    func testAnotherMessageEndsIt() async {
        chat.meetingPace = 1
        await chat.send("What does the band think?")
        XCTAssertNotNil(chat.meeting)
        await chat.send("softer drums")
        XCTAssertNil(chat.meeting)
        XCTAssertNil(model.spotlight)
        XCTAssertEqual(chat.turns[1].outcome.made.count, 1)
    }

    func testTheOthersStepBackWhileOneSpeaks() {
        let song = model.displayedSnapshot!, mix = BandMeeting.mix(song, front: .bass)
        model.hearInTalk(mix)
        XCTAssertEqual(model.heard(song).track(.bass).volume, song.track(.bass).volume)
        XCTAssertLessThan(model.heard(song).track(.piano).volume, song.track(.piano).volume)
        model.spotlight = .bass
        XCTAssertTrue(model.isAside(.piano))
        XCTAssertFalse(model.isAside(.bass))
    }
}
