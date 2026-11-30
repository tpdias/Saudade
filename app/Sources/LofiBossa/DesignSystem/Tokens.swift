import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// Saudade colour tokens (docs/design/saudade/assets/Handoff/saudade-tokens.json).
// The whole design-system API is listed in docs/design/saudade/code.md.
//
// Every token has four values: light, dark, light Increase Contrast and dark Increase Contrast.
// They are built in code as dynamic NSColor / UIColor providers rather than asset-catalog
// colorsets, because the same sources compile under SwiftPM (`swift run`, `swift test`: a plain
// executable has no compiled asset catalog) and under LofiBossa.xcodeproj (no `Bundle.module`).
// The provider follows the system appearance and the Increase Contrast setting exactly like a
// colorset with high-contrast appearances would, including per-view overrides
// (`.preferredColorScheme`, `.environment(\.colorScheme, …)`, vibrant sidebar appearances).
//
// `SaudadeTokenTests` checks every value here against the JSON, so keep the two in sync: edit the
// JSON first, then this table. In views use the `Color` statics at the bottom of this file
// (`.foregroundStyle(.ink2)`, `.background(.canvas)`), never hex values.

// MARK: - Appearance

/// The four appearances every colour token resolves in.
enum SaudadeAppearance: String, CaseIterable, Sendable {
    case light, dark, lightHighContrast, darkHighContrast

    init(isDark: Bool, increasedContrast: Bool) {
        switch (isDark, increasedContrast) {
        case (false, false): self = .light
        case (true, false): self = .dark
        case (false, true): self = .lightHighContrast
        case (true, true): self = .darkHighContrast
        }
    }

    var isDark: Bool { self == .dark || self == .darkHighContrast }
    var isIncreasedContrast: Bool { self == .lightHighContrast || self == .darkHighContrast }

    #if os(macOS)
    /// The appearance an `NSAppearance` stands for (vibrant variants map to light or dark).
    /// Increase Contrast comes from the high-contrast appearance names when AppKit hands them
    /// over, and otherwise from the system setting (`NSAppearance(named:)` can't build a
    /// high-contrast appearance, so drawing code doesn't always see one).
    init(_ appearance: NSAppearance,
         increaseContrast: Bool = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast) {
        let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua,
                                                .accessibilityHighContrastDarkAqua])
        self.init(isDark: match == .darkAqua || match == .accessibilityHighContrastDarkAqua,
                  increasedContrast: increaseContrast || match == .accessibilityHighContrastAqua
                      || match == .accessibilityHighContrastDarkAqua)
    }
    #else
    init(_ traits: UITraitCollection) {
        self.init(isDark: traits.userInterfaceStyle == .dark, increasedContrast: traits.accessibilityContrast == .high)
    }

    /// A trait collection for this appearance (used by tests and previews).
    var traitCollection: UITraitCollection {
        UITraitCollection { traits in
            traits.userInterfaceStyle = isDark ? .dark : .light
            traits.accessibilityContrast = isIncreasedContrast ? .high : .normal
        }
    }
    #endif

    /// The appearance SwiftUI reports in a view: `@Environment(\.colorScheme)` and
    /// `@Environment(\.colorSchemeContrast)`.
    init(_ scheme: ColorScheme, _ contrast: ColorSchemeContrast) {
        self.init(isDark: scheme == .dark, increasedContrast: contrast == .increased)
    }
}

// MARK: - Values

/// One sRGB colour with alpha, components 0…1.
struct SaudadeRGBA: Equatable, Hashable, Sendable, CustomStringConvertible {
    var red: Double, green: Double, blue: Double, alpha: Double

    /// `#RRGGBB` plus a separate alpha, the way the tokens are written.
    init(hex: String, alpha: Double = 1) {
        var value: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).scanHexInt64(&value)
        red = Double((value >> 16) & 0xFF) / 255
        green = Double((value >> 8) & 0xFF) / 255
        blue = Double(value & 0xFF) / 255
        self.alpha = alpha
    }

    /// `#RRGGBB`, upper case, alpha left out.
    var hex: String {
        String(format: "#%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
    }

    var description: String { alpha == 1 ? hex : "\(hex) @ \(alpha)" }

    #if os(macOS)
    var platformColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
    #else
    var platformColor: UIColor { UIColor(red: red, green: green, blue: blue, alpha: alpha) }
    #endif
}

