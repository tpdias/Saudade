import SwiftUI
import XCTest
@testable import LofiBossa

/// What the library lists, in every layout: its order, and what a search finds.
@MainActor
final class LibraryListTests: XCTestCase {
    // MARK: sort

    func testEachSortOrder() {
        func song(_ name: String, created: Double, edited: Double) -> Project {
            var p = Project(name: name)
            p.createdAt = Date(timeIntervalSince1970: created)
            p.modifiedAt = Date(timeIntervalSince1970: edited)
            return p
        }
        let songs = [song("banjo", created: 3, edited: 10), song("Apple", created: 1, edited: 30), song("cello", created: 2, edited: 20)]
        XCTAssertEqual(LibraryGridView.Sort.lastEdited.sorted(songs).map(\.name), ["Apple", "cello", "banjo"])
        XCTAssertEqual(LibraryGridView.Sort.name.sorted(songs).map(\.name), ["Apple", "banjo", "cello"])
        XCTAssertEqual(LibraryGridView.Sort.created.sorted(songs).map(\.name), ["banjo", "cello", "Apple"])
    }

    /// The choice is kept by these names: changing one would forget what people picked.
    func testTheSortIsReadBackAfterARelaunch() throws {
        let suite = "lfb-sort-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(LibraryGridView.Sort.key, "library.sort")
        XCTAssertEqual(LibraryGridView.Sort.allCases.map(\.rawValue), ["Last Edited", "Name", "Created"])
        AppStorage(wrappedValue: LibraryGridView.Sort.lastEdited, LibraryGridView.Sort.key, store: defaults).wrappedValue = .name
        let again = AppStorage(wrappedValue: LibraryGridView.Sort.lastEdited, LibraryGridView.Sort.key, store: defaults)
        XCTAssertEqual(again.wrappedValue, .name)
    }
}
