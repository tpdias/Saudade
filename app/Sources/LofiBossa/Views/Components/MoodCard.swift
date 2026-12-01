import SwiftUI

/// A mood (`ScenePreset`) to start a project or tune the Radio (components/MoodCard): art, the
/// name in the display face and the recipe as a meta line.
///
///     ScrollView(.horizontal) {
///         LazyHStack(spacing: SaudadeSpace.s12) {
///             ForEach(ScenePreset.all) { mood in
///                 MoodCard(mood: mood, isSelected: mood == chosen) { chosen = mood }
///             }
///         }
///         .scrollTargetLayout()
///     }
///     .scrollTargetBehavior(.viewAligned)
///
/// `.card` is 200 × 184 with 120 pt of art; `.row` is the iPhone list variant (full width × 96,
/// art on the left). The art is the mood's sleeve, or the style band with the record until the
/// illustrated scenes ship.
struct MoodCard: View {
    enum Layout { case card, row }

    let mood: ScenePreset
    var isSelected = false
    var layout: Layout = .card
    let action: () -> Void

    static let cardSize = CGSize(width: 200, height: 184)
    static let artHeight: CGFloat = 120
    static let rowHeight: CGFloat = 96

    var body: some View {
        Button(action: action) {
            switch layout {
            case .card: card
            case .row: row
            }
        }
        .buttonStyle(MoodCardButtonStyle(isSelected: isSelected))
        .saudadeStyle(SaudadeStyle(mood.style))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
        .accessibilityHint(LocalizedStringKey(mood.blurb))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(LocalizedStringKey(mood.blurb))
        .accessibilityIdentifier("scene-\(mood.id)")
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            art.frame(height: Self.artHeight)
            VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                Text(LocalizedStringKey(mood.name))
                    .saudadeFont(.displayM)
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(meta)
                    .saudadeFont(.meta)
                    .foregroundStyle(Color.ink3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, SaudadeSpace.s12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(width: Self.cardSize.width, height: Self.cardSize.height)
    }

    private var row: some View {
        HStack(spacing: SaudadeSpace.s12) {
            art.frame(width: Self.rowHeight)
            VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                Text(LocalizedStringKey(mood.name))
                    .saudadeFont(.displayM)
                    .foregroundStyle(Color.ink)
                Text(meta)
                    .saudadeFont(.meta)
                    .foregroundStyle(Color.ink3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: Self.rowHeight)
        .frame(maxWidth: .infinity)
    }

    private var art: some View {
        SleeveArt(style: SaudadeStyle(mood.style), discScale: layout == .card ? 0.7 : 0.66)
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    CheckDisc().padding(SaudadeSpace.s8)
                }
            }
    }

    /// "LO-FI · 72 BPM · A MIN".
    var meta: String { Self.meta(for: mood) }

    static func meta(for mood: ScenePreset) -> String {
        [mood.style.title, L("\(Int(mood.tempo)) BPM"), shortKey(mood.key)].joined(separator: " · ")
    }

    /// "A minor" → "A min" (shown uppercase by the meta style).
    static func shortKey(_ key: String) -> String {
        let parts = key.split(separator: " ")
        guard parts.count == 2 else { return MusicKey.display(key) }
        return parts[1] == "minor" ? L("\(String(parts[0])) min") : L("\(String(parts[0])) maj")
    }

    private var spokenLabel: String {
        [L(String.LocalizationValue(mood.name)), mood.style.title, L("\(Int(mood.tempo)) BPM"), MusicKey.display(mood.key)]
            .joined(separator: ", ")
    }
}

/// The 22 pt check disc on selected art.
private struct CheckDisc: View {
    @Environment(\.saudadeStyle) private var style
    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(style.onAccent)
            .frame(width: 22, height: 22)
            .background(style.accent, in: Circle())
            .overlay(Circle().strokeBorder(Color.stageInk.opacity(0.8), lineWidth: 1.5))
            .accessibilityHidden(true)
    }
}

/// `surface` card with a hairline; selected gets a 2 pt accent ring, hover lifts, focus rings.
private struct MoodCardButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        MoodBody(configuration: configuration, isSelected: isSelected)
    }

    private struct MoodBody: View {
        let configuration: Configuration
        let isSelected: Bool
        @Environment(\.saudadeStyle) private var style
        @Environment(\.isFocused) private var isFocused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovered = false

        private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous) }

        var body: some View {
            configuration.label
                .background(Color.surface)
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(isSelected ? style.accent : Color.hairline,
                                       lineWidth: isSelected ? SaudadeStroke.playhead : SaudadeStroke.hairline)
                }
                .modifier(Lift(active: isHovered))
                .contentShape(shape)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .saudadeFocusRing(isFocused, cornerRadius: SaudadeRadius.card)
                .focusEffectDisabled()
                .onHover { isHovered = $0 }
                .animation(SaudadeMotion.easeOut(SaudadeMotion.quick), value: isHovered)
                .animation(SaudadeMotion.press, value: configuration.isPressed)
        }
    }

    private struct Lift: ViewModifier {
        let active: Bool
        func body(content: Content) -> some View {
            if active { content.saudadeShadow(.raised, cornerRadius: SaudadeRadius.card) } else { content }
        }
    }
}
