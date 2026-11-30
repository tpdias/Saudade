import SwiftUI

// Style themes (docs/design/saudade/README.md, "Style themes"). Lo-Fi is night, Bossa Nova is
// day. Only the band, stage, accent and glow change between them; structure, type and track
// colours never do.
//
//     ProjectView(...)
//         .saudadeStyle(project.style)          // sets \.saudadeStyle and .tint
//
//     @Environment(\.saudadeStyle) private var style
//     ... .background(style.band)
//     ... .foregroundStyle(style.bandInk2)

/// Lo-Fi or Bossa Nova, as an environment value. Resolves the style aliases to colour tokens.
enum SaudadeStyle: String, CaseIterable, Sendable {
    case lofi, bossa

    init(_ style: MusicStyle) {
        switch style {
        case .lofi: self = .lofi
        case .bossa: self = .bossa
        }
    }

    /// No project (Library, Settings) uses Lo-Fi, the app's own colours.
    init(_ style: MusicStyle?) {
        if let style { self.init(style) } else { self = .lofi }
    }

    var musicStyle: MusicStyle { self == .lofi ? .lofi : .bossa }

    /// The aliases a style resolves (README "Style themes" table, plus the band's own inks).
    enum Role: String, CaseIterable, Sendable {
        /// StyleBand ground, Radio hero.
        case band
        /// Title and action labels on the band.
        case bandInk
        /// The meta line on the band.
        case bandInk2
        /// Primary buttons, selected tiles, sliders, links, `.tint`.
        case accent
        /// Text and glyphs on an accent fill.
        case onAccent
        /// Play disc, playhead halo, selection edges, band primary.
        case glow
        /// Text and glyphs on a glow fill.
        case onGlow
        /// Selected rows, loop range in chrome. Pair with a 2 pt edge or a check.
        case wash
        /// The lane ground. Dark in every appearance.
        case stage
    }

    /// The token a role resolves to.
    func token(_ role: Role) -> SaudadeColorToken {
        switch (self, role) {
        case (.lofi, .band): .lofiBand
        case (.lofi, .bandInk): .stageInk          // the Lo-Fi band is dark in every appearance
        case (.lofi, .bandInk2): .lofiBandInk2
        case (.lofi, .accent): .lofiAccent
        case (.lofi, .onAccent): .onLofiAccent
        case (.lofi, .glow): .lofiGlow
        case (.lofi, .onGlow): .onLofiGlow
        case (.lofi, .wash): .lofiWash
        case (.lofi, .stage): .stage
        case (.bossa, .band): .bossaBand
        case (.bossa, .bandInk): .bossaBandInk
        case (.bossa, .bandInk2): .bossaBandInk2
        case (.bossa, .accent): .bossaAccent
        case (.bossa, .onAccent): .onBossaAccent
        case (.bossa, .glow): .bossaGlow
        case (.bossa, .onGlow): .onBossaGlow
        case (.bossa, .wash): .bossaWash
        case (.bossa, .stage): .stageBossa
        }
    }

    func color(_ role: Role) -> Color { token(role).color }

    var band: Color { color(.band) }
    var bandInk: Color { color(.bandInk) }
    var bandInk2: Color { color(.bandInk2) }
    var accent: Color { color(.accent) }
    var onAccent: Color { color(.onAccent) }
    var glow: Color { color(.glow) }
    var onGlow: Color { color(.onGlow) }
    var wash: Color { color(.wash) }
    var stage: Color { color(.stage) }

    // MARK: Derived

    /// Fill of the one primary capsule on the band (Generate New Take). It is the glow, except on
    /// the sun-yellow Bossa band in light mode, where it switches to the Bossa accent.
    var bandActionValue: SaudadeColorValue {
        switch self {
        case .lofi: SaudadeColorToken.lofiGlow.value
        case .bossa: .light(.bossaAccent, dark: .bossaGlow)
        }
    }

    /// Label on `bandAction`.
    var onBandActionValue: SaudadeColorValue {
        switch self {
        case .lofi: SaudadeColorToken.onLofiGlow.value
        case .bossa: .light(.onBossaAccent, dark: .onBossaGlow)
        }
    }

    var bandAction: Color { self == .lofi ? glow : Self.bossaBandAction }
    var onBandAction: Color { self == .lofi ? onGlow : Self.bossaOnBandAction }
    private static let bossaBandAction = Color(SaudadeStyle.bossa.bandActionValue)
    private static let bossaOnBandAction = Color(SaudadeStyle.bossa.onBandActionValue)

    /// The transport strip: the stage darkened one more step, so it reads as the end of the
    /// stage rather than a toolbar (components/Transport). Black under Increase Contrast.
    var transportValue: SaudadeColorValue {
        let hex = self == .lofi ? "#0C0A16" : "#061A1D"
        let c = SaudadeRGBA(hex: hex), black = SaudadeRGBA(hex: "#000000")
        return SaudadeColorValue(light: c, dark: c, lightHC: black, darkHC: black)
    }

    var transport: Color { self == .lofi ? Self.lofiTransport : Self.bossaTransport }
    private static let lofiTransport = Color(SaudadeStyle.lofi.transportValue)
    private static let bossaTransport = Color(SaudadeStyle.bossa.transportValue)
}

private struct SaudadeStyleKey: EnvironmentKey {
    static let defaultValue = SaudadeStyle.lofi
}

extension EnvironmentValues {
    /// The style theme of the content below. Defaults to Lo-Fi.
    var saudadeStyle: SaudadeStyle {
        get { self[SaudadeStyleKey.self] }
        set { self[SaudadeStyleKey.self] = newValue }
    }
}

extension View {
    /// Applies a style theme: sets `\.saudadeStyle` and tints system controls with its accent.
    func saudadeStyle(_ style: SaudadeStyle) -> some View {
        environment(\.saudadeStyle, style).tint(style.accent)
    }

    /// Applies the style theme of a project's style (Lo-Fi when there is none).
    func saudadeStyle(_ style: MusicStyle?) -> some View {
        saudadeStyle(SaudadeStyle(style))
    }
}
