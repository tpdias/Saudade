import XCTest
import SwiftUI
import AppKit
@testable import LofiBossa

/// The Saudade design-system tokens against docs/design/saudade/assets/Handoff/saudade-tokens.json,
/// and their resolution in all four appearances.
final class SaudadeTokenTests: XCTestCase {
    private static let json: [String: Any] = {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/design/saudade/assets/Handoff/saudade-tokens.json")
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            fatalError("Missing \(url.path)")
        }
        return object
    }()

    private static var colors: [String: [String: Any]] { json["color"] as! [String: [String: Any]] }

    private static let appearanceKeys: [(SaudadeAppearance, String)] = [
        (.light, "light"), (.dark, "dark"), (.lightHighContrast, "lightHighContrast"), (.darkHighContrast, "darkHighContrast"),
    ]

    private func expected(_ entry: [String: Any], _ key: String) -> SaudadeRGBA {
        let v = entry[key] as! [String: Any]
        return SaudadeRGBA(hex: v["hex"] as! String, alpha: (v["alpha"] as? Double) ?? 1)
    }

    // MARK: Table vs JSON

    func testEveryJSONColourHasASwiftToken() {
        let swiftNames = Set(SaudadeColorToken.allCases.map(\.jsonName))
        XCTAssertEqual(swiftNames, Set(Self.colors.keys))
    }

    func testTokenValuesMatchJSONInAllFourAppearances() {
        for token in SaudadeColorToken.allCases {
            guard let entry = Self.colors[token.jsonName] else { XCTFail("No JSON for \(token)"); continue }
            for (appearance, key) in Self.appearanceKeys {
                XCTAssertEqual(token.value.resolved(in: appearance), expected(entry, key), "\(token) in \(appearance)")
            }
        }
    }

    // MARK: Dynamic colour resolution

    /// The dynamic NSColor follows the drawing appearance (and the system's Increase Contrast).
    func testDynamicColourResolvesPerAppearance() {
        let increase = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        for token in SaudadeColorToken.allCases {
            let dynamic = token.value.platformColor
            for (name, dark) in [(NSAppearance.Name.aqua, false), (.darkAqua, true)] {
                var resolved: NSColor?
                NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                    resolved = dynamic.usingColorSpace(.sRGB)
                }
                let appearance = SaudadeAppearance(isDark: dark, increasedContrast: increase)
                let want = token.value.resolved(in: appearance)
                guard let got = resolved else { XCTFail("\(token) didn't resolve"); continue }
                XCTAssertEqual(got.redComponent, want.red, accuracy: 0.002, "\(token) \(appearance)")
                XCTAssertEqual(got.greenComponent, want.green, accuracy: 0.002, "\(token) \(appearance)")
                XCTAssertEqual(got.blueComponent, want.blue, accuracy: 0.002, "\(token) \(appearance)")
                XCTAssertEqual(got.alphaComponent, want.alpha, accuracy: 0.002, "\(token) \(appearance)")
            }
        }
    }

    /// All four appearances from an NSAppearance plus the Increase Contrast setting, and from
    /// SwiftUI's colour scheme and contrast.
    func testAppearanceMapping() {
        let aqua = NSAppearance(named: .aqua)!, dark = NSAppearance(named: .darkAqua)!
        XCTAssertEqual(SaudadeAppearance(aqua, increaseContrast: false), .light)
        XCTAssertEqual(SaudadeAppearance(dark, increaseContrast: false), .dark)
        XCTAssertEqual(SaudadeAppearance(NSAppearance(named: .vibrantDark)!, increaseContrast: false), .dark)
        XCTAssertEqual(SaudadeAppearance(aqua, increaseContrast: true), .lightHighContrast)
        XCTAssertEqual(SaudadeAppearance(dark, increaseContrast: true), .darkHighContrast)
        XCTAssertEqual(SaudadeAppearance(.dark, .increased), .darkHighContrast)
        XCTAssertEqual(SaudadeAppearance(.light, .increased), .lightHighContrast)
        XCTAssertEqual(SaudadeAppearance(.light, .standard), .light)
    }

    func testStageStaysDarkInEveryAppearance() {
        for token in [SaudadeColorToken.stage, .stageBossa] {
            for appearance in SaudadeAppearance.allCases {
                let c = token.value.resolved(in: appearance)
                XCTAssertLessThan(0.2126 * c.red + 0.7152 * c.green + 0.0722 * c.blue, 0.15, "\(token) \(appearance)")
            }
        }
    }

    // MARK: Style themes

    func testStyleRolesResolveToTheREADMETable() {
        let lofi: [SaudadeStyle.Role: SaudadeColorToken] = [
            .band: .lofiBand, .bandInk: .stageInk, .bandInk2: .lofiBandInk2, .accent: .lofiAccent, .onAccent: .onLofiAccent,
            .glow: .lofiGlow, .onGlow: .onLofiGlow, .wash: .lofiWash, .stage: .stage,
        ]
        let bossa: [SaudadeStyle.Role: SaudadeColorToken] = [
            .band: .bossaBand, .bandInk: .bossaBandInk, .bandInk2: .bossaBandInk2, .accent: .bossaAccent,
            .onAccent: .onBossaAccent, .glow: .bossaGlow, .onGlow: .onBossaGlow, .wash: .bossaWash, .stage: .stageBossa,
        ]
        for role in SaudadeStyle.Role.allCases {
            XCTAssertEqual(SaudadeStyle.lofi.token(role), lofi[role], "lofi \(role)")
            XCTAssertEqual(SaudadeStyle.bossa.token(role), bossa[role], "bossa \(role)")
        }
    }

    /// The JSON `themes` block agrees with the style roles in every appearance.
    func testStyleRolesMatchJSONThemes() {
        let themes = Self.json["themes"] as! [String: [String: [String: String]]]
        let keys: [(SaudadeAppearance, String)] = [(.light, "light"), (.dark, "dark"),
                                                   (.lightHighContrast, "light-hc"), (.darkHighContrast, "dark-hc")]
        let roles: [(String, SaudadeStyle.Role)] = [("band", .band), ("bandInk", .bandInk), ("bandInk2", .bandInk2),
                                                    ("accent", .accent), ("onAccent", .onAccent), ("glow", .glow),
                                                    ("stage", .stage)]
        for style in SaudadeStyle.allCases {
            let theme = themes[style.rawValue]!
            for (name, role) in roles {
                guard let values = theme[name] else { continue }   // Lo-Fi has no bandInk entry
                for (appearance, key) in keys {
                    XCTAssertEqual(style.token(role).value.resolved(in: appearance).hex, values[key]!.uppercased(),
                                   "\(style) \(name) \(key)")
                }
            }
        }
    }

    func testBossaBandActionSwitchesToAccentInLightMode() {
        let v = SaudadeStyle.bossa.bandActionValue
        XCTAssertEqual(v.light, SaudadeColorToken.bossaAccent.value.light)
        XCTAssertEqual(v.lightHC, SaudadeColorToken.bossaAccent.value.lightHC)
        XCTAssertEqual(v.dark, SaudadeColorToken.bossaGlow.value.dark)
        XCTAssertEqual(SaudadeStyle.bossa.onBandActionValue.light, SaudadeColorToken.onBossaAccent.value.light)
        XCTAssertEqual(SaudadeStyle.lofi.bandActionValue, SaudadeColorToken.lofiGlow.value)
    }

    func testMusicStyleMapping() {
        XCTAssertEqual(SaudadeStyle(MusicStyle.lofi), .lofi)
        XCTAssertEqual(SaudadeStyle(MusicStyle.bossa), .bossa)
        XCTAssertEqual(SaudadeStyle(nil as MusicStyle?), .lofi)
        XCTAssertEqual(SaudadeStyle.bossa.musicStyle, .bossa)
    }

    /// The deprecated `\.lfbTheme` reads and writes `\.saudadeStyle`.
    func testLegacyThemeAliasesTheStyleEnvironment() {
        var env = EnvironmentValues()
        XCTAssertEqual(env.lfbTheme.style, .lofi)
        env.lfbTheme = LFBTheme(.bossa)
        XCTAssertEqual(env.saudadeStyle, .bossa)
        env.saudadeStyle = .lofi
        XCTAssertEqual(env.lfbTheme, .lofi)
        XCTAssertEqual(LFBTheme(nil), .standard)
        XCTAssertEqual(LFBTheme.standard.style, .lofi)
    }

    // MARK: Shapes, type, metrics

    func testEveryTrackHasADistinctShapeCueAndColours() {
        XCTAssertEqual(Set(TrackID.allCases.map(\.shapeCue)).count, TrackID.allCases.count)
        XCTAssertEqual(Set(TrackID.allCases.map(\.stageColorToken)).count, TrackID.allCases.count)
        XCTAssertEqual(TrackID.vibes.inkColorToken, .trackVibesInk)
        for kind in InstrumentShapeKind.allCases {
            XCTAssertFalse(InstrumentShape(kind).path(in: CGRect(x: 0, y: 0, width: 20, height: 20)).isEmpty, "\(kind)")
        }
    }

    func testFrauncesIsBundledAndVariable() throws {
        // Hosted tests run inside LofiBossa.app; a bare `swift test` has no bundle, so skip there.
        try XCTSkipUnless(Bundle.main.url(forResource: SaudadeFonts.frauncesResource, withExtension: "ttf") != nil,
                          "Fraunces isn't in this bundle")
        XCTAssertTrue(SaudadeFonts.isFrauncesAvailable)
        let bold = try XCTUnwrap(SaudadeFonts.fraunces(size: 44, weight: 700, opticalSize: 72))
        XCTAssertEqual(CTFontGetSize(bold), 44)
        XCTAssertTrue((CTFontCopyFamilyName(bold) as String).hasPrefix("Fraunces"))
        let variation = CTFontCopyVariation(bold) as? [NSNumber: NSNumber]
        XCTAssertEqual(variation?[NSNumber(value: SaudadeFonts.Axis.weight)]?.doubleValue ?? 0, 700, accuracy: 1)
    }

    func testTypeTableMacSizes() {
        let expected: [SaudadeTextStyle: (CGFloat, CGFloat)] = [
            .displayXL: (44, 46), .displayL: (32, 36), .displayM: (22, 26), .displayS: (17, 22), .headline: (13, 16),
            .body: (13, 18), .label: (12, 16), .caption: (11, 14), .timecode: (24, 28), .meta: (12, 16),
            .readout: (13, 16), .ruler: (10, 12),
        ]
        for style in SaudadeTextStyle.allCases {
            XCTAssertEqual(style.spec.size, expected[style]!.0, "\(style)")
            XCTAssertEqual(style.spec.lineHeight, expected[style]!.1, "\(style)")
            XCTAssertEqual(style.scaledSize(for: .accessibility5, platform: .mac), style.spec.size, "\(style) is fixed on Mac")
        }
        XCTAssertEqual(SaudadeTextStyle.displayXL.baseSize(.phone), 30)
        XCTAssertTrue(SaudadeTextStyle.meta.spec.uppercase)
        XCTAssertFalse(SaudadeTextStyle.showsRuler(at: .accessibility1))
        XCTAssertTrue(SaudadeTextStyle.showsRuler(at: .xxxLarge))
    }

    func testLegacyMetricsAliasTheNewTokens() {
        XCTAssertEqual(LFBSpace.md, SaudadeSpace.s12)
        XCTAssertEqual(LFBRadius.card, SaudadeRadius.card)
        XCTAssertEqual(LFBSize.transportHeight, SaudadeSize.transport)
        XCTAssertEqual(LFBSize.minWindow, CGSize(width: 1000, height: 640))
        XCTAssertEqual(SaudadeButtonMetrics.for(.mac).height, 28)
        XCTAssertEqual(SaudadeButtonMetrics.for(.pad).height, 36)
        XCTAssertEqual(SaudadeButtonMetrics.for(.phone).radius, SaudadeRadius.tile)
    }
}
