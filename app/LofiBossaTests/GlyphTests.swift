import XCTest
@testable import LofiBossa
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// Saudade's glyphs are custom SF Symbols in the app's asset catalog. Every mood, background
/// sound, budget and core track must name one that loads, so no icon silently goes blank.
final class GlyphTests: XCTestCase {

    private func loads(_ glyph: SaudadeGlyph) -> Bool {
        #if canImport(AppKit)
        if glyph.isSystem { return NSImage(systemSymbolName: glyph.name, accessibilityDescription: nil) != nil }
        return NSImage(symbolName: glyph.name, bundle: .main, variableValue: 0) != nil
        #else
        if glyph.isSystem { return UIImage(systemName: glyph.name) != nil }
        return UIImage(named: glyph.name, in: .main, with: nil) != nil
        #endif
    }

    func testAllSaudadeGlyphsLoad() {
        XCTAssertEqual(SaudadeGlyph.all.count, 21)
        XCTAssertEqual(Set(SaudadeGlyph.all).count, 21)
        for glyph in SaudadeGlyph.all {
            XCTAssertFalse(glyph.isSystem, glyph.name)
            XCTAssertTrue(loads(glyph), "\(glyph.name) is missing from Assets.xcassets/Glyphs")
        }
    }

    func testModelsHaveSaudadeGlyphs() {
        for ambience in Ambience.allCases {
            XCTAssertFalse(ambience.glyph.isSystem, ambience.rawValue)
            XCTAssertTrue(loads(ambience.glyph), ambience.rawValue)
        }
        for preset in ScenePreset.all {
            XCTAssertFalse(preset.glyph.isSystem, preset.name)
            XCTAssertTrue(loads(preset.glyph), preset.name)
        }
        for budget in RadioBudget.allCases {
            XCTAssertFalse(budget.glyph.isSystem, budget.rawValue)
            XCTAssertTrue(loads(budget.glyph), budget.rawValue)
        }
        for track in TrackID.core {
            XCTAssertFalse(track.glyph.isSystem, track.rawValue)
            XCTAssertTrue(loads(track.glyph), track.rawValue)
        }
        // Keys, lead and vibes have no Saudade glyph yet and fall back to an SF Symbol.
        for track in TrackID.optional {
            XCTAssertTrue(loads(track.glyph), track.rawValue)
        }
        XCTAssertTrue(loads(.radio))
    }

    /// Distinct moods, sounds and budgets get distinct glyphs.
    func testGlyphsAreDistinct() {
        XCTAssertEqual(Set(Ambience.allCases.map(\.glyph)).count, Ambience.allCases.count)
        XCTAssertEqual(Set(ScenePreset.all.map(\.glyph)).count, ScenePreset.all.count)
        XCTAssertEqual(Set(RadioBudget.allCases.map(\.glyph)).count, RadioBudget.allCases.count)
        XCTAssertEqual(Set(TrackID.allCases.map(\.glyph)).count, TrackID.allCases.count)
    }
}