/// A token's value in each of the four appearances.
struct SaudadeColorValue: Equatable, Sendable {
    var light: SaudadeRGBA
    var dark: SaudadeRGBA
    var lightHC: SaudadeRGBA
    var darkHC: SaudadeRGBA

    func resolved(in appearance: SaudadeAppearance) -> SaudadeRGBA {
        switch appearance {
        case .light: light
        case .dark: dark
        case .lightHighContrast: lightHC
        case .darkHighContrast: darkHC
        }
    }

    /// Light values from one token and dark values from another (used for colours that change
    /// role between appearances, such as the action capsule on the Bossa band).
    static func light(_ lightToken: SaudadeColorToken, dark darkToken: SaudadeColorToken) -> SaudadeColorValue {
        let l = lightToken.value, d = darkToken.value
        return SaudadeColorValue(light: l.light, dark: d.dark, lightHC: l.lightHC, darkHC: d.darkHC)
    }

    /// The same colour in every appearance.
    static func constant(_ hex: String, alpha: Double = 1) -> SaudadeColorValue {
        let c = SaudadeRGBA(hex: hex, alpha: alpha)
        return SaudadeColorValue(light: c, dark: c, lightHC: c, darkHC: c)
    }

    #if os(macOS)
    /// A dynamic `NSColor` that resolves against the drawing appearance.
    var platformColor: NSColor {
        NSColor(name: nil) { appearance in resolved(in: SaudadeAppearance(appearance)).platformColor }
    }
    #else
    /// A dynamic `UIColor` that resolves against the trait collection.
    var platformColor: UIColor {
        UIColor { traits in resolved(in: SaudadeAppearance(traits)).platformColor }
    }
    #endif
}

extension Color {
    /// A colour that follows light/dark and Increase Contrast.
    init(_ value: SaudadeColorValue) {
        #if os(macOS)
        self.init(nsColor: value.platformColor)
        #else
        self.init(uiColor: value.platformColor)
        #endif
    }

    /// A Saudade colour token.
    init(_ token: SaudadeColorToken) { self = token.color }
}

private func c(_ hex: String, _ alpha: Double = 1) -> SaudadeRGBA { SaudadeRGBA(hex: hex, alpha: alpha) }

// MARK: - Tokens

/// Every colour token, named as in tokens.css in lowerCamel (`ink-2` → `ink2`,
/// `on-lofi-accent` → `onLofiAccent`). The JSON's UpperCamel name is `jsonName`.
enum SaudadeColorToken: String, CaseIterable, Sendable {
    case canvas, sidebar, surface, surfaceSunk, hairline, controlStroke, ink, ink2, ink3, focus,
         focusStage, stage, stageBossa, stageLine, stageLineStrong, stageInk, stageInk2,
         playhead, lofiBand, lofiBandInk2, lofiAccent, onLofiAccent, lofiGlow, onLofiGlow,
         lofiWash, bossaBand, bossaBandInk, bossaBandInk2, bossaAccent, onBossaAccent,
         bossaGlow, onBossaGlow, bossaWash, trackPiano, trackGuitar, trackBass, trackDrums,
         trackKeys, trackLead, trackVibes, trackPianoInk, trackGuitarInk, trackBassInk,
         trackDrumsInk, trackKeysInk, trackLeadInk, trackVibesInk, statusReady, statusCaution,
         statusFailure, statusLive

