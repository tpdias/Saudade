import XCTest
@testable import LofiBossa

/// Try Again does what failed again.
@MainActor
final class RetryAndExportTests: XCTestCase {
    private var folder: URL!
    private var generator: FakeGeneratorClient!
    private var session: AppSession!
    private var model: ProjectViewModel!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-retry-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = ProjectStore(root: folder.appendingPathComponent("Projects"))
        generator = FakeGeneratorClient()
        session = AppSession(store: store, generator: generator)
        var project = store.create(name: "Song", style: .bossa)
        project.lengthSeconds = 20
        store.update(project)
        session.open(project)
        model = try XCTUnwrap(session.activeModel)
        model.generate()
        await waitUntilIdle()
    }

    override func tearDown() async throws {
        model.teardown()
        try? FileManager.default.removeItem(at: folder)
    }

    private func waitUntilIdle(line: UInt = #line) async {
        for _ in 0..<400 where model.isGeneratorBusy { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.isGeneratorBusy, "still busy", line: line)
    }

    /// Runs `write` with the generator failing, then lets it work and presses Try Again.
    private func failThenRetry(_ write: () -> Void, line: UInt = #line) async {
        generator.failure = FakeGeneratorClient.Failure()
        write()
        await waitUntilIdle(line: line)
        XCTAssertTrue(model.hasFailed, line: line)
        generator.failure = nil
        model.retry()
        await waitUntilIdle(line: line)
        XCTAssertEqual(model.phase, .idle, line: line)
    }

    // MARK: Try Again

    func testTryAgainAfterATakeWritesATake() async {
        await failThenRetry { model.generate() }
        XCTAssertEqual(generator.generateCalls, 3)
        XCTAssertEqual(model.project.versions.count, 2)
    }

    func testTryAgainAfterAnExtendExtends() async {
        await failThenRetry { model.extend(by: 15) }
        XCTAssertEqual(generator.extendCalls, [15, 15])
        XCTAssertEqual(generator.generateCalls, 1, "wrote a new take instead")
        XCTAssertEqual(model.project.currentSnapshot?.lengthSeconds, 35)
    }

    func testTryAgainAfterASectionRewriteKeepsTheSectionAndTheLine() async {
        generator.delay = .milliseconds(50)
        await failThenRetry {
            model.selectSection(track: .bass, from: 4, to: 8)
            model.rewriteSection()
            model.rewrite(.guitar)
        }
        XCTAssertEqual(generator.rewriteCalls.map(\.track), [.bass, .bass, .guitar])
        XCTAssertEqual(generator.rewriteCalls.map(\.range), [4...8, 4...8, nil])
    }

    func testTryAgainAfterAnExportAsksForTheSheet() async {
        await model.export(format: .midi, range: .whole, to: folder.appendingPathComponent("missing/out.mid"))
        guard case .failed = model.phase else { return XCTFail("\(model.phase)") }
        XCTAssertFalse(model.isExporting)
        model.retry()
        XCTAssertTrue(model.opensExport)
        XCTAssertEqual(model.phase, .idle)
        XCTAssertEqual(generator.generateCalls, 1, "wrote a new take instead")
    }

    /// An export that fails while a take is written doesn't make the song look idle.
    func testAnExportFailingDuringATakeShowsOnceTheTakeIsDone() async {
        generator.delay = .milliseconds(2000)
        model.generate()
        await model.export(format: .midi, range: .whole, to: folder.appendingPathComponent("missing/out.mid"))
        XCTAssertTrue(model.isGenerating)
        await waitUntilIdle()
        XCTAssertTrue(model.hasFailed)
        XCTAssertEqual(model.project.versions.count, 2)
        model.retry()
        XCTAssertTrue(model.opensExport)
    }
}
