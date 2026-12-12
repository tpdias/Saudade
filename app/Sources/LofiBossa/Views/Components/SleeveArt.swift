import SwiftUI

/// The code-drawn record, Saudade's own mark (the app icon's disc): a dark record with faint
/// grooves, a glow-coloured label ring and four note bars in the stage track colours.
///
///     RecordDisc(style: .bossa).frame(width: 96, height: 96)
///
/// Used by `SleeveArt` (the fallback sleeve), `SaudadeMark` and `EmptyStateView`'s default
/// illustration. Decorative: hidden from accessibility.
struct RecordDisc: View {
    var style: SaudadeStyle = .lofi
    /// Draws the grooves (off at very small sizes, where they only blur).
    var grooves = true

    var body: some View {
        Canvas { ctx, size in
            let d = min(size.width, size.height)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            func circle(_ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            }
            // The record. `stage` is dark in every appearance.
            ctx.fill(circle(d / 2), with: .color(style.transport))
            if grooves && d >= 40 {
                for k in 1...4 {
                    ctx.stroke(circle(d / 2 * (1 - CGFloat(k) * 0.1)), with: .color(.stageLine), lineWidth: 1)
                }
            }
            // The label: a glow ring around a dark centre.
            let labelR = d * 0.22
            ctx.fill(circle(labelR), with: .color(style.glow))
            ctx.fill(circle(labelR - max(d * 0.035, 1.5)), with: .color(style.stage))
            // Four note bars, the way notes glow on the stage.
            let tracks: [(TrackID, CGFloat)] = [(.piano, 0.55), (.guitar, 1), (.bass, 0.4), (.drums, 0.75)]
            let barW = labelR * 0.2, gap = labelR * 0.1
            let total = CGFloat(tracks.count) * barW + CGFloat(tracks.count - 1) * gap
            for (i, (track, h)) in tracks.enumerated() {
                let bh = labelR * 1.1 * h
                let rect = CGRect(x: c.x - total / 2 + CGFloat(i) * (barW + gap), y: c.y - bh / 2, width: barW, height: bh)
                ctx.fill(Path(roundedRect: rect, cornerRadius: barW / 3), with: .color(track.stageColor))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// A square record sleeve: the style's clay cover (`CoverArt.sleeve`), or until it ships, the
/// style's band colour with the record on it.
/// No text on it. Clip or round it at the call site (`radius-sleeve` for sleeves, the card's
/// top corners for MoodCard).
struct SleeveArt: View {
    let style: SaudadeStyle
    /// The disc's diameter as a fraction of the shorter side.
    var discScale: CGFloat = 0.62

    var body: some View {
        if let image = CoverArt.sleeve(style) {
            CoverImage(image: image)
        } else {
            drawn
        }
    }

    private var drawn: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height) * discScale
            ZStack {
                style.band
                RecordDisc(style: style, grooves: d >= 48)
                    .frame(width: d, height: d)
                    .shadow(color: .black.opacity(0.3), radius: d * 0.08, y: d * 0.04)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityHidden(true)
    }
}

#Preview("Sleeves") {
    HStack(spacing: 24) {
        SleeveArt(style: .lofi).frame(width: 160, height: 160).clipShape(RoundedRectangle(cornerRadius: 4))
        SleeveArt(style: .bossa).frame(width: 160, height: 160).clipShape(RoundedRectangle(cornerRadius: 4))
        RecordDisc(style: .lofi).frame(width: 56)
    }
    .padding()
}