    /// The colorset name in saudade-tokens.json (UpperCamel).
    var jsonName: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    var value: SaudadeColorValue {
        switch self {
        case .canvas: SaudadeColorValue(light: c("#F6F5F8"), dark: c("#121117"),
                                       lightHC: c("#FFFFFF"), darkHC: c("#000000"))
        case .sidebar: SaudadeColorValue(light: c("#ECEAF0"), dark: c("#18171E"),
                                        lightHC: c("#E6E4EC"), darkHC: c("#0B0B0F"))
        case .surface: SaudadeColorValue(light: c("#FFFFFF"), dark: c("#1D1C24"),
                                        lightHC: c("#FFFFFF"), darkHC: c("#111015"))
        case .surfaceSunk: SaudadeColorValue(light: c("#EEECF2"), dark: c("#0D0C11"),
                                            lightHC: c("#E4E2EA"), darkHC: c("#000000"))
        case .hairline: SaudadeColorValue(light: c("#141028", 0.12), dark: c("#FFFFFF", 0.1),
                                         lightHC: c("#141028", 0.5), darkHC: c("#FFFFFF", 0.5))
        case .controlStroke: SaudadeColorValue(light: c("#141028", 0.2), dark: c("#FFFFFF", 0.18),
                                              lightHC: c("#141028", 0.64), darkHC: c("#FFFFFF", 0.64))
        case .ink: SaudadeColorValue(light: c("#17141F"), dark: c("#F2F0F7"),
                                    lightHC: c("#000000"), darkHC: c("#FFFFFF"))
        case .ink2: SaudadeColorValue(light: c("#4A4658"), dark: c("#B9B5C6"),
                                     lightHC: c("#2A2733"), darkHC: c("#DEDBE8"))
        case .ink3: SaudadeColorValue(light: c("#686476"), dark: c("#8F8A9E"),
                                     lightHC: c("#3D3A47"), darkHC: c("#C4C0D0"))
        case .focus: SaudadeColorValue(light: c("#0A5FD6"), dark: c("#78AEFF"),
                                      lightHC: c("#0047B3"), darkHC: c("#A9CBFF"))
        case .focusStage: SaudadeColorValue(light: c("#78AEFF"), dark: c("#78AEFF"),
                                           lightHC: c("#A9CBFF"), darkHC: c("#A9CBFF"))
        case .stage: SaudadeColorValue(light: c("#18142C"), dark: c("#110E20"),
                                      lightHC: c("#000000"), darkHC: c("#000000"))
        case .stageBossa: SaudadeColorValue(light: c("#0C272B"), dark: c("#081D20"),
                                           lightHC: c("#000000"), darkHC: c("#000000"))
        case .stageLine: SaudadeColorValue(light: c("#FFFFFF", 0.07), dark: c("#FFFFFF", 0.06),
                                          lightHC: c("#FFFFFF", 0.25), darkHC: c("#FFFFFF", 0.25))
        case .stageLineStrong: SaudadeColorValue(light: c("#FFFFFF", 0.14), dark: c("#FFFFFF", 0.13),
                                                lightHC: c("#FFFFFF", 0.4), darkHC: c("#FFFFFF", 0.4))
        case .stageInk: SaudadeColorValue(light: c("#FFFFFF"), dark: c("#FFFFFF"),
                                         lightHC: c("#FFFFFF"), darkHC: c("#FFFFFF"))
        case .stageInk2: SaudadeColorValue(light: c("#A9A2C4"), dark: c("#A29BBD"),
                                          lightHC: c("#E2DEF0"), darkHC: c("#E2DEF0"))
        case .playhead: SaudadeColorValue(light: c("#FFFFFF"), dark: c("#FFFFFF"),
                                         lightHC: c("#FFFFFF"), darkHC: c("#FFFFFF"))
        case .lofiBand: SaudadeColorValue(light: c("#2A1F55"), dark: c("#1E1740"),
                                         lightHC: c("#1A0F45"), darkHC: c("#140C33"))
        case .lofiBandInk2: SaudadeColorValue(light: c("#C9BDF5"), dark: c("#C2B6EF"),
                                             lightHC: c("#ECE6FF"), darkHC: c("#ECE6FF"))
        case .lofiAccent: SaudadeColorValue(light: c("#5B3FD1"), dark: c("#C8B6FF"),
                                           lightHC: c("#3A1FB0"), darkHC: c("#DDD2FF"))
        case .onLofiAccent: SaudadeColorValue(light: c("#FFFFFF"), dark: c("#1E1240"),
                                             lightHC: c("#FFFFFF"), darkHC: c("#140A33"))
        case .lofiGlow: SaudadeColorValue(light: c("#C8B6FF"), dark: c("#C8B6FF"),
                                         lightHC: c("#FFFFFF"), darkHC: c("#FFFFFF"))
        case .onLofiGlow: SaudadeColorValue(light: c("#1E1240"), dark: c("#1E1240"),
                                           lightHC: c("#000000"), darkHC: c("#000000"))
        case .lofiWash: SaudadeColorValue(light: c("#5B3FD1", 0.12), dark: c("#C8B6FF", 0.15),
                                         lightHC: c("#3A1FB0", 0.2), darkHC: c("#DDD2FF", 0.2))
        case .bossaBand: SaudadeColorValue(light: c("#F5C754"), dark: c("#123F44"),
                                          lightHC: c("#FFD24D"), darkHC: c("#0A2F33"))
        case .bossaBandInk: SaudadeColorValue(light: c("#1B1608"), dark: c("#FFF6E0"),
                                             lightHC: c("#000000"), darkHC: c("#FFFFFF"))
        case .bossaBandInk2: SaudadeColorValue(light: c("#5C4A12"), dark: c("#A9D9D3"),
                                              lightHC: c("#2B2205"), darkHC: c("#E3FBF7"))
        case .bossaAccent: SaudadeColorValue(light: c("#0B6F6D"), dark: c("#5CCBC4"),
                                            lightHC: c("#004F4D"), darkHC: c("#8FF0E9"))
        case .onBossaAccent: SaudadeColorValue(light: c("#FFFFFF"), dark: c("#06201F"),
                                              lightHC: c("#FFFFFF"), darkHC: c("#000000"))
        case .bossaGlow: SaudadeColorValue(light: c("#FFD36B"), dark: c("#FFD36B"),
                                          lightHC: c("#FFFFFF"), darkHC: c("#FFFFFF"))
        case .onBossaGlow: SaudadeColorValue(light: c("#1B1608"), dark: c("#1B1608"),
                                            lightHC: c("#000000"), darkHC: c("#000000"))
        case .bossaWash: SaudadeColorValue(light: c("#0B6F6D", 0.12), dark: c("#5CCBC4", 0.15),
                                          lightHC: c("#004F4D", 0.2), darkHC: c("#8FF0E9", 0.2))
        case .trackPiano: SaudadeColorValue(light: c("#7C9EF0"), dark: c("#7C9EF0"),
                                           lightHC: c("#7C9EF0"), darkHC: c("#7C9EF0"))
        case .trackGuitar: SaudadeColorValue(light: c("#F5C75C"), dark: c("#F5C75C"),
                                            lightHC: c("#F5C75C"), darkHC: c("#F5C75C"))
        case .trackBass: SaudadeColorValue(light: c("#F29AD0"), dark: c("#F29AD0"),
                                          lightHC: c("#F29AD0"), darkHC: c("#F29AD0"))
        case .trackDrums: SaudadeColorValue(light: c("#3FD1A6"), dark: c("#3FD1A6"),
                                           lightHC: c("#3FD1A6"), darkHC: c("#3FD1A6"))
        case .trackKeys: SaudadeColorValue(light: c("#FF9F6B"), dark: c("#FF9F6B"),
                                          lightHC: c("#FF9F6B"), darkHC: c("#FF9F6B"))
        case .trackLead: SaudadeColorValue(light: c("#FF6F7D"), dark: c("#FF6F7D"),
                                          lightHC: c("#FF6F7D"), darkHC: c("#FF6F7D"))
        case .trackVibes: SaudadeColorValue(light: c("#6FD8F2"), dark: c("#6FD8F2"),
                                           lightHC: c("#6FD8F2"), darkHC: c("#6FD8F2"))
        case .trackPianoInk: SaudadeColorValue(light: c("#2F55A8"), dark: c("#8FB0FF"),
                                              lightHC: c("#1D3D85"), darkHC: c("#7C9EF0"))
        case .trackGuitarInk: SaudadeColorValue(light: c("#8A5F00"), dark: c("#FFD27A"),
                                               lightHC: c("#5C3F00"), darkHC: c("#F5C75C"))
        case .trackBassInk: SaudadeColorValue(light: c("#A3447D"), dark: c("#FFB3DF"),
                                             lightHC: c("#7D2A5C"), darkHC: c("#F29AD0"))
        case .trackDrumsInk: SaudadeColorValue(light: c("#0E6E58"), dark: c("#5DE6BD"),
                                              lightHC: c("#004D3C"), darkHC: c("#3FD1A6"))
        case .trackKeysInk: SaudadeColorValue(light: c("#A8481C"), dark: c("#FFB58C"),
                                             lightHC: c("#7A2F0C"), darkHC: c("#FF9F6B"))
        case .trackLeadInk: SaudadeColorValue(light: c("#B42A3C"), dark: c("#FF8F9A"),
                                             lightHC: c("#8A1426"), darkHC: c("#FFA3AC"))
        case .trackVibesInk: SaudadeColorValue(light: c("#0A6E86"), dark: c("#8FE6FF"),
                                              lightHC: c("#004C5E"), darkHC: c("#6FD8F2"))
        case .statusReady: SaudadeColorValue(light: c("#0E6E58"), dark: c("#3FD1A6"),
                                            lightHC: c("#004D3C"), darkHC: c("#7FF0CF"))
        case .statusCaution: SaudadeColorValue(light: c("#8A5F00"), dark: c("#F5C75C"),
                                              lightHC: c("#5C3F00"), darkHC: c("#FFE08A"))
        case .statusFailure: SaudadeColorValue(light: c("#B3261E"), dark: c("#FF8A80"),
                                              lightHC: c("#8C0F09"), darkHC: c("#FFB4AD"))
        case .statusLive: SaudadeColorValue(light: c("#D92D3A"), dark: c("#FF5C68"),
                                           lightHC: c("#A8001A"), darkHC: c("#FF8A93"))
        }
    }

