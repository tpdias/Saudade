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
        var entries: [GenerationQueue.Entry] = []
        for id in [a, b, c] { q.request(id) { e in started.append(id); entries.append(e) } }
        XCTAssertEqual(started, [a])
        XCTAssertEqual(q.position(of: b), 1)
        XCTAssertEqual(q.position(of: c), 2)
        q.finished(entries[0])
        XCTAssertEqual(started, [a, b])
        XCTAssertEqual(q.position(of: c), 1)
        q.finished(entries[1]); q.finished(entries[2])
        XCTAssertNil(q.running)
    }

    func testOneSongCanLineUSeveralTakes() {
        let q = GenerationQueue()
        let a = UUID(), b = UUID()
        var order: [UUID] = []
        var entries: [GenerationQueue.Entry] = []
        for id in [a, a, b, a] { q.request(id) { e in order.append(id); entries.append(e) } }
        XCTAssertEqual(q.count(of: a), 2)
        XCTAssertEqual(q.position(of: b), 2)
        for i in 0..<4 { q.finished(entries[i]) }
        XCTAssertEqual(order, [a, a, b, a])
    }

    func testLeavingTheLineSkipsThatSongsTakes() {
        let q = GenerationQueue()
        let a = UUID(), b = UUID(), c = UUID()
        var order: [UUID] = []
        var entries: [GenerationQueue.Entry] = []
        for id in [a, b, b, c] { q.request(id) { e in order.append(id); entries.append(e) } }
        XCTAssertTrue(q.leave(b))
        q.finished(entries[0])
        XCTAssertEqual(order, [a, c])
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
        // the same song can line up another take while it waits, and the writing one can too
        second.generate()
        first.generate()
        XCTAssertEqual(second.queuedTakes, 2)
        XCTAssertEqual(first.queuedTakes, 1)

        // back to the first song: the same writing view model, not a fresh one
        session.open(a); session.syncActiveModel()
        XCTAssertTrue(session.activeModel === first)
        XCTAssertTrue(first.isGenerating)

        for _ in 0..<200 where first.project.versions.count < 2 || second.project.versions.count < 2 {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(first.project.versions.count, 2)
        XCTAssertEqual(second.project.versions.count, 2)
        XCTAssertFalse(second.isQueued)
    }
}
