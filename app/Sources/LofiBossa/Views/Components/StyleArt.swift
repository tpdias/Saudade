import SwiftUI

/// A small illustrated scene for a style (dusk and rain for Lo-Fi, sun and sea for Bossa Nova)
/// with the four tracks as note bars. The Radio's cover and its lock-screen artwork. Moved here
/// unchanged from the old New Project flow; new screens use `SleeveArt`.
struct StyleArt: View {
    let style: MusicStyle
    /// The four track bars in the corner (off where a title sits over the art, as on the Radio).
    var showsTracks = true

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let rect = CGRect(origin: .zero, size: size)
            switch style {
            case .lofi:
                ctx.fill(Path(rect), with: .linearGradient(
                    Gradient(colors: [Color(hex: "#241640"), Color(hex: "#5B3A9E"), Color(hex: "#E08A5A")]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
                // stars
                for i in 0..<14 {
                    let x = CGFloat((i * 73) % 100) / 100 * w
                    let y = CGFloat((i * 37) % 45) / 100 * h
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2, height: 2)), with: .color(.white.opacity(0.7)))
                }
                // a low, striped sun
                let r = min(w, h) * 0.34
                let sun = CGRect(x: w * 0.62 - r, y: h * 0.78 - r, width: 2 * r, height: 2 * r)
                var stripes = ctx
                stripes.clip(to: Path(ellipseIn: sun))
                stripes.fill(Path(sun), with: .linearGradient(
                    Gradient(colors: [Color(hex: "#FFD27A"), Color(hex: "#F0784A")]),
                    startPoint: CGPoint(x: 0, y: sun.minY), endPoint: CGPoint(x: 0, y: sun.maxY)))
                for k in 0..<5 {
                    let y = sun.midY + CGFloat(k) * r * 0.2
                    stripes.fill(Path(CGRect(x: sun.minX, y: y, width: sun.width, height: r * 0.06 + CGFloat(k) * 1.5)),
                                 with: .color(Color(hex: "#5B3A9E").opacity(0.85)))
                }
                // rain on the window
                for i in 0..<18 {
                    let x = CGFloat((i * 53) % 100) / 100 * w
                    let y = CGFloat((i * 29) % 70) / 100 * h
                    var p = Path(); p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x - 3, y: y + 10))
                    ctx.stroke(p, with: .color(.white.opacity(0.25)), lineWidth: 1)
                }
            case .bossa:
                ctx.fill(Path(rect), with: .linearGradient(
                    Gradient(colors: [Color(hex: "#7FD3CC"), Color(hex: "#F6E3B4")]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.7)))
                let r = min(w, h) * 0.2
                ctx.fill(Path(ellipseIn: CGRect(x: w * 0.25 - r, y: h * 0.2, width: 2 * r, height: 2 * r)),
                         with: .color(Color(hex: "#FFC94D")))
                // the sea, in three waves
                for k in 0..<3 {
                    let top = h * (0.55 + CGFloat(k) * 0.1)
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: top))
                    stride(from: 0, through: w, by: 4).forEach { x in
                        p.addLine(to: CGPoint(x: x, y: top + sin(x / w * .pi * 4 + CGFloat(k)) * 4))
                    }
                    p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: 0, y: h)); p.closeSubpath()
                    ctx.fill(p, with: .color([Color(hex: "#2FA39B"), Color(hex: "#0B7A78"), Color(hex: "#085F5D")][k]))
                }
            }
            // the four tracks, as note bars
            guard showsTracks else { return }
            let bars: [(TrackID, CGFloat)] = [(.piano, 0.5), (.guitar, 0.75), (.bass, 0.35), (.drums, 0.6)]
            let barW: CGFloat = 8, gap: CGFloat = 5
            for (i, (id, height)) in bars.enumerated() {
                let bh = h * 0.28 * height
                let x = SaudadeSpace.s16 + CGFloat(i) * (barW + gap)
                ctx.fill(Path(roundedRect: CGRect(x: x, y: h - SaudadeSpace.s12 - bh, width: barW, height: bh), cornerRadius: 3),
                         with: .color(id.stageColor))
            }
        }
        .accessibilityHidden(true)
    }
}

