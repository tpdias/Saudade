import SwiftUI

/// Short requests to tap: they are sent as written.
struct TalkChips: View {
    let items: [String]
    /// "Something Else": an answer in one's own words.
    var more: (() -> Void)?
    let send: (String) -> Void

    var body: some View {
        WrapLayout(spacing: SaudadeSpace.s8) {
            ForEach(items, id: \.self) { item in
                Button(item) { send(item) }
                    .buttonStyle(TalkChipStyle())
                    .saudadeFont(.label)
                    .accessibilityHint("Sends this request")
            }
            if let more {
                Button("Something Else", action: more)
                    .buttonStyle(TalkChipStyle())
                    .saudadeFont(.label)
            }
        }
    }
}

/// A glass chip whose label keeps its full colour when the window isn't the active one (the
/// system glass button greys it, so the chips looked disabled); greyed only when disabled.
private struct TalkChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ChipBody(configuration: configuration)
    }

    private struct ChipBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.dynamicTypeSize) private var typeSize

        /// A capsule; at the accessibility text sizes a rounded rectangle, since a long chip's
        /// words wrap there (up to three lines) and a capsule would cut into them.
        private var shape: AnyShape {
            typeSize.isAccessibilitySize ? AnyShape(RoundedRectangle(cornerRadius: 14, style: .continuous)) : AnyShape(Capsule())
        }

        var body: some View {
            configuration.label
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                .multilineTextAlignment(.leading)
                .foregroundStyle(Color.ink)
                .padding(.horizontal, SaudadeSpace.s12)
                .padding(.vertical, 6)
                .glassEffect(.regular.interactive(), in: shape)
                .contentShape(shape)
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .opacity(isEnabled ? 1 : 0.45)
        }
    }
}
