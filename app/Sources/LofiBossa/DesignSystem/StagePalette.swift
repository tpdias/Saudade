import SwiftUI

// The stage (the lanes, ruler, track tags and transport of a song) follows the window's
// appearance: deep indigo / teal at night, pale lavender / cream by day. The dark values are the
// stage tokens exactly (Tokens.swift), so a dark window, the Radio and the phone layouts (which
// force dark) look as designed; the light values are for this palette only and aren't part of
// the Saudade token handoff.

private func rgba(_ hex: String, _ alpha: Double = 1) -> SaudadeRGBA { SaudadeRGBA(hex: hex, alpha: alpha) }

private func paletteValue(_ token: SaudadeColorToken, light: String, lightAlpha: Double = 1,
                          lightHC: String, lightHCAlpha: Double = 1) -> SaudadeColorValue {
    let v = token.value
    return SaudadeColorValue(light: rgba(light, lightAlpha), dark: v.dark,
                             lightHC: rgba(lightHC, lightHCAlpha), darkHC: v.darkHC)
}

private func palette(_ token: SaudadeColorToken, light: String, lightAlpha: Double = 1,
                     lightHC: String, lightHCAlpha: Double = 1) -> Color {
    Color(paletteValue(token, light: light, lightAlpha: lightAlpha, lightHC: lightHC, lightHCAlpha: lightHCAlpha))
}

extension Color {
    /// Text on the stage.
    static let sgInk = palette(.stageInk, light: "#17141F", lightHC: "#000000")
    /// Secondary text on the stage.
    static let sgInk2 = palette(.stageInk2, light: "#4A4658", lightHC: "#2A2733")
    /// Bar lines and lane separators.
    static let sgLine = palette(.stageLine, light: "#141028", lightAlpha: 0.10, lightHC: "#141028", lightHCAlpha: 0.4)
    /// Downbeat lines and ruler ticks.
    static let sgLineStrong = palette(.stageLineStrong, light: "#141028", lightAlpha: 0.22, lightHC: "#141028", lightHCAlpha: 0.55)
    /// The playhead line.
    static let sgPlayhead = palette(.playhead, light: "#2A1F55", lightHC: "#000000")

    /// Focus ring on the stage and the transport: `focus-stage` at night, the chrome's blue by day.
    static let sgFocus = Color(sgFocusValue)
    static let sgFocusValue = SaudadeColorValue.light(.focus, dark: .focusStage)

    fileprivate static let lofiGround = Color(SaudadeStyle.lofi.groundValue)
    fileprivate static let bossaGround = Color(SaudadeStyle.bossa.groundValue)
    fileprivate static let lofiTransportGround = Color(SaudadeStyle.lofi.transportGroundValue)
    fileprivate static let bossaTransportGround = Color(SaudadeStyle.bossa.transportGroundValue)
    fileprivate static let lofiStageGlow = Color(SaudadeStyle.lofi.stageGlowValue)
    fileprivate static let bossaStageGlow = Color(SaudadeStyle.bossa.stageGlowValue)
    fileprivate static let lofiOnStageGlow = Color(SaudadeStyle.lofi.onStageGlowValue)
    fileprivate static let bossaOnStageGlow = Color(SaudadeStyle.bossa.onStageGlowValue)

    fileprivate static let notes: [TrackID: Color] = Dictionary(uniqueKeysWithValues: TrackID.allCases.map { ($0, Color($0.sgNoteValue)) })
}

extension SaudadeStyle {
    /// The lane ground.
    var ground: Color { self == .lofi ? .lofiGround : .bossaGround }
    /// The strip under the lanes.
    var transportGround: Color { self == .lofi ? .lofiTransportGround : .bossaTransportGround }
    /// Selection edges, loop range, the write-head, and the fill of the play disc and an on Solo
    /// key: the glow at night, the accent by day.
    var stageGlow: Color { self == .lofi ? .lofiStageGlow : .bossaStageGlow }
    /// Text and glyphs on a `stageGlow` fill.
    var onStageGlow: Color { self == .lofi ? .lofiOnStageGlow : .bossaOnStageGlow }
    /// Focus ring on the band: the Lo-Fi band is dark in every appearance, the Bossa one only at night.
    var bandFocus: Color { self == .lofi ? .focusStage : .sgFocus }

    // The values behind them, for the contrast tests.

    var groundValue: SaudadeColorValue {
        self == .lofi ? paletteValue(.stage, light: "#F1EEFB", lightHC: "#FFFFFF")
            : paletteValue(.stageBossa, light: "#F8F1E0", lightHC: "#FFFFFF")
    }
    var transportGroundValue: SaudadeColorValue {
        SaudadeColorValue(light: rgba(self == .lofi ? "#E4DFF4" : "#EFE5CC"), dark: rgba(self == .lofi ? "#0C0A16" : "#061A1D"),
                          lightHC: rgba("#FFFFFF"), darkHC: rgba("#000000"))
    }
    var stageGlowValue: SaudadeColorValue { .light(token(.accent), dark: token(.glow)) }
    var onStageGlowValue: SaudadeColorValue { .light(token(.onAccent), dark: token(.onGlow)) }
    var bandFocusValue: SaudadeColorValue { self == .lofi ? SaudadeColorToken.focusStage.value : Color.sgFocusValue }
}

extension TrackID {
    /// The note colour on the stage in the window's appearance.
    var sgNoteColor: Color { Color.notes[self]! }
    /// The pastel track colour on a dark stage, its text-weight variant on a light one.
    var sgNoteValue: SaudadeColorValue { .light(inkColorToken, dark: stageColorToken) }
}
