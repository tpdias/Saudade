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

    /// The button on every layout: another take can be lined up behind one being written, Stop
    /// stops only that one, and the one in line is written next.
    func testAnotherTakeCanBeAskedForWhileOneIsWrittenAndStopStopsOnlyThatOne() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-queue-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(root: folder)
        let fake = FakeGeneratorClient()
        fake.delay = .milliseconds(150)
        let session = AppSession(store: store, generator: fake)
        session.open(store.create(name: "S"))
        let model = try XCTUnwrap(session.activeModel)
        XCTAssertTrue(model.canAskForTake)
        XCTAssertFalse(model.isTakeUnderWay)
        model.generate()
        XCTAssertTrue(model.isTakeUnderWay)
        XCTAssertTrue(model.canAskForTake)
        fake.currentStatus = .loadingModel   // the first take loads the model: still allowed
        XCTAssertTrue(model.canAskForTake)
        fake.currentStatus = .ready
        model.generate()
        XCTAssertEqual(model.queuedTakes, 1)
        model.cancelGenerate()
        for _ in 0..<200 where model.isGeneratorBusy { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertFalse(model.isTakeUnderWay)
        XCTAssertEqual(model.project.versions.count, 1)
        XCTAssertEqual(fake.generateCalls, 2)
    }

    /// An extend isn't in the line, so a take asked for meanwhile would start on top of it.
    func testNoTakeStartsOnTopOfAnExtend() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-queue-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(root: folder)
        let fake = FakeGeneratorClient()
        let session = AppSession(store: store, generator: fake)
        session.open(store.create(name: "S"))
        let model = try XCTUnwrap(session.activeModel)
        model.generate()
        for _ in 0..<200 where model.isGeneratorBusy { try await Task.sleep(for: .milliseconds(20)) }
        fake.delay = .milliseconds(150)
        model.extend(by: 15)
        XCTAssertTrue(model.isGenerating)
        XCTAssertFalse(model.canAskForTake)
        model.generate()
        XCTAssertEqual(fake.generateCalls, 1)
        for _ in 0..<200 where model.isGeneratorBusy { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(model.project.versions.count, 2)
    }

    func testRewritesLineUpWhileOneIsWritten() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-rw-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(root: folder)
        let fake = FakeGeneratorClient()
        fake.delay = .milliseconds(150)
        let session = AppSession(store: store, generator: fake)
        let song = store.create(name: "S")
        session.open(song); session.syncActiveModel()
        let model = try XCTUnwrap(session.activeModel)
        model.generate()
        // The take is saved a moment before the model is free again: wait for both, or the
        // bass rewrite below is lined up instead of started.
        for _ in 0..<100 where !model.project.hasGenerated || model.isGeneratorBusy { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(model.project.hasGenerated)
        XCTAssertFalse(model.isGeneratorBusy)
        let before = model.project.versions.count
        model.rewrite(.bass)
        XCTAssertEqual(model.rewritingTrack, .bass)
        model.rewrite(.guitar)       // not blocked: waits for the bass
        model.rewrite(.guitar)       // asking twice does not line it up twice
        XCTAssertEqual(model.rewriteSlot(of: .guitar), 1)
        XCTAssertEqual(model.queuedRewrites.count, 1)
        for _ in 0..<100 where model.project.versions.count < before + 2 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(model.project.versions.count, before + 2)
        XCTAssertNil(model.rewriteSlot(of: .guitar))
    }
}
