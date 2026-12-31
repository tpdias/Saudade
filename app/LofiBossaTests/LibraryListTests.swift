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

    // MARK: search

    private let english = Locale(identifier: "en_US")

    private func song(_ name: String, style: MusicStyle = .lofi, key: String? = nil) -> Project {
        var p = Project(name: name)
        p.style = style
        p.key = key
        return p
    }

    func testSearchFindsTheNameAsBefore() {
        let s = song("Café at Dawn")
        for query in ["", "  ", "dawn", "cafe", "É AT", "awn"] { XCTAssertTrue(SongSearch.matches(s, query, locale: english), query) }
        XCTAssertFalse(SongSearch.matches(s, "dusk", locale: english))
        XCTAssertFalse(SongSearch.matches(s, "-", locale: english))
    }

    func testSearchFindsTheStyleHoweverItIsTyped() {
        let lofi = song("One"), bossa = song("Two", style: .bossa)
        for query in ["lofi", "Lo-Fi", "lo fi", "LOFI"] {
            XCTAssertTrue(SongSearch.matches(lofi, query, locale: english), query)
            XCTAssertFalse(SongSearch.matches(bossa, query, locale: english), query)
        }
        for query in ["bossa", "nova", "Bossa Nova"] { XCTAssertTrue(SongSearch.matches(bossa, query, locale: english), query) }
        XCTAssertFalse(SongSearch.matches(bossa, "ova", locale: english), "only the start of a word")
    }

    func testSearchFindsTheKeyAsTheReaderSeesIt() {
        let s = song("One", key: "C# minor")
        for query in ["c# minor", "C♯", "minor", "c#min"] { XCTAssertTrue(SongSearch.matches(s, query, locale: english), query) }
        XCTAssertFalse(SongSearch.matches(s, "C minor", locale: english))
        XCTAssertFalse(SongSearch.matches(s, "major", locale: english))
        let la = song("One", key: "A minor")
        XCTAssertTrue(SongSearch.matches(la, "la men", locale: Locale(identifier: "pt_BR")))
        XCTAssertTrue(SongSearch.matches(la, "moll", locale: Locale(identifier: "de_DE")))
        XCTAssertTrue(SongSearch.matches(la, "小调", locale: Locale(identifier: "zh_Hans")))
        XCTAssertFalse(SongSearch.matches(la, "la menor", locale: english))
    }

    func testSearchFindsTheKeyTheSongWasHeardIn() {
        var s = song("One")
        var snapshot = SongSnapshot.empty(style: .lofi, length: 20)
        snapshot.detectedKey = "G major"
        let version = Version(number: 1, createdAt: .now, kind: .newTake(seed: 1), changedTracks: [], snapshot: snapshot)
        s.versions = [version]
        s.currentVersionID = version.id
        XCTAssertTrue(SongSearch.matches(s, "g major", locale: english))
        s.key = "D minor"   // the one chosen is the one shown
        XCTAssertFalse(SongSearch.matches(s, "g major", locale: english))
    }

    func testSearchFindsTheMoodASongWasStartedFrom() throws {
        let rainy = ScenePreset.all[0], name = localizedName(rainy.name)
        var draft = ProjectDraft()
        draft.apply(rainy)
        draft.name = "One"
        draft.tempo = 90   // changed since: still that mood
        var s = Project(name: "")
        draft.apply(to: &s)
        XCTAssertTrue(SongSearch.matches(s, name))
        XCTAssertFalse(SongSearch.matches(s, localizedName(ScenePreset.all[4].name)))
        let decoded = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(decoded.songMood, rainy)
    }

    func testAnOlderSongIsFoundByTheMoodItStillMatches() {
        var draft = ProjectDraft()
        draft.apply(ScenePreset.all[3])
        var s = Project(name: "One")
        draft.apply(to: &s)
        s.mood = nil   // saved before moods were kept
        XCTAssertEqual(s.songMood, ScenePreset.all[3])
        s.tempo = 100
        XCTAssertNil(s.songMood)
        XCTAssertNil(Project(name: "Plain").songMood)
    }

    func testAMoodAppliedToAnOpenSongIsKeptUntilTheStyleChanges() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-mood-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(root: folder)
        let model = ProjectViewModel(project: store.create(name: "One", style: .bossa), store: store, generator: FakeGeneratorClient())
        model.apply(ScenePreset.all[0])
        XCTAssertEqual(store.projects.first?.songMood, ScenePreset.all[0])
        model.setStyle(.bossa)
        XCTAssertNil(store.projects.first?.songMood)
    }

    func testASongStartedFromAMoodHasItsPictureUntilItHasItsOwn() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-cover-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(root: folder)
        for mood in ScenePreset.all {
            var draft = ProjectDraft()
            draft.apply(mood)
            XCTAssertTrue(try XCTUnwrap(store.cover(of: store.create(from: draft))) === CoverArt.mood(mood.name), mood.name)
        }
        XCTAssertNil(store.cover(of: store.create(from: ProjectDraft())), "started from Empty: no picture")

        var draft = ProjectDraft()
        draft.apply(ScenePreset.all[0])
        let model = ProjectViewModel(project: store.create(from: draft), store: store, generator: FakeGeneratorClient())
        XCTAssertFalse(model.hasPicture, "the mood's picture is not one to remove")
        let own = try XCTUnwrap(ProjectStore.downscaledJPEG(Self.onePixelPNG, maxPixels: 8))
        try model.setPicture(own)
        XCTAssertTrue(model.hasPicture)
        XCTAssertFalse(model.picture === CoverArt.mood(ScenePreset.all[0].name))
        model.removePicture()
        XCTAssertTrue(model.picture === CoverArt.mood(ScenePreset.all[0].name), "back to the mood's")
    }

    private static let onePixelPNG = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")!

    func testTheSongRecordRunsOnceRoundAndItsRingsStayApart() {
        XCTAssertEqual(SongRecord.turn(at: 30, of: 60), 0.5)
        XCTAssertEqual(SongRecord.turn(at: 90, of: 60), 1)
        XCTAssertEqual(SongRecord.turn(at: 5, of: 0), 0)
        XCTAssertEqual(SongRecord.angle(0).degrees, -90, "the song starts at the top")
        for count in 1...TrackID.allCases.count {
            let rings = (0..<count).map { SongRecord.ring($0, of: count) }
            XCTAssertLessThanOrEqual(rings[0].outer, 1)
            XCTAssertGreaterThan(rings[count - 1].inner, 0.38, "clear of the play label")
            for (outside, inside) in zip(rings, rings.dropFirst()) { XCTAssertEqual(outside.inner, inside.outer, accuracy: 1e-9) }
        }
    }
}
