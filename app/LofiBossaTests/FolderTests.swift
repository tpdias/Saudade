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
