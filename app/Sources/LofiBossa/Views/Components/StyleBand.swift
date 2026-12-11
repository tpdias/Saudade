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
    /// The song's own sleeve picture and cover photo (nil: the style's art and colour).
    var sleeveImage: CGImage? = nil
    var coverImage: CGImage? = nil
    /// When set, the sleeve opens a menu to choose or remove the pictures.
    var onImage: ((SongImageAction) -> Void)? = nil
    @ViewBuilder var actions: Actions

    @Environment(\.saudadeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: isCompact ? .center : .bottom, spacing: isCompact ? SaudadeSpace.s12 : SaudadeSpace.s24) {
            let sleeve = isCompact ? SaudadeSize.sleeveCompact : SaudadeSize.sleeveSize()
            sleeveView(size: sleeve)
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
        .clipped()
        .songCoverAppearance(coverImage != nil)
        .background {
            if let coverImage { SongCover(image: coverImage) } else { style.band }
        }
        .animation(SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion), value: isCompact)
        .animation(SaudadeMotion.animation(SaudadeMotion.themeAnimation, reduceMotion: reduceMotion), value: style)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func sleeveView(size: CGFloat) -> some View {
        let art = SongSleeve(style: style, image: sleeveImage)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.sleeve, style: .continuous))
            .saudadeShadow(.sleeve, cornerRadius: SaudadeRadius.sleeve)
        if let onImage {
            Menu {
                SongImageMenuItems(hasSleeve: sleeveImage != nil, hasCover: coverImage != nil, perform: onImage)
            } label: {
                art
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Song picture and cover")
            .accessibilityLabel("Song picture and cover")
        } else {
            art
        }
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

extension ProjectViewModel {
    /// The band's liner-note line: style, key, tempo, length and take, or Starting… while the
    /// generator loads.
    var bandMeta: String {
        if status == .starting || status == .loadingModel { return status.waitingLabel }
        var parts = [project.style.title]
        if let key = displayedKey { parts.append(MusicKey.display(key)) }
        if let bpm = displayedTempo { parts.append(L("\(Int(bpm.rounded())) BPM")) }
        parts.append(formatTimecode(displayedSnapshot?.lengthSeconds ?? project.lengthSeconds))
        if let take = project.current?.number { parts.append(L("Take \(take)")) }
        return parts.joined(separator: " · ")
    }

    /// Key and tempo, beside the title on the compact band.
    var bandMetaCompact: String {
        if status == .starting || status == .loadingModel { return status.waitingLabel }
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
