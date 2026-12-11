import XCTest
@testable import LofiBossa

/// One take is written at a time; the rest wait their turn, and leaving a song while it writes
/// keeps its progress.
@MainActor
final class GenerationQueueTests: XCTestCase {
    func testSecondRequestWaitsAndStartsWhenTheFirstFinishes() {
        let q = GenerationQueue()
        let a = UUID(), b = UUID(), c = UUID()
        var started: [UUID] = []
        q.request(a) { started.append(a) }
        q.request(b) { started.append(b) }
        q.request(c) { started.append(c) }
        XCTAssertEqual(started, [a])
        XCTAssertEqual(q.position(of: b), 1)
        XCTAssertEqual(q.position(of: c), 2)
        q.finished(a)
        XCTAssertEqual(started, [a, b])
        XCTAssertEqual(q.position(of: c), 1)
        q.finished(b); q.finished(c)
        XCTAssertNil(q.running)
    }

    func testLeavingTheLineSkipsThatSong() {
        let q = GenerationQueue()
        let a = UUID(), b = UUID(), c = UUID()
        var started: [UUID] = []
        q.request(a) { started.append(a) }
        q.request(b) { started.append(b) }
        q.request(c) { started.append(c) }
        XCTAssertTrue(q.leave(b))
        q.finished(a)
        XCTAssertEqual(started, [a, c])
    }

    func testAskingTwiceDoesNotQueueTwice() {
        let q = GenerationQueue()
        let a = UUID(), b = UUID()
        q.request(a) {}
        q.request(b) {}
        q.request(b) {}
        XCTAssertEqual(q.waiting, [b])
    }

    func testTwoSongsGenerateOneAfterTheOther() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-queue-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(root: folder)
        let fake = FakeGeneratorClient()
        fake.delay = .milliseconds(200)
        let session = AppSession(store: store, generator: fake)
        let a = store.create(name: "A"), b = store.create(name: "B")
        session.open(a); session.syncActiveModel()
        let first = try XCTUnwrap(session.activeModel)
        first.generate()
        XCTAssertTrue(first.isGenerating)
        session.open(b); session.syncActiveModel()
        let second = try XCTUnwrap(session.activeModel)
        second.generate()
        XCTAssertTrue(second.isQueued)
        XCTAssertEqual(second.queuePosition, 1)
        XCTAssertFalse(second.isGenerating)

        // back to the first song: the same writing view model, not a fresh one
        session.open(a); session.syncActiveModel()
        XCTAssertTrue(session.activeModel === first)
        XCTAssertTrue(first.isGenerating)

        for _ in 0..<100 where !(second.project.hasGenerated && first.project.hasGenerated) {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(first.project.hasGenerated)
        XCTAssertTrue(second.project.hasGenerated)
        XCTAssertFalse(second.isQueued)
    }
}
