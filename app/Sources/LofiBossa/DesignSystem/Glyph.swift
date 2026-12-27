import SwiftUI

/// One of Saudade's 21 glyphs, or an SF Symbol where Saudade has none (keys, lead, vibes).
///
/// The Saudade glyphs are custom SF Symbols in `Assets.xcassets/Glyphs`, generated from
/// `docs/design/saudade/assets/Icons` by `app/tools/make_glyph_symbols.swift`. Each has a `line`
/// layer (hierarchical primary) and an `accent` layer (secondary), so they size with the font
/// and take two tints. Draw one with `Glyph(.moodRainyStudy)` for the two Saudade tints, or
/// `Image(saudade: .moodRainyStudy)` for a plain symbol image.
///
/// Sizes: 16 pt in menus, 20 pt in sidebars and rows, 24 pt in sound tiles and mood rows
/// (`.font(.system(size: 24))` fills a 24 pt box).
struct SaudadeGlyph: Hashable, Sendable {
    /// The asset name (`saudade.mood.rainy.study`) or the SF Symbol name.
    let name: String
    /// True for an SF Symbol fallback rather than one of Saudade's own glyphs.
    let isSystem: Bool

    private init(_ name: String, isSystem: Bool = false) {
        self.name = name
        self.isSystem = isSystem
    }

    /// An SF Symbol, for icons Saudade has not drawn.
    static func system(_ name: String) -> SaudadeGlyph { SaudadeGlyph(name, isSystem: true) }

    // Moods
    static let moodRainyStudy = SaudadeGlyph("saudade.mood.rainy.study")
    static let moodMorningCoffee = SaudadeGlyph("saudade.mood.morning.coffee")
    static let moodBeachSunset = SaudadeGlyph("saudade.mood.beach.sunset")
    static let moodLateNightDrive = SaudadeGlyph("saudade.mood.late.night.drive")
    static let moodCozyFireplace = SaudadeGlyph("saudade.mood.cozy.fireplace")

    // Background sounds
    static let soundNone = SaudadeGlyph("saudade.sound.none")
    static let soundRain = SaudadeGlyph("saudade.sound.rain")
    static let soundForest = SaudadeGlyph("saudade.sound.forest")
    static let soundWind = SaudadeGlyph("saudade.sound.wind")
    static let soundOcean = SaudadeGlyph("saudade.sound.ocean")
    static let soundWhiteNoise = SaudadeGlyph("saudade.sound.white.noise")
    static let soundGreyNoise = SaudadeGlyph("saudade.sound.grey.noise")
    static let soundBrownNoise = SaudadeGlyph("saudade.sound.brown.noise")

    // Radio budget
    static let budgetEco = SaudadeGlyph("saudade.budget.eco")
    static let budgetBalanced = SaudadeGlyph("saudade.budget.balanced")
    static let budgetFast = SaudadeGlyph("saudade.budget.fast")

    // Instruments
    static let trackPiano = SaudadeGlyph("saudade.track.piano")
    static let trackGuitar = SaudadeGlyph("saudade.track.guitar")
    static let trackBass = SaudadeGlyph("saudade.track.bass")
    static let trackDrums = SaudadeGlyph("saudade.track.drums")

    static let radio = SaudadeGlyph("saudade.radio")

    /// All 21 of Saudade's own glyphs.
    static let all: [SaudadeGlyph] = [
        .moodRainyStudy, .moodMorningCoffee, .moodBeachSunset, .moodLateNightDrive, .moodCozyFireplace,
        .soundNone, .soundRain, .soundForest, .soundWind, .soundOcean,
        .soundWhiteNoise, .soundGreyNoise, .soundBrownNoise,
        .budgetEco, .budgetBalanced, .budgetFast,
        .trackPiano, .trackGuitar, .trackBass, .trackDrums,
        .radio,
    ]
}

extension Image {
    /// The glyph as a symbol image. It is monochrome until a rendering mode says otherwise;
    /// `Glyph` sets the two Saudade tints.
    init(saudade glyph: SaudadeGlyph) {
        if glyph.isSystem { self.init(systemName: glyph.name) } else { self.init(glyph.name) }
    }
}

/// A glyph in Saudade's two tints: `line` (default: the secondary text colour, `ink-2`) and
/// `accent` (default: the current style accent). Set the size with `.font`.
///
/// On the stage use `line: stage-ink-2, accent: glow`; in a filled, selected tile use the
/// on-accent colour for both.
struct Glyph: View {
    let glyph: SaudadeGlyph
    var line: Color?
    var accent: Color?

    @Environment(\.lfbTheme) private var theme

    init(_ glyph: SaudadeGlyph, line: Color? = nil, accent: Color? = nil) {
        self.glyph = glyph
        self.line = line
        self.accent = accent
    }

    var body: some View {
        Image(saudade: glyph)
            .symbolRenderingMode(.palette)
            .foregroundStyle(line ?? Color.lfbTextSecondary, accent ?? theme.accent)
            .accessibilityHidden(true)
    }
}

// MARK: - Model glyphs

extension Ambience {
    var glyph: SaudadeGlyph {
        switch self {
        case .none: .soundNone
        case .rain: .soundRain
        case .forest: .soundForest
        case .wind: .soundWind
        case .ocean: .soundOcean
        case .fire: .moodCozyFireplace
        case .road: .moodLateNightDrive
        case .kitchen: .moodMorningCoffee
        case .white: .soundWhiteNoise
        case .grey: .soundGreyNoise
        case .brown: .soundBrownNoise
        }
    }
}

extension RadioBudget {
    var glyph: SaudadeGlyph {
        switch self {
        case .eco: .budgetEco
        case .balanced: .budgetBalanced
        case .fast: .budgetFast
        }
    }
}

extension TrackID {
    /// Saudade glyphs for the four core instruments; keys, lead and vibes keep their SF Symbol.
    var glyph: SaudadeGlyph {
        switch self {
        case .piano: .trackPiano
        case .guitar: .trackGuitar
        case .bass: .trackBass
        case .drums: .trackDrums
        case .keys, .lead, .vibes: .system(symbol)
        }
    }
}