    /// The dynamic SwiftUI colour, built once per token.
    var color: Color { Self.colors[self]! }

    private static let colors: [SaudadeColorToken: Color] =
        Dictionary(uniqueKeysWithValues: allCases.map { ($0, Color($0.value)) })
}

// MARK: - Colours for views

/// `Color.ink` / `.foregroundStyle(.ink)`. Style-dependent colours (band, accent, glow, wash,
/// stage) are better read from `@Environment(\.saudadeStyle)`; the `lofi…` / `bossa…` statics
/// are for places that show a fixed style (Library cards, the style picker).
extension ShapeStyle where Self == Color {
    /// Window and content background. Cool, faintly violet neutral: no cream.
    static var canvas: Color { SaudadeColorToken.canvas.color }
    /// Sidebar fallback; in code use the system sidebar material.
    static var sidebar: Color { SaudadeColorToken.sidebar.color }
    /// Inspector, sheets, cards that are objects (project, mood).
    static var surface: Color { SaudadeColorToken.surface.color }
    /// Inset wells: search field, selected sound tile ground, value rows hover.
    static var surfaceSunk: Color { SaudadeColorToken.surfaceSunk.color }
    /// 1 px separators between rows and panes. HC: 3:1 so panes are set apart by line, not shade.
    static var hairline: Color { SaudadeColorToken.hairline.color }
    /// Outline of unfilled controls (secondary buttons, tiles).
    static var controlStroke: Color { SaudadeColorToken.controlStroke.color }
    /// Primary text on canvas, surface, sidebar.
    static var ink: Color { SaudadeColorToken.ink.color }
    /// Secondary text: instrument names, values' labels, on canvas and surface.
    static var ink2: Color { SaudadeColorToken.ink2.color }
    /// Tertiary: timestamps, placeholders, disabled labels' base. 4.5:1 on canvas and surface.
    static var ink3: Color { SaudadeColorToken.ink3.color }
    /// Keyboard focus ring, 3 pt solid, 2 pt outside the control. 3:1 on canvas, surface and sidebar.
    static var focus: Color { SaudadeColorToken.focus.color }
    /// Focus ring on the stage and on dark bands (lanes, notes, track tags).
    static var focusStage: Color { SaudadeColorToken.focusStage.color }
    /// Lo-Fi lane ground in both appearances: the music always plays on a dark stage.
    static var stage: Color { SaudadeColorToken.stage.color }
    /// Bossa Nova lane ground: deep sea.
    static var stageBossa: Color { SaudadeColorToken.stageBossa.color }
    /// Bar lines and lane separators on the stage.
    static var stageLine: Color { SaudadeColorToken.stageLine.color }
    /// Downbeat bar lines, ruler ticks on the stage.
    static var stageLineStrong: Color { SaudadeColorToken.stageLineStrong.color }
    /// Text on the stage and on dark style bands (track tags, ruler numbers).
    static var stageInk: Color { SaudadeColorToken.stageInk.color }
    /// Secondary text on the stage: instrument name, ruler numbers.
    static var stageInk2: Color { SaudadeColorToken.stageInk2.color }
    /// Playhead line, 2 pt, with a style-glow halo.
    static var playhead: Color { SaudadeColorToken.playhead.color }
    /// Lo-Fi style band behind cover, title and band actions.
    static var lofiBand: Color { SaudadeColorToken.lofiBand.color }
    /// Metadata line on the Lo-Fi band (mono caps).
    static var lofiBandInk2: Color { SaudadeColorToken.lofiBandInk2.color }
    /// Lo-Fi accent in chrome: primary buttons, selection, links, toggles. Text on canvas.
    static var lofiAccent: Color { SaudadeColorToken.lofiAccent.color }
    /// Text and glyphs on lofi-accent fills.
    static var onLofiAccent: Color { SaudadeColorToken.onLofiAccent.color }
    /// Lo-Fi accent on the band and stage: band primary action, section selection edges, playhead halo.
    static var lofiGlow: Color { SaudadeColorToken.lofiGlow.color }
    /// Text on lofi-glow fills.
    static var onLofiGlow: Color { SaudadeColorToken.onLofiGlow.color }
    /// Selected rows and loop range in chrome; always paired with a 2 pt edge or a check.
    static var lofiWash: Color { SaudadeColorToken.lofiWash.color }
    /// Bossa Nova band: midday sun in light, evening sea in dark.
    static var bossaBand: Color { SaudadeColorToken.bossaBand.color }
    /// Title and actions text on the Bossa band.
    static var bossaBandInk: Color { SaudadeColorToken.bossaBandInk.color }
    /// Metadata line on the Bossa band.
    static var bossaBandInk2: Color { SaudadeColorToken.bossaBandInk2.color }
    /// Bossa accent in chrome: primary buttons, selection, links, toggles.
    static var bossaAccent: Color { SaudadeColorToken.bossaAccent.color }
    /// Text on bossa-accent fills.
    static var onBossaAccent: Color { SaudadeColorToken.onBossaAccent.color }
    /// Bossa accent on the stage: selection edges, playhead halo.
    static var bossaGlow: Color { SaudadeColorToken.bossaGlow.color }
    /// Text on bossa-glow fills.
    static var onBossaGlow: Color { SaudadeColorToken.onBossaGlow.color }
    /// Selected rows and loop range in chrome under Bossa Nova.
    static var bossaWash: Color { SaudadeColorToken.bossaWash.color }
    /// Piano notes and lane marks on the stage (both appearances). Shape cue: square.
    static var trackPiano: Color { SaudadeColorToken.trackPiano.color }
    /// Guitar notes and lane marks on the stage (both appearances). Shape cue: triangle.
    static var trackGuitar: Color { SaudadeColorToken.trackGuitar.color }
    /// Bass notes and lane marks on the stage (both appearances). Shape cue: circle.
    static var trackBass: Color { SaudadeColorToken.trackBass.color }
    /// Drums notes and lane marks on the stage (both appearances). Shape cue: diamond.
    static var trackDrums: Color { SaudadeColorToken.trackDrums.color }
    /// Keys & Pads notes and lane marks on the stage (both appearances). Shape cue: rounded bar.
    static var trackKeys: Color { SaudadeColorToken.trackKeys.color }
    /// Lead notes and lane marks on the stage (both appearances). Shape cue: chevron.
    static var trackLead: Color { SaudadeColorToken.trackLead.color }
    /// Vibes notes and lane marks on the stage (both appearances). Shape cue: ring.
    static var trackVibes: Color { SaudadeColorToken.trackVibes.color }
    /// Piano as text or icon in chrome (track header glyph, menus, legends) on canvas and surface.
    static var trackPianoInk: Color { SaudadeColorToken.trackPianoInk.color }
    /// Guitar as text or icon in chrome (track header glyph, menus, legends) on canvas and surface.
    static var trackGuitarInk: Color { SaudadeColorToken.trackGuitarInk.color }
    /// Bass as text or icon in chrome (track header glyph, menus, legends) on canvas and surface.
    static var trackBassInk: Color { SaudadeColorToken.trackBassInk.color }
    /// Drums as text or icon in chrome (track header glyph, menus, legends) on canvas and surface.
    static var trackDrumsInk: Color { SaudadeColorToken.trackDrumsInk.color }
    /// Keys & Pads as text or icon in chrome (track header glyph, menus, legends) on canvas and surface.
    static var trackKeysInk: Color { SaudadeColorToken.trackKeysInk.color }
    /// Lead as text or icon in chrome (track header glyph, menus, legends) on canvas and surface.
    static var trackLeadInk: Color { SaudadeColorToken.trackLeadInk.color }
    /// Vibes as text or icon in chrome (track header glyph, menus, legends) on canvas and surface.
    static var trackVibesInk: Color { SaudadeColorToken.trackVibesInk.color }
    /// Ready / success. Always with a word or a check glyph; never colour alone.
    static var statusReady: Color { SaudadeColorToken.statusReady.color }
    /// Offline, warnings. With an exclamation-triangle glyph.
    static var statusCaution: Color { SaudadeColorToken.statusCaution.color }
    /// Errors, destructive actions. With an x-octagon glyph; differs from ready in lightness in every theme.
    static var statusFailure: Color { SaudadeColorToken.statusFailure.color }
    /// Radio On Air dot and label only.
    static var statusLive: Color { SaudadeColorToken.statusLive.color }
}
