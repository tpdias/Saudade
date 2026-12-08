import XCTest
@testable import LofiBossa

/// A song that is playing when the user goes elsewhere keeps playing in the background (the mini
/// player controls it); starting anything else stops it.
@MainActor
final class MiniPlayerTests: XCTestCase {
    private var folder: URL!
    private var store: ProjectStore!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-mini-\(UUID().uuidString)")
        store = ProjectStore(root: folder)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private func playingSession() async -> (AppSession, Project, Project) {
        let a = store.create(name: "A"), b = store.create(name: "B")
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        session.open(a)
        session.activeModel?.generate()
        for _ in 0..<200 where session.activeModel?.project.currentSnapshot == nil { try? await Task.sleep(for: .milliseconds(20)) }
        session.activeModel?.play()
        return (session, a, b)
    }

    func testLeavingAPlayingSongKeepsItPlayingInTheBackground() async {
        let (session, a, _) = await playingSession()
        XCTAssertTrue(session.activeModel?.isPlaying == true)
        session.selection = .allProjects
        XCTAssertNil(session.activeModel)
        XCTAssertEqual(session.backgroundModel?.project.id, a.id)
        XCTAssertTrue(session.backgroundModel?.isPlaying == true)
    }

    func testClosingTheMiniPlayerStopsIt() async {
        let (session, _, _) = await playingSession()
        session.selection = .allProjects
        let model = session.backgroundModel
        session.stopBackground()
        XCTAssertNil(session.backgroundModel)
        XCTAssertFalse(model?.isPlaying ?? true)
    }

    func testComingBackToItTakesItBackAsPlaying() async {
        let (session, a, _) = await playingSession()
        let model = session.activeModel
        session.selection = .allProjects
        session.open(a)
        XCTAssertTrue(session.activeModel === model)
        XCTAssertNil(session.backgroundModel)
        XCTAssertTrue(model?.isPlaying == true)
    }

    func testPlayingAnotherSongStopsTheBackgroundOne() async {
        let (session, _, b) = await playingSession()
        let first = session.activeModel
        session.open(b)   // from the song straight to another: the first goes to the background
        XCTAssertTrue(session.backgroundModel === first)
        session.activeModel?.generate()
        for _ in 0..<200 where session.activeModel?.project.currentSnapshot == nil { try? await Task.sleep(for: .milliseconds(20)) }
        session.activeModel?.play()
        XCTAssertNil(session.backgroundModel)
        XCTAssertFalse(first?.isPlaying ?? true)
    }

    func testAPausedSongIsNotKept() async {
        let (session, _, _) = await playingSession()
        session.activeModel?.pause()
        session.selection = .allProjects
        XCTAssertNil(session.backgroundModel)
    }
}
