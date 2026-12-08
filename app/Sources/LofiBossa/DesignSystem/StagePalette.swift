import SwiftUI

// The stage (the lanes, ruler, track tags and transport of a song) follows the window's
// appearance: deep indigo / teal at night, pale lavender / cream by day. The dark values are the
// stage tokens exactly (Tokens.swift), so a dark window, the Radio and the phone layouts (which
// force dark) look as designed; the light values are for this palette only and aren't part of
// the Saudade token handoff.

private func rgba(_ hex: String, _ alpha: Double = 1) -> SaudadeRGBA { SaudadeRGBA(hex: hex, alpha: alpha) }

private func palette(_ token: SaudadeColorToken, light: String, lightAlpha: Double = 1,
                     lightHC: String, lightHCAlpha: Double = 1) -> Color {
    let v = token.value
    return Color(SaudadeColorValue(light: rgba(light, lightAlpha), dark: v.dark,
                                   lightHC: rgba(lightHC, lightHCAlpha), darkHC: v.darkHC))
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

    fileprivate static let lofiGround = palette(.stage, light: "#F1EEFB", lightHC: "#FFFFFF")
    fileprivate static let bossaGround = palette(.stageBossa, light: "#F8F1E0", lightHC: "#FFFFFF")
    fileprivate static let lofiTransportGround = dynamicTransport(light: "#E4DFF4", dark: "#0C0A16")
    fileprivate static let bossaTransportGround = dynamicTransport(light: "#EFE5CC", dark: "#061A1D")

    private static func dynamicTransport(light: String, dark: String) -> Color {
        Color(SaudadeColorValue(light: rgba(light), dark: rgba(dark), lightHC: rgba("#FFFFFF"), darkHC: rgba("#000000")))
    }

    /// Notes on the stage: the pastel track colour on a dark stage, its text-weight variant on a light one.
    fileprivate static func note(_ track: TrackID) -> Color {
        let pastel = track.stageColorToken.value, ink = track.inkColorToken.value
        return Color(SaudadeColorValue(light: ink.light, dark: pastel.dark, lightHC: ink.lightHC, darkHC: pastel.darkHC))
    }
    fileprivate static let notes: [TrackID: Color] = Dictionary(uniqueKeysWithValues: TrackID.allCases.map { ($0, note($0)) })
}

extension SaudadeStyle {
    /// The lane ground.
    var ground: Color { self == .lofi ? .lofiGround : .bossaGround }
    /// The strip under the lanes.
    var transportGround: Color { self == .lofi ? .lofiTransportGround : .bossaTransportGround }
    /// Selection edges, loop range and the write-head: the glow at night, the accent by day.
    var stageGlow: Color { stageGlowValue }

    private var stageGlowValue: Color {
        let g = token(.glow).value, a = token(.accent).value
        return Color(SaudadeColorValue(light: a.light, dark: g.dark, lightHC: a.lightHC, darkHC: g.darkHC))
    }
}

extension TrackID {
    /// The note colour on the stage in the window's appearance.
    var sgNoteColor: Color { Color.notes[self]! }
}
