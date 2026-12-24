import XCTest
@testable import LofiBossa

/// Folders in the library: nesting, moving songs, deleting, and surviving a relaunch.
@MainActor
final class FolderTests: XCTestCase {
    private var folder: URL!
    private var store: ProjectStore!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-folders-\(UUID().uuidString)")
        store = ProjectStore(root: folder)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    func testSongsGoInFoldersAndFoldersNest() {
        let work = store.createFolder(name: "Work")
        let rain = store.createFolder(name: "Rain", in: work.id)
        let song = store.create(name: "A")
        store.move(song.id, to: rain.id)
        XCTAssertEqual(store.songs(in: rain.id).map(\.name), ["A"])
        XCTAssertTrue(store.songs(in: nil).isEmpty)
        XCTAssertEqual(store.folders(in: work.id).map(\.name), ["Rain"])
        XCTAssertEqual(store.path(to: rain.id).map(\.name), ["Work", "Rain"])
    }

    func testMovingASongDoesNotCountAsAnEdit() {
        let f = store.createFolder(name: "F")
        let song = store.create(name: "A")
        let before = store.projects.first { $0.id == song.id }!.modifiedAt
        store.move(song.id, to: f.id)
        XCTAssertEqual(store.projects.first { $0.id == song.id }!.modifiedAt, before)
    }

    func testAFolderCannotGoInsideItself() {
        let a = store.createFolder(name: "A")
        let b = store.createFolder(name: "B", in: a.id)
        store.moveFolder(a.id, to: b.id)
        XCTAssertNil(store.folder(a.id)?.parentID)
        store.moveFolder(a.id, to: a.id)
        XCTAssertNil(store.folder(a.id)?.parentID)
    }

    func testDeletingAFolderMovesItsContentsUp() {
        let outer = store.createFolder(name: "Outer")
        let inner = store.createFolder(name: "Inner", in: outer.id)
        let song = store.create(name: "S")
        store.move(song.id, to: inner.id)
        store.deleteFolder(inner.id)
        XCTAssertNil(store.folder(inner.id))
        XCTAssertEqual(store.songs(in: outer.id).map(\.name), ["S"])
        store.deleteFolder(outer.id)
        XCTAssertEqual(store.songs(in: nil).map(\.name), ["S"])
    }

    // MARK: the folder commands every layout shares

    func testNewFolderFromASongsMenuPutsTheSongInIt() throws {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let song = store.create(name: "Open")
        let outer = store.createFolder(name: "Outer")
        session.open(song)
        let made = try XCTUnwrap(FolderPrompt.new(parent: outer.id, song: song.id).commit(name: " Rain ", in: session))
        XCTAssertEqual(store.folder(made.id)?.name, "Rain")
        XCTAssertEqual(store.folder(made.id)?.parentID, outer.id)
        XCTAssertEqual(store.songs(in: made.id).map(\.name), ["Open"])
        XCTAssertEqual(session.activeModel?.project.folderID, made.id, "the open song has its own copy")
    }

    func testRenamingAFolderWithNoNameKeepsTheOldOne() {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let f = store.createFolder(name: "Rain")
        FolderPrompt.rename(f).commit(name: "  ", in: session)
        XCTAssertEqual(store.folder(f.id)?.name, "Rain")
        XCTAssertNil(FolderPrompt.rename(f).commit(name: "Sun", in: session))
        XCTAssertEqual(store.folders.map(\.name), ["Sun"])
    }

    func testDeletingTheFolderBeingLookedAtGoesBackToTheLibraryAndSaysWhereItsSongsGo() {
        let session = AppSession(store: store, generator: FakeGeneratorClient())
        let outer = store.createFolder(name: "Outer"), inner = store.createFolder(name: "Inner", in: outer.id)
        let song = store.create(name: "S")
        session.move(song.id, to: inner.id)
        XCTAssertTrue(store.deletionMessage(for: inner).contains("Outer"))
        XCTAssertFalse(store.deletionMessage(for: outer).contains("Outer"))
        session.selection = .folder(inner.id)
        session.deleteFolder(inner.id)
        XCTAssertEqual(session.selection, .allProjects)
        XCTAssertEqual(store.songs(in: outer.id).map(\.name), ["S"])
    }

    func testFoldersAndMembershipSurviveARelaunch() async {
        let f = store.createFolder(name: "Keep")
        let song = store.create(name: "S")
        store.move(song.id, to: f.id)
        store.flushPendingSaves()
        let again = ProjectStore(root: folder)
        again.load()
        XCTAssertEqual(again.folders.map(\.name), ["Keep"])
        XCTAssertEqual(again.songs(in: f.id).map(\.name), ["S"])
    }

    /// A folders file that can't be read is kept under another name before a folder change writes
    /// over it, and only once.
    func testAnUnreadableFoldersFileIsKeptBeforeItIsOverwritten() throws {
        let broken = Data("[{\"name\": \"Wor".utf8)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try broken.write(to: folder.appendingPathComponent("folders.json"))
        store.load()
        XCTAssertTrue(store.folders.isEmpty)
        store.createFolder(name: "New")
        store.createFolder(name: "Newer")
        let copies = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("folders") && $0.lastPathComponent != "folders.json" }
        XCTAssertEqual(try copies.map { try Data(contentsOf: $0) }, [broken])
        let again = ProjectStore(root: folder)
        again.load()
        XCTAssertEqual(again.folders.map(\.name).sorted(), ["New", "Newer"])
    }

    func testASongInAMissingFolderCountsAsAtTheTop() {
        let f = store.createFolder(name: "Gone")
        let song = store.create(name: "S")
        store.move(song.id, to: f.id)
        // the folder vanishes without going through deleteFolder (an older file, say)
        let again = ProjectStore(root: folder)
        store.flushPendingSaves()
        again.load()
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("folders.json"))
        again.load()
        XCTAssertEqual(again.songs(in: nil).map(\.name), ["S"])
    }
}

/// The rhythm part that drops out mid-song is found so only that stretch is written again.
final class SilentStretchTests: XCTestCase {
    private func hits(_ times: [Double]) -> [Note] { times.map { Note(pitch: 36, start: $0, duration: 0.1, velocity: 90) } }

    func testFindsALongGapAndIgnoresShortOnes() {
        let notes = hits([0, 1, 2, 3, 4, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39])
        let gaps = MusicEngine.silentStretches(notes, seconds: 40, longerThan: 5)
        XCTAssertEqual(gaps.count, 1)
        XCTAssertEqual(gaps.first?.lowerBound, 4)
        XCTAssertEqual(gaps.first?.upperBound, 20)
    }

    func testAWhollySilentTrackIsLeftToTheRetry() {
        XCTAssertTrue(MusicEngine.silentStretches([], seconds: 40, longerThan: 5).isEmpty)
    }
}
