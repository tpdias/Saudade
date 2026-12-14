import XCTest
@testable import LofiBossa

/// The first-launch tutorial's song: written in the background, then handed to the project the
/// user makes at Generate, with no second song written.
@MainActor
final class OnboardingTests: XCTestCase {
    private var folder: URL!
    private var store: ProjectStore!
    private var wasDone = false

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-onb-\(UUID().uuidString)")
        store = ProjectStore(root: folder)
        wasDone = Onboarding.isDone
        Onboarding.isDone = false
    }

    override func tearDown() async throws {
        Onboarding.isDone = wasDone
        try? FileManager.default.removeItem(at: folder)
    }

    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), "timed out", file: file, line: line)
    }

    func testTheSongWrittenInTheBackgroundBecomesTheProject() async {
        let fake = FakeGeneratorClient()
        let session = AppSession(store: store, generator: fake)
        session.onboarding.startIfFirstLaunch(session)
        XCTAssertEqual(session.onboarding.step, .welcome)
        guard let song = session.onboarding.firstSong else { return XCTFail("no song is being written") }
        XCTAssertTrue(store.active.isEmpty, "the song isn't in the library before Generate")
        XCTAssertEqual(song.project.lengthSeconds, Onboarding.songLength)
        await waitUntil { song.project.currentSnapshot != nil }

        session.onboarding.generate(name: "  My first song ")
        XCTAssertEqual(store.active.map(\.name), ["My first song"])
        XCTAssertTrue(session.activeModel === song, "the same view model opens: nothing restarts")
        XCTAssertEqual(fake.generateCalls, 1, "Generate doesn't write a second song")
        XCTAssertEqual(session.onboarding.step, .done)
        XCTAssertTrue(Onboarding.isDone)
    }

    func testALibraryWithSongsGetsNoTutorial() {
        store.create(name: "Old song")
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        session.onboarding.startIfFirstLaunch(session)
        XCTAssertNil(session.onboarding.step)
        XCTAssertNil(session.onboarding.firstSong)
    }

    func testSkipBeforeTheSongIsWrittenLeavesNothingBehind() {
        let fake = FakeGeneratorClient()
        fake.currentStatus = .starting   // the model is still loading
        let session = AppSession(store: store, generator: fake)
        session.onboarding.startIfFirstLaunch(session)
        session.onboarding.skip()
        XCTAssertNil(session.onboarding.step)
        XCTAssertTrue(store.active.isEmpty)
        XCTAssertTrue(Onboarding.isDone)
        XCTAssertEqual(fake.generateCalls, 0)
    }

    func testThePictureStepComesBetweenNewSongAndTheMood() {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        onboarding.startIfFirstLaunch(session)
        onboarding.next()
        XCTAssertEqual(onboarding.step, .newSong)
        XCTAssertFalse(onboarding.locksSettings)
        onboarding.newSongOpened()
        XCTAssertEqual(onboarding.step, .picture)
        XCTAssertTrue(onboarding.locksSettings, "the picture card is shown but locked")
        onboarding.next()
        XCTAssertEqual(onboarding.step, .mood)
        onboarding.skip()
    }

    func testPickingTheMoodOnThePictureStepMovesOn() {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let onboarding = session.onboarding
        onboarding.startIfFirstLaunch(session)
        onboarding.next()
        onboarding.newSongOpened()
        onboarding.moodPicked()
        XCTAssertEqual(onboarding.step, .name)
        onboarding.skip()
    }

    func testPictureConsentIsRemembered() {
        let was = PictureConsent.isGiven
        defer { PictureConsent.isGiven = was }
        PictureConsent.isGiven = false
        XCTAssertFalse(PictureConsent.isGiven)
        PictureConsent.isGiven = true
        XCTAssertTrue(UserDefaults.standard.bool(forKey: PictureConsent.key))
        // Replaying the tutorial doesn't ask again.
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        session.onboarding.replay(session)
        session.onboarding.skip()
        XCTAssertTrue(PictureConsent.isGiven)
    }

    func testInsertIsOncePerProject() {
        let p = Project(name: "Kept")
        store.insert(p)
        store.insert(p)
        XCTAssertEqual(store.projects.count, 1)
    }
}
