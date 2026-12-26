import AVFoundation
import XCTest
@testable import LofiBossa

/// Try Again does what failed again, and a song can be exported more than once, with a Cancel
/// that stops the render.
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
        model = nil; session = nil   // XCTest keeps this test until the run ends: its engine would play on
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

    // MARK: Export

    func testASecondExportStartsAtTheForm() async throws {
        let first = folder.appendingPathComponent("one.mid"), second = folder.appendingPathComponent("two.mid")
        model.beginExport()
        await model.export(format: .midi, range: .whole, to: first)
        XCTAssertEqual(model.exportResult?.url, first)
        model.beginExport()   // the sheet opens again, or Export Another
        XCTAssertNil(model.exportResult, "still showing the last export")
        await model.export(format: .midi, range: .whole, to: second)
        XCTAssertEqual(model.exportResult?.url, second)
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.path))
    }

    func testALoopThatIsGoneIsntExported() {
        model.setLoopRange(2...6)
        model.exportRange = .loop
        model.beginExport()
        XCTAssertEqual(model.exportRange, .loop)
        model.clearLoop()
        model.beginExport()
        XCTAssertEqual(model.exportRange, .whole)
    }

    func testCancellingAnExportStopsItAndLeavesNoFile() async throws {
        let url = folder.appendingPathComponent("out.wav")
        model.exportFormat = .stems   // the longest one
        model.startExport(to: url)
        for _ in 0..<400 where model.exportProgress == 0 { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(model.isExporting, "the window has to answer while it renders")
        XCTAssertLessThan(model.exportProgress, 1)
        model.cancelExport()
        XCTAssertFalse(model.isExporting)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(model.exportResult)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(model.phase, .idle, "cancelling isn't a failure")
    }

    func testTheSongPlaysOnWhileItIsExported() async throws {
        model.play()
        await model.export(format: .wav, range: .whole, to: folder.appendingPathComponent("out.wav"))
        XCTAssertTrue(model.isPlaying)
        XCTAssertGreaterThan(model.position, 0)
        model.pause()
    }

    func testTheFileHasTheWholeSong() async throws {
        let url = folder.appendingPathComponent("out.wav")
        await model.export(format: .wav, range: .whole, to: url)
        XCTAssertEqual(model.exportProgress, 1)
        let (seconds, peak) = try measure(url)
        XCTAssertEqual(seconds, 22.5, accuracy: 0.1)
        XCTAssertGreaterThan(peak, 0.01, "silent")
    }

    /// The mix is the song's: a muted track isn't in the file.
    func testTheExportHasTheSongsMix() async throws {
        for id in TrackID.core { model.setMuted(true, for: id) }
        var mix = model.currentEffects
        mix.vinyl = 0
        model.setEffects(mix)
        let url = folder.appendingPathComponent("out.wav")
        await model.export(format: .wav, range: .whole, to: url)
        XCTAssertLessThan(try measure(url).peak, 0.001)
    }

    private func measure(_ url: URL) throws -> (seconds: Double, peak: Float) {
        let file = try AVAudioFile(forReading: url)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let samples = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        return (Double(file.length) / file.fileFormat.sampleRate, samples.map(abs).max() ?? 0)
    }

    func testExportInTheLibraryOpensTheSongWithTheSheet() throws {
        let project = model.project
        session.selection = .allProjects
        session.export(project)
        XCTAssertEqual(session.selection, .project(project.id))
        XCTAssertEqual(session.activeModel?.opensExport, true)
        let empty = session.store.create(name: "Empty")
        session.export(empty)
        XCTAssertEqual(session.activeModel?.opensExport, false, "nothing to export")
    }
}
