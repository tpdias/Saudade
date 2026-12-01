import SwiftUI

/// The hero of a project (components/StyleBand): the song's sleeve, its liner-note line and its
/// title on a field of the style's colour, with up to three band actions on the right.
///
/// 196 pt tall, or 56 pt compact (the window is short, the stage scrolled, the piano roll is
/// open). The collapse is a `dur-move` height change; Reduce Motion swaps instantly. Switching
/// style cross-fades over `dur-theme`. The band carries the title, so the window toolbar hides
/// its own and floats over the band.
struct StyleBand<Actions: View>: View {
    let title: String
    /// `Lo-Fi · D minor · 82 BPM · 1:15 · Take 8` (set in caps by the `meta` style).
    let meta: String
    /// `D minor · 82 BPM`, beside the title when compact.
    let compactMeta: String
    var isCompact = false
    /// Tapping the title renames the song.
    var onRename: (() -> Void)?
    @ViewBuilder var actions: Actions

    @Environment(\.saudadeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: isCompact ? .center : .bottom, spacing: isCompact ? SaudadeSpace.s12 : SaudadeSpace.s24) {
            SleeveArt(style: style, size: isCompact ? SaudadeSize.sleeveCompact : SaudadeSize.sleeveSize())
            Group {
                if isCompact {
                    HStack(alignment: .firstTextBaseline, spacing: SaudadeSpace.s12) {
                        titleView.saudadeFont(.displayS).lineLimit(1)
                        Text(verbatim: compactMeta).saudadeFont(.meta).foregroundStyle(style.bandInk2).lineLimit(1)
                            .layoutPriority(-1)
                    }
                } else {
                    VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                        Text(verbatim: meta).saudadeFont(.meta).foregroundStyle(style.bandInk2).lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .accessibilityIdentifier("project-subtitle")
                        titleView.saudadeFont(.displayXL)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                            .minimumScaleFactor(0.6)
                    }
                    .padding(.bottom, SaudadeSpace.s4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: SaudadeSpace.s8) { actions }
                .fixedSize()
        }
        .foregroundStyle(style.bandInk)
        .padding(.horizontal, SaudadeSpace.contentInset)
        .padding(.vertical, isCompact ? SaudadeSpace.s8 : SaudadeSpace.s28)
        .frame(height: isCompact ? SaudadeSize.bandCompact : SaudadeSize.band)
        .frame(maxWidth: .infinity)
        .background(style.band)
        .clipped()
        .animation(SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion), value: isCompact)
        .animation(SaudadeMotion.animation(SaudadeMotion.themeAnimation, reduceMotion: reduceMotion), value: style)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var titleView: some View {
        if let onRename {
            Button(action: onRename) { Text(verbatim: title) }
                .buttonStyle(.plain)
                .help("Rename")
                .accessibilityHint("Renames the song")
                .accessibilityAddTraits(.isHeader)
        } else {
            Text(verbatim: title).accessibilityAddTraits(.isHeader)
        }
    }
}

/// The code-drawn record sleeve: a dark disc with faint grooves on the band colour, a glow ring
/// label and the four note bars in the stage track colours. Square, `radius-sleeve`, lifted by
/// `shadow-sleeve`. Decorative.
struct SleeveArt: View {
    var style: SaudadeStyle
    var size: CGFloat

    var body: some View {
        Canvas { ctx, s in
            let side = min(s.width, s.height)
            let c = CGPoint(x: s.width / 2, y: s.height / 2)
            func circle(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) }
            ctx.fill(Path(CGRect(origin: .zero, size: s)), with: .color(style.band))
            let disc = side * 0.38
            ctx.fill(circle(disc), with: .color(style.stage))
            for i in 0..<6 {
                ctx.stroke(circle(disc * (0.5 + 0.085 * CGFloat(i))), with: .color(.white.opacity(0.07)),
                           lineWidth: max(side * 0.004, 0.5))
            }
            let label = disc * 0.36
            ctx.fill(circle(label), with: .color(style.transport))
            ctx.stroke(circle(label), with: .color(style.glow), lineWidth: max(side * 0.02, 1))
            let heights: [CGFloat] = [0.09, 0.14, 0.07, 0.11]
            let bar = max(side * 0.022, 1.2), gap = bar * 0.7
            let x0 = c.x - (4 * bar + 3 * gap) / 2
            for (i, track) in TrackID.core.enumerated() {
                let h = side * heights[i]
                let r = CGRect(x: x0 + CGFloat(i) * (bar + gap), y: c.y - h / 2, width: bar, height: h)
                ctx.fill(Path(roundedRect: r, cornerRadius: bar / 2), with: .color(track.stageColor))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.sleeve, style: .continuous))
        .saudadeShadow(.sleeve, cornerRadius: SaudadeRadius.sleeve)
        .accessibilityHidden(true)
    }
}

extension ProjectViewModel {
    /// The band's liner-note line: style, key, tempo, length and take, or Starting… while the
    /// generator loads.
    var bandMeta: String {
        if case .starting = status { return L("Starting…") }
        var parts = [project.style.title]
        if let key = displayedKey { parts.append(MusicKey.display(key)) }
        if let bpm = displayedTempo { parts.append(L("\(Int(bpm.rounded())) BPM")) }
        parts.append(formatTimecode(displayedSnapshot?.lengthSeconds ?? project.lengthSeconds))
        if let take = project.current?.number { parts.append(L("Take \(take)")) }
        return parts.joined(separator: " · ")
    }

    /// Key and tempo, beside the title on the compact band.
    var bandMetaCompact: String {
        if case .starting = status { return L("Starting…") }
        var parts: [String] = []
        if let key = displayedKey { parts.append(MusicKey.display(key)) }
        if let bpm = displayedTempo { parts.append(L("\(Int(bpm.rounded())) BPM")) }
        if parts.isEmpty { parts.append(project.style.title) }
        return parts.joined(separator: " · ")
    }
}

#Preview("StyleBand") {
    VStack(spacing: 0) {
        ForEach(SaudadeStyle.allCases, id: \.self) { s in
            StyleBand(title: "Rainy study · 3", meta: "Lo-Fi · D minor · 82 BPM · 1:15 · Take 8",
                      compactMeta: "D minor · 82 BPM") {
                Button("Extend") {}.buttonStyle(.saudadeBand())
                Button("Generate New Take") {}.buttonStyle(.saudadeBand(primary: true))
            }
            .saudadeStyle(s)
        }
    }
    .frame(width: 900)
}
