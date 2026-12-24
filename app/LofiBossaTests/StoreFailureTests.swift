import SwiftUI
import XCTest
@testable import LofiBossa

/// A save that fails keeps the edit and says so; a song that can't be read is counted, and its
/// file left alone.
@MainActor
final class StoreFailureTests: XCTestCase {
    private var folder: URL!
    private var root: URL!
    private var store: ProjectStore!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-fail-\(UUID().uuidString)")
        root = folder.appendingPathComponent("Projects")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = ProjectStore(root: root)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private var hasFailed: Bool { if case .failed = store.saveState { true } else { false } }

    /// A file where the library's folder should be: nothing can be written.
    private func breakTheDisk() throws { try Data("x".utf8).write(to: root) }
    private func mendTheDisk() throws { try FileManager.default.removeItem(at: root) }

    private func reloaded() -> ProjectStore {
        let again = ProjectStore(root: root)
        again.load()
        return again
    }

    func testAFailedSaveKeepsTheEditForTryAgain() throws {
        try breakTheDisk()
        let song = store.create(name: "First")
        store.flushPendingSaves()
        XCTAssertTrue(hasFailed)
        store.rename(song, to: "Second")
        XCTAssertTrue(hasFailed, "hid the failure while nothing is saved")
        store.retryFailedSaves()
        XCTAssertTrue(hasFailed)
        try mendTheDisk()
        store.retryFailedSaves()
        XCTAssertEqual(store.saveState, .saved)
        XCTAssertEqual(reloaded().projects.map(\.name), ["Second"])
    }

    func testOneSongSavingDoesNotHideAnotherThatDidNot() throws {
        let good = store.create(name: "Good"), bad = store.create(name: "Bad")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let blocked = root.appendingPathComponent(bad.id.uuidString)
        try Data("x".utf8).write(to: blocked)
        store.flushPendingSaves()
        store.rename(good, to: "Better")
        XCTAssertTrue(hasFailed)
        try FileManager.default.removeItem(at: blocked)
        store.retryFailedSaves()
        XCTAssertEqual(store.saveState, .saved)
        XCTAssertEqual(Set(reloaded().projects.map(\.name)), ["Better", "Bad"])
    }

    func testAFolderThatCannotBeSavedSaysSo() throws {
        try breakTheDisk()
        store.createFolder(name: "Rain")
        XCTAssertTrue(hasFailed)
        try mendTheDisk()
        store.retryFailedSaves()
        XCTAssertEqual(store.saveState, .saved)
        XCTAssertEqual(reloaded().folders.map(\.name), ["Rain"])
    }

    func testDeletingForGoodASongThatCouldNotBeSavedClearsTheFailure() throws {
        try breakTheDisk()
        let song = store.create(name: "Gone")
        store.flushPendingSaves()
        store.permanentlyDelete(song)
        XCTAssertEqual(store.saveState, .saved)
    }

    func testAnUnreadableSongIsCountedAndLeftAlone() throws {
        store.create(name: "Fine")
        store.flushPendingSaves()
        let file = root.appendingPathComponent(UUID().uuidString).appendingPathComponent("project.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bytes = Data(#"{"name": "From the future"}"#.utf8)
        try bytes.write(to: file)
        // A folder with no song in it isn't one.
        try FileManager.default.createDirectory(at: root.appendingPathComponent(UUID().uuidString), withIntermediateDirectories: true)

        let again = reloaded()
        XCTAssertEqual(again.projects.map(\.name), ["Fine"])
        XCTAssertEqual(again.unreadableCount, 1)
        again.removeUntouchedLeftovers()
        again.flushPendingSaves()
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        again.dismissUnreadableNotice()
        XCTAssertEqual(again.unreadableCount, 0)
    }

    #if os(macOS)
    /// With both banners up, the detail asks for no height of its own at almost no width.
    func testTheBannersCannotStretchTheWindow() throws {
        try breakTheDisk()
        store.create(name: "A")
        store.flushPendingSaves()
        XCTAssertTrue(hasFailed)
        let host = NSHostingController(rootView: Color.clear.storeNotices(store))
        XCTAssertLessThan(host.sizeThatFits(in: CGSize(width: 1, height: 1)).height, 100)
        let bare = NSHostingController(rootView: StoreNotices(store: store))
        XCTAssertGreaterThan(bare.sizeThatFits(in: CGSize(width: 1, height: 1)).height, 100, "the banner isn't up")
    }
    #endif
}
