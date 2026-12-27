import XCTest
@testable import LofiBossa

/// `GeneratorClient.prepare(style:)`: a style picked ahead of Generate gets its model ready then,
/// and `.loadingModel` meanwhile still lets a job start (it waits for that load).
@MainActor
final class GeneratorPrepareTests: XCTestCase {
    private var folder: URL!
    private var store: ProjectStore!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-prepare-\(UUID().uuidString)")
        store = ProjectStore(root: folder)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testSwitchingAProjectsStylePreparesTheNewOneOnly() {
        let fake = FakeGeneratorClient()
        let model = ProjectViewModel(project: store.create(style: .lofi), store: store, generator: fake)
        defer { model.teardown() }
        model.setStyle(.lofi)
        XCTAssertEqual(fake.preparedStyles, [], "the same style: nothing to load")
        model.setStyle(.bossa)
        XCTAssertEqual(fake.preparedStyles, [.bossa])
        model.apply(ScenePreset.all.first { $0.style == .lofi }!)
        XCTAssertEqual(fake.preparedStyles, [.bossa, .lofi], "a mood of the other style prepares it too")
    }

    func testAJobCanStartWhileAModelIsLoading() async throws {
        let fake = FakeGeneratorClient()
        fake.currentStatus = .loadingModel
        let project = store.create(style: .bossa)
        let model = ProjectViewModel(project: project, store: store, generator: fake)
        defer { model.teardown() }
        model.generate()
        for _ in 0..<400 where model.project.versions.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.project.versions.count, 1, "Generate waits for the load instead of refusing")
    }

    func testTheLoadingStatusReadsAsGettingTheModelReady() {
        XCTAssertTrue(GeneratorStatus.ready.acceptsJobs)
        XCTAssertTrue(GeneratorStatus.loadingModel.acceptsJobs)
        XCTAssertFalse(GeneratorStatus.starting.acceptsJobs)
        XCTAssertFalse(GeneratorStatus.offline(reason: nil).acceptsJobs)
        XCTAssertEqual(GeneratorStatus.loadingModel.waitingLabel, L("Getting the model ready…"))
        XCTAssertEqual(GeneratorStatus.loadingModel.label, L("Getting the model ready…"))
        XCTAssertEqual(GeneratorStatus.starting.waitingLabel, L("Starting…"))
    }

    func testTheBandSaysTheModelIsGettingReady() {
        let fake = FakeGeneratorClient()
        fake.currentStatus = .loadingModel
        let model = ProjectViewModel(project: store.create(style: .lofi), store: store, generator: fake)
        defer { model.teardown() }
        XCTAssertEqual(model.bandMeta, L("Getting the model ready…"))
        fake.currentStatus = .ready
        XCTAssertTrue(model.bandMeta.hasPrefix(MusicStyle.lofi.title))
    }

    /// Without model files (this test bundle has none) there is nothing to load: `prepare`
    /// returns at once and the status stays as it was.
    func testOnDevicePrepareWithoutModelsDoesNothing() async throws {
        let client = OnDeviceGeneratorClient()
        for _ in 0..<1000 where client.currentStatus == .starting { try await Task.sleep(for: .milliseconds(10)) }
        let before = client.currentStatus
        try XCTSkipIf(before == .ready, "model files are present in this run")
        client.prepare(style: .bossa)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(client.currentStatus, before)
    }
}
