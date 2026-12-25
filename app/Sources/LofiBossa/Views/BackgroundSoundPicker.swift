import SwiftUI

/// Picks the sound under the song (none, rain, forest, wind, ocean, or a noise colour) and how
/// loud it is: a grid of eight `SoundTile`s with one level slider under it (components/SoundTile).
/// Shared by the New Project flow, the inspector's Sound section on every layout, and Radio.
struct BackgroundSoundPicker: View {
    @Binding var background: BackgroundSound
    /// The narrowest a grid column may get. The default fits the tile plus its label; narrow
    /// columns (the Duo's side page) can pass less.
    var minimumTileWidth: CGFloat = SoundTile.size.width + SaudadeSpace.s8

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: max(minimumTileWidth, SoundTile.size.width + SaudadeSpace.s8)), spacing: SaudadeSpace.s8, alignment: .top)],
                      alignment: .leading, spacing: SaudadeSpace.s12) {
                ForEach(Ambience.allCases) { ambience in
                    SoundTile(ambience: ambience, isSelected: background.ambience == ambience) {
                        background.ambience = ambience
                        if ambience != .none && background.level <= 0 { background.level = 0.5 }
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: background.ambience) { _, _ in Haptics.areOn }
            if background.ambience != .none {
                LevelSlider(value: $background.level, sound: background.ambience)
                    .transition(.opacity)
            }
        }
        .animation(SaudadeMotion.animation(SaudadeMotion.easeOut(), reduceMotion: reduceMotion), value: background.ambience == .none)
    }
}

/// One background sound: a 56 × 48 tile (72 × 60 on touch) with its glyph, the label under it.
/// Selected fills with the style accent. Use it in a grid of eight via `BackgroundSoundPicker`,
/// or alone wherever a sound is picked.
///
///     SoundTile(ambience: .rain, isSelected: chosen == .rain) { chosen = .rain }
struct SoundTile: View {
    let ambience: Ambience
    let isSelected: Bool
    let action: () -> Void

    static var size: CGSize {
        SaudadePlatform.current.isTouch ? CGSize(width: 72, height: 60) : CGSize(width: 56, height: 48)
    }

    var body: some View {
        Button(action: action) {
            EmptyView()
        }
        .buttonStyle(TileStyle(ambience: ambience, isSelected: isSelected))
        .accessibilityLabel(ambience.title)
        .accessibilityHint(ambience.caption)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(ambience.caption)
        .accessibilityIdentifier("background-\(ambience.rawValue)")
    }

    private struct TileStyle: ButtonStyle {
        let ambience: Ambience
        let isSelected: Bool
        func makeBody(configuration: Configuration) -> some View {
            TileBody(ambience: ambience, isSelected: isSelected, isPressed: configuration.isPressed)
        }
    }

    private struct TileBody: View {
        let ambience: Ambience
        let isSelected: Bool
        let isPressed: Bool
        @Environment(\.saudadeStyle) private var style
        @Environment(\.isFocused) private var isFocused
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovered = false

        private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: SaudadeRadius.tile, style: .continuous) }

        var body: some View {
            VStack(spacing: SaudadeSpace.s4) {
                Glyph(ambience.glyph, line: lineColor, accent: accentColor)
                    .font(.system(size: 24))
                    .frame(width: SoundTile.size.width, height: SoundTile.size.height)
                    .background { shape.fill(fill) }
                    .overlay {
                        if !isSelected { shape.strokeBorder(Color.controlStroke, lineWidth: SaudadeStroke.control) }
                    }
                    .contentShape(shape)
                    .saudadeFocusRing(isFocused, cornerRadius: SaudadeRadius.tile)
                    .scaleEffect(isPressed && !reduceMotion ? 0.96 : 1)
                Text(ambience.title)
                    .saudadeFont(.caption)
                    .fontWeight(isSelected ? .semibold : .medium)
                    .foregroundStyle(isSelected ? Color.ink : (isEnabled ? Color.ink2 : Color.ink3))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: SoundTile.size.width + SaudadeSpace.s8)
            }
            .contentShape(Rectangle())
            .focusEffectDisabled()
            .onHover { isHovered = $0 }
            .animation(SaudadeMotion.easeOut(SaudadeMotion.quick), value: isHovered)
            .animation(SaudadeMotion.press, value: isPressed)
        }

        private var fill: Color {
            if isSelected { return style.accent }
            return isHovered || isPressed ? .surfaceSunk : .clear
        }
        private var lineColor: Color {
            if isSelected { return style.onAccent }
            return isEnabled ? .ink2 : .ink3
        }
        private var accentColor: Color {
            if isSelected { return style.onAccent }
            return isEnabled ? style.accent : .ink3
        }
    }
}

/// The level of the chosen background sound: one slider with its value as a readout.
private struct LevelSlider: View {
    @Binding var value: Double
    let sound: Ambience

    var body: some View {
        HStack(spacing: SaudadeSpace.s12) {
            Text("Level").saudadeFont(.label).foregroundStyle(Color.ink2)
            Slider(value: $value, in: 0...1)
                .accessibilityLabel(L("\(sound.title) level"))
                .accessibilityValue("\(Int((value * 100).rounded())) percent")
                .accessibilityIdentifier("background-level")
            Text("\(Int((value * 100).rounded()))")
                .saudadeFont(.readout)
                .foregroundStyle(Color.ink)
                .frame(minWidth: 28, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }
}

/// The inspector's Sound section: a heading and the picker. Binds to the open project (its
/// current take, or the project before the first take). What it does is in the heading's help.
struct BackgroundSoundSection: View {
    let model: ProjectViewModel
    var minimumTileWidth: CGFloat = SoundTile.size.width + SaudadeSpace.s8

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
            Text("Sound")
                .saudadeFont(.headline)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
                .help("A bed of sound under the song. It plays with the song and goes into the exported mix.")
            BackgroundSoundPicker(background: Binding(
                get: { model.currentEffects.background },
                set: { model.setBackground($0) }), minimumTileWidth: minimumTileWidth)
        }
    }
}
