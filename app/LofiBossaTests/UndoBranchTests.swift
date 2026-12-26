import XCTest
@testable import LofiBossa

/// Undo goes to the version each one was made from, and Redo back along the path just undone,
/// also after going back and changing something else. Songs saved before that was recorded open
/// and behave as they did.
@MainActor
final class UndoBranchTests: XCTestCase {
    private var folder: URL!
    private var store: ProjectStore!
    private var generator: FakeGeneratorClient!
    private var model: ProjectViewModel!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-undo-\(UUID().uuidString)")
        store = ProjectStore(root: folder)
        generator = FakeGeneratorClient()
        var project = store.create(name: "Song", style: .bossa)
        project.lengthSeconds = 20
        store.update(project)
        model = ProjectViewModel(project: project, store: store, generator: generator)
        model.generate()
        await waitUntilIdle()
    }

    override func tearDown() async throws {
        model.teardown()
        model = nil   // XCTest keeps this test until the run ends: its engine would play on
        try? FileManager.default.removeItem(at: folder)
    }

    private func waitUntilIdle(line: UInt = #line) async {
        for _ in 0..<400 where model.isGeneratorBusy { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.isGeneratorBusy, "still busy", line: line)
    }

    /// Another version: a small edit of the bass.
    private func edit(at start: Double) {
        model.selectSection(track: .bass, from: start, to: start + 1)
        model.deleteSection()
    }

    private var current: Int? { model.project.current?.number }

    private func undoAll() -> [Int] {
        var path: [Int] = []
        while model.canUndoVersion, path.count < 20 { model.undoVersion(); path.append(current ?? 0) }
        return path
    }
    private func redoAll() -> [Int] {
        var path: [Int] = []
        while model.canRedoVersion, path.count < 20 { model.redoVersion(); path.append(current ?? 0) }
        return path
    }

    /// Versions 1-5, back to 3, then an edit: 6.
    private func branch() {
        for start in [0.0, 2, 4, 6] { edit(at: start) }
        XCTAssertEqual(current, 5)
        model.undoVersion(); model.undoVersion()
        XCTAssertEqual(current, 3)
        edit(at: 8)
        XCTAssertEqual(current, 6)
    }

    func testUndoAfterABranchGoesToWhereItWasMade() {
        branch()
        XCTAssertFalse(model.canRedoVersion)
        XCTAssertEqual(undoAll(), [3, 2, 1])
        XCTAssertEqual(redoAll(), [2, 3, 6])
        XCTAssertEqual(model.project.versions.count, 6, "4 and 5 stay in Versions")
    }

    func testRedoReturnsAlongThePathJustUndone() {
        for start in [0.0, 2] { edit(at: start) }
        XCTAssertEqual(undoAll(), [2, 1])
        XCTAssertNil(model.undoTitle)
        XCTAssertEqual(model.redoTitle, model.project.versions[1].kind.title)
        XCTAssertEqual(redoAll(), [2, 3])
        XCTAssertNil(model.redoTitle)
        XCTAssertEqual(model.undoTitle, model.project.versions[2].kind.title)
    }

    func testABranchSurvivesARelaunch() throws {
        branch()
        store.flushPendingSaves()
        let again = ProjectStore(root: folder)
        again.load()
        model.teardown()
        model = ProjectViewModel(project: try XCTUnwrap(again.projects.first), store: again, generator: generator)
        XCTAssertEqual(undoAll(), [3, 2, 1])
        // Reopened at 3 with nothing undone since: Redo goes to the newest one made from it.
        model.redoVersion(); model.redoVersion()
        model = ProjectViewModel(project: model.project, store: again, generator: generator)
        XCTAssertEqual(current, 3)
        XCTAssertEqual(redoAll(), [6])
    }

    /// A rewrite asked for on one take that lands after Undo went to another belongs to its own.
    func testARewriteLandingAfterUndoIsMadeFromItsTake() async {
        model.generate()
        await waitUntilIdle()
        generator.delay = .milliseconds(100)
        model.rewrite(.bass)
        model.undoVersion()
        XCTAssertEqual(current, 1)
        await waitUntilIdle()
        XCTAssertEqual(current, 3)
        model.undoVersion()
        XCTAssertEqual(current, 2)
    }

    // MARK: songs saved before

    /// A project.json as the app wrote it before `madeFrom` (notes shortened).
    private static let old = #"""
    {"name":"Old song","style":"lofi","model":"fineTuned","createdAt":"2026-12-24T10:53:48Z","modifiedAt":"2026-12-24T10:53:48Z","versions":[{"number":1,"kind":{"newTake":{"seed":2145569785}},"isKept":false,"id":"46B7C097-465F-4698-A6E0-B1A902D41456","createdAt":"2026-12-24T10:53:48Z","snapshot":{"detectedKey":"auto","beatOffset":0,"lengthSeconds":20,"tracks":[{"isLocked":false,"isMuted":false,"isSoloed":false,"notes":[{"start":0,"duration":0.225,"velocity":80,"pitch":61},{"start":0.5,"duration":0.225,"velocity":80,"pitch":63}],"volume":0.7,"instrument":"Electric Piano","id":"piano","effects":{"grit":0.15,"echo":0,"reverb":0,"warmth":0.25,"pan":0}},{"isLocked":false,"isSoloed":false,"isMuted":false,"notes":[{"duration":0.225,"start":0,"pitch":53,"velocity":80},{"duration":0.225,"start":0.5,"pitch":55,"velocity":80}],"volume":0.7,"instrument":"Jazz Guitar","id":"guitar","effects":{"warmth":0,"echo":0,"reverb":0,"pan":0,"grit":0}},{"isLocked":false,"isMuted":false,"isSoloed":false,"notes":[{"start":0,"velocity":80,"pitch":37,"duration":0.225},{"start":0.5,"velocity":80,"pitch":39,"duration":0.225}],"volume":0.7,"instrument":"Fingered Bass","id":"bass","effects":{"warmth":0,"grit":0,"echo":0,"pan":0,"reverb":0}},{"isLocked":false,"isMuted":false,"isSoloed":false,"notes":[{"duration":0.225,"start":0,"pitch":36,"velocity":80},{"start":0.5,"velocity":80,"pitch":38,"duration":0.225}],"volume":0.7,"instrument":"Room Kit","id":"drums","effects":{"warmth":0.15,"pan":0,"grit":0.25,"echo":0,"reverb":0}}],"style":"lofi","effects":{"wobble":0.45,"warmth":0.7,"reverb":0.3,"tape":0.5,"vinyl":0.4,"pump":0.35,"background":{"level":0.5,"ambience":"none"}},"seed":2145569785,"tempo":90},"changedTracks":["guitar","piano","drums","bass"]},{"number":2,"kind":{"sectionEdit":{"_1":"Deleted bass 0:00–0:02","_0":"bass"}},"isKept":false,"id":"39CD2F73-B85E-474F-B23B-4D1C5A33BF53","createdAt":"2026-12-24T10:53:48Z","snapshot":{"detectedKey":"auto","beatOffset":0,"lengthSeconds":20,"tracks":[{"isLocked":false,"notes":[{"duration":0.225,"start":0,"pitch":61,"velocity":80},{"duration":0.225,"start":0.5,"pitch":63,"velocity":80}],"volume":0.7,"isSoloed":false,"effects":{"warmth":0.25,"reverb":0,"echo":0,"pan":0,"grit":0.15},"id":"piano","isMuted":false,"instrument":"Electric Piano"},{"isLocked":false,"notes":[{"duration":0.225,"start":0,"velocity":80,"pitch":53},{"duration":0.225,"start":0.5,"velocity":80,"pitch":55}],"volume":0.7,"isSoloed":false,"effects":{"pan":0,"grit":0,"warmth":0,"echo":0,"reverb":0},"id":"guitar","isMuted":false,"instrument":"Jazz Guitar"},{"isLocked":false,"notes":[{"pitch":45,"start":2,"duration":0.225,"velocity":80},{"pitch":47,"start":2.5,"duration":0.225,"velocity":80}],"isSoloed":false,"volume":0.7,"effects":{"echo":0,"grit":0,"reverb":0,"warmth":0,"pan":0},"id":"bass","isMuted":false,"instrument":"Fingered Bass"},{"isLocked":false,"notes":[{"pitch":36,"duration":0.225,"start":0,"velocity":80},{"pitch":38,"duration":0.225,"start":0.5,"velocity":80}],"isSoloed":false,"volume":0.7,"effects":{"grit":0.25,"echo":0,"pan":0,"reverb":0,"warmth":0.15},"id":"drums","isMuted":false,"instrument":"Room Kit"}],"effects":{"wobble":0.45,"warmth":0.7,"reverb":0.3,"tape":0.5,"vinyl":0.4,"pump":0.35,"background":{"ambience":"none","level":0.5}},"style":"lofi","seed":2145569785,"tempo":90},"changedTracks":["bass"]},{"number":3,"kind":{"rewrite":{"_0":"piano"}},"isKept":false,"id":"0B9DE6FD-D647-4E83-8EC9-62470DF545F6","createdAt":"2026-12-24T10:53:48Z","snapshot":{"detectedKey":"auto","beatOffset":0,"lengthSeconds":20,"tracks":[{"isLocked":false,"notes":[{"velocity":80,"start":0,"pitch":63,"duration":0.225},{"velocity":80,"start":0.5,"pitch":65,"duration":0.225}],"volume":0.7,"isSoloed":false,"effects":{"reverb":0,"grit":0.15,"echo":0,"warmth":0.25,"pan":0},"id":"piano","isMuted":false,"instrument":"Electric Piano"},{"isLocked":false,"notes":[{"duration":0.225,"velocity":80,"pitch":53,"start":0},{"duration":0.225,"velocity":80,"pitch":55,"start":0.5}],"isSoloed":false,"volume":0.7,"effects":{"reverb":0,"pan":0,"grit":0,"warmth":0,"echo":0},"id":"guitar","isMuted":false,"instrument":"Jazz Guitar"},{"isLocked":false,"notes":[{"duration":0.225,"start":2,"velocity":80,"pitch":45},{"duration":0.225,"start":2.5,"velocity":80,"pitch":47}],"volume":0.7,"isSoloed":false,"effects":{"grit":0,"reverb":0,"pan":0,"echo":0,"warmth":0},"id":"bass","isMuted":false,"instrument":"Fingered Bass"},{"isLocked":false,"notes":[{"pitch":36,"duration":0.225,"velocity":80,"start":0},{"pitch":38,"duration":0.225,"velocity":80,"start":0.5}],"isSoloed":false,"volume":0.7,"effects":{"pan":0,"grit":0.25,"reverb":0,"echo":0,"warmth":0.15},"id":"drums","isMuted":false,"instrument":"Room Kit"}],"style":"lofi","effects":{"wobble":0.45,"warmth":0.7,"reverb":0.3,"tape":0.5,"vinyl":0.4,"pump":0.35,"background":{"level":0.5,"ambience":"none"}},"seed":2145569785,"tempo":90},"changedTracks":["piano"]}],"currentVersionID":"0B9DE6FD-D647-4E83-8EC9-62470DF545F6","lengthSeconds":15,"id":"1D205F0B-476E-4ED9-B60D-DE2C0EF1D1C8"}
    """#

    private func openOldSong() throws -> (url: URL, bytes: Data) {
        let bytes = Data(Self.old.utf8)
        let id = try XCTUnwrap(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])["id"] as? String
        let root = folder.appendingPathComponent("Old")
        let url = root.appendingPathComponent(try XCTUnwrap(id)).appendingPathComponent("project.json")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url)
        let library = ProjectStore(root: root)
        library.load()
        model.teardown()
        store = library
        model = ProjectViewModel(project: try XCTUnwrap(library.projects.first), store: library, generator: generator)
        return (url, bytes)
    }

    func testAnOldSongOpensAndIsNotRewritten() throws {
        let (url, bytes) = try openOldSong()
        XCTAssertEqual(model.project.name, "Old song")
        XCTAssertEqual(model.project.versions.map(\.number), [1, 2, 3])
        XCTAssertTrue(model.project.versions.allSatisfy { $0.madeFrom == nil })
        XCTAssertEqual(model.project.currentSnapshot?.track(.piano).notes.map(\.pitch), [63, 65])
        store.flushPendingSaves()
        XCTAssertEqual(try Data(contentsOf: url), bytes, "opening it changed the file")
    }

    func testAnOldSongUndoesInOrder() throws {
        _ = try openOldSong()
        XCTAssertEqual(undoAll(), [2, 1])
        XCTAssertEqual(redoAll(), [2, 3])
        // Reopened at 1: Redo still steps forward.
        _ = undoAll()
        model = ProjectViewModel(project: model.project, store: store, generator: generator)
        XCTAssertEqual(redoAll(), [2, 3])
    }

    func testAnOldSongBranchesFromNowOn() throws {
        _ = try openOldSong()
        model.undoVersion()
        edit(at: 2)
        XCTAssertEqual(current, 4)
        model.undoVersion()
        XCTAssertEqual(current, 2)
        model.redoVersion()
        XCTAssertEqual(current, 4)
    }
}
