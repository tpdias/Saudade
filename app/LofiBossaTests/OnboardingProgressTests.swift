import XCTest
@testable import LofiBossa

/// Leaving the tutorial is a pause, and what is left to try afterwards.
@MainActor
final class OnboardingProgressTests: XCTestCase {
    private var folder: URL!
    private var wasDone = false

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-onb-\(UUID().uuidString)")
        wasDone = Onboarding.isDone
        Onboarding.isDone = false
    }
    override func tearDown() async throws {
        Onboarding.isDone = wasDone
        try? FileManager.default.removeItem(at: folder)
    }

    private func waitUntil(_ condition: () -> Bool, timeout: Double = 4, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<Int(timeout * 50) where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), "timed out", file: file, line: line)
    }

    /// The app opened on the same library, as after a quit.
    private func launch(_ given: FakeGeneratorClient? = nil) -> AppSession {
        let fake = given ?? FakeGeneratorClient()
        let store = ProjectStore(root: folder)
        store.load()
        store.removeUntouchedLeftovers()
        let session = AppSession(store: store, generator: fake)
        session.onboarding.startIfFirstLaunch(session)
        session.onboarding.inspire.offlineOnly = true
        return session
    }
    private func quit(_ session: AppSession) {
        session.pauseAll()
        session.saveEverything()
    }
    private var offline: FakeGeneratorClient {
        let fake = FakeGeneratorClient()
        fake.currentStatus = .offline(reason: "no model")
        return fake
    }

    func testTheFirstStepIsStillFilledIn() {
        let first = launch()
        first.onboarding.choose(.sea)
        first.onboarding.choose(IdeaEnergy.lively)
        let feeling = first.onboarding.feeling
        quit(first)
        let second = launch()
        XCTAssertEqual(second.onboarding.step, .feeling)
        XCTAssertEqual(second.onboarding.feeling, feeling)
        second.onboarding.skip()
        XCTAssertNil(OnboardingProgress.load(from: folder))
        XCTAssertNil(launch().onboarding.step, "Skip is for good")
    }

    func testASongBeingWrittenIsWrittenAgain() async {
        let slow = FakeGeneratorClient()
        slow.delay = .seconds(20)
        let first = launch(slow)
        first.onboarding.choose(.sea)
        first.onboarding.writeIt()
        await waitUntil({ first.onboarding.band == .writing })
        quit(first)
        first.onboarding.own?.cancelGenerate()
        let fake = FakeGeneratorClient()
        let second = launch(fake)
        XCTAssertEqual(second.onboarding.step, .shape)
        XCTAssertEqual(second.onboarding.feeling.place, .sea)
        await waitUntil({ second.onboarding.band == .ready })
        XCTAssertEqual(fake.generateCalls, 1)
        XCTAssertEqual(second.store.active.count, 1, "the same song")
        second.onboarding.skip()
        second.pauseAll()
    }

    func testLeftOnTheNoteTheLibraryAsks() throws {
        let first = launch(offline)
        first.onboarding.next(); first.onboarding.next(); first.onboarding.next()
        XCTAssertEqual(first.onboarding.step, .note)
        let song = try XCTUnwrap(first.onboarding.song?.project.id)
        let onDisk = ProjectStore(root: folder)
        onDisk.load()
        XCTAssertTrue(onDisk.active.contains { $0.id == song && $0.hasGenerated }, "saved with the step, also without a proper quit")
        quit(first)

        let second = launch()
        XCTAssertNil(second.onboarding.step, "it never opens by itself over a song")
        XCTAssertEqual(second.onboarding.stepsWaiting(in: second.store), 2)
        second.onboarding.pickUp(second)
        XCTAssertEqual(second.onboarding.step, .note)
        XCTAssertEqual(second.onboarding.song?.project.id, song)
        XCTAssertNotNil(second.onboarding.targetNote)
        XCTAssertNil(second.onboarding.stepsWaiting(in: second.store))
        second.onboarding.skipStep()
        quit(second)

        let third = launch()
        XCTAssertEqual(third.onboarding.stepsWaiting(in: third.store), 1)
        third.onboarding.pickUp(third)
        XCTAssertEqual(third.onboarding.step, .talk)
        third.onboarding.skipStep()
        XCTAssertEqual(third.onboarding.step, .yours)
        quit(third)
        let fourth = launch()
        XCTAssertNil(fourth.onboarding.waiting, "closed on the last page: nothing is left")
        XCTAssertTrue(Onboarding.isDone)
        XCTAssertNil(OnboardingProgress.load(from: folder))
    }

    func testNotNowAndADeletedSongTakeTheCardAway() throws {
        let first = launch(offline)
        first.onboarding.next(); first.onboarding.next(); first.onboarding.next()
        quit(first)
        let second = launch()
        XCTAssertNotNil(second.onboarding.stepsWaiting(in: second.store))
        second.delete(try XCTUnwrap(second.onboarding.waiting?.song))
        XCTAssertNil(second.onboarding.stepsWaiting(in: second.store))
        second.onboarding.putOff()
        XCTAssertNil(second.onboarding.waiting)
        quit(second)
        XCTAssertNil(launch().onboarding.waiting)
    }

    func testTheLastPageSaysWhatWasMade() throws {
        let session = launch(offline), onboarding = session.onboarding
        onboarding.writeIt()
        onboarding.pad?.surprise(onboarding.padTrack)
        onboarding.next(); onboarding.next()
        onboarding.skipStep(); onboarding.skipStep()
        XCTAssertEqual(onboarding.step, .yours)
        XCTAssertEqual(onboarding.made, [.memory, .sound], "the note and the wish were skipped")
        XCTAssertFalse(onboarding.canMakeLonger, "no model")
        onboarding.finishExploring()
        XCTAssertEqual(session.selection, .allProjects)
        session.pauseAll()
    }

    func testMakeItLongerExtendsTheSong() async throws {
        let fake = FakeGeneratorClient()
        let session = launch(fake), onboarding = session.onboarding
        onboarding.writeIt()
        await waitUntil({ onboarding.band == .ready })
        let song = try XCTUnwrap(onboarding.song)
        onboarding.next()
        while onboarding.step != .yours { onboarding.step == .arrive ? onboarding.next() : onboarding.skipStep() }
        XCTAssertTrue(onboarding.canMakeLonger)
        onboarding.finishLonger()
        XCTAssertNil(onboarding.step)
        await waitUntil({ !song.isGeneratorBusy })
        XCTAssertEqual(fake.extendCalls, [ProjectViewModel.extendStep])
        session.pauseAll()
    }

    // MARK: Explore

    private func explore() throws -> Explore {
        let name = "ExploreTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        exploreDefaults = defaults
        return Explore(defaults: defaults)
    }
    private var exploreDefaults: UserDefaults!

    func testMissionsTickOnceOfferedAndAreKept() throws {
        let explore = try explore()
        explore.tick(.mixer)
        XCTAssertTrue(explore.done.isEmpty, "nothing ticks before the tutorial is over")
        explore.offer()
        XCTAssertTrue(explore.isShown)
        explore.tick(.mixer)
        XCTAssertEqual(Explore(defaults: exploreDefaults).done, [.mixer])
        Explore.Mission.allCases.forEach(explore.tick)
        XCTAssertFalse(explore.isShown, "all done")
    }

    func testAHiddenCardStaysHidden() throws {
        let explore = try explore()
        explore.offer()
        explore.hide()
        explore.offer()
        XCTAssertFalse(explore.isShown)
        XCTAssertFalse(Explore(defaults: exploreDefaults).isShown)
    }

    func testEveryMissionOpensItsControl() async throws {
        let fake = FakeGeneratorClient()
        let session = launch(fake)
        session.onboarding.skip()
        _ = session.store.createTutorialSong(from: ProjectDraft(), snapshot: try XCTUnwrap(DemoSongs.tutorialSong))
        session.start(.mixer)
        let song = try XCTUnwrap(session.activeModel)
        XCTAssertTrue(song.isMixerOpen)
        song.closeMixer()
        session.start(.ask)
        XCTAssertTrue(song.opensTalk)
        session.start(.share)
        XCTAssertTrue(song.opensExport)
        session.start(.rewrite)
        await waitUntil({ !song.isGeneratorBusy })
        XCTAssertEqual(fake.rewriteCalls.map(\.track), [.bass])
        session.start(.take)
        await waitUntil({ !song.isGeneratorBusy })
        XCTAssertEqual(fake.generateCalls, 1)
        session.pauseAll()
    }
}
