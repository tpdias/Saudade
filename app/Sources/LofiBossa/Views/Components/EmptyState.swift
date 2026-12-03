import SwiftUI

/// What a view shows with nothing in it (components/EmptyState): an illustration, a display-face
/// headline, one sentence and one action (a second, quieter one where the spec allows it, as in
/// the empty Library's Start Radio). This is where help text lives.
///
///     EmptyStateView(title: "No songs yet",
///                    message: "Pick a mood and Saudade writes the music.",
///                    action: .init("Generate a Song") { session.newProject() },
///                    secondaryAction: .init("Start Radio", glyph: .radio) { session.openRadio() })
///
/// The illustration slot shows `illustration` when given (160 pt, 120 on iPhone) and otherwise
/// the record (`RecordDisc`), or `glyph` drawn large. `onStage: true` sets the text in
/// `stage-ink` / `stage-ink-2` for an empty state centred on the stage.
struct EmptyStateView: View {
    typealias Action = SaudadeAction

    let title: Text
    var message: Text? = nil
    /// An image from the empty / waiting set. Nil draws `glyph`, or the record.
    var illustration: Image? = nil
    var glyph: SaudadeGlyph? = nil
    var action: Action? = nil
    var secondaryAction: Action? = nil
    var onStage = false

    @Environment(\.saudadeStyle) private var style

    init(title: LocalizedStringKey, message: LocalizedStringKey? = nil, illustration: Image? = nil,
         glyph: SaudadeGlyph? = nil, action: Action? = nil, secondaryAction: Action? = nil, onStage: Bool = false) {
        self.init(title: Text(title), message: message.map { Text($0) }, illustration: illustration, glyph: glyph,
                  action: action, secondaryAction: secondaryAction, onStage: onStage)
    }

    /// For headlines built at run time ("Nothing called “jazz”").
    init(title: Text, message: Text? = nil, illustration: Image? = nil, glyph: SaudadeGlyph? = nil,
         action: Action? = nil, secondaryAction: Action? = nil, onStage: Bool = false) {
        self.title = title
        self.message = message
        self.illustration = illustration
        self.glyph = glyph
        self.action = action
        self.secondaryAction = secondaryAction
        self.onStage = onStage
    }

    static var illustrationSize: CGFloat { SaudadePlatform.current == .phone ? 120 : 160 }

    var body: some View {
        VStack(spacing: SaudadeSpace.s16) {
            art
                .frame(width: Self.illustrationSize, height: Self.illustrationSize)
                .padding(.bottom, SaudadeSpace.s4)
            VStack(spacing: SaudadeSpace.s8) {
                title
                    .saudadeFont(.displayM)
                    .foregroundStyle(onStage ? Color.stageInk : Color.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                if let message {
                    message
                        .saudadeFont(.body)
                        .foregroundStyle(onStage ? Color.stageInk2 : Color.ink2)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 320)
                }
            }
            if action != nil || secondaryAction != nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: SaudadeSpace.s12) { buttons }
                    VStack(spacing: SaudadeSpace.s8) { buttons }
                }
                .padding(.top, SaudadeSpace.s4)
            }
        }
        .padding(SaudadeSpace.contentInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var art: some View {
        if let illustration {
            illustration.resizable().scaledToFit().accessibilityHidden(true)
        } else if let glyph {
            Glyph(glyph, line: onStage ? .stageInk2 : .ink3, accent: onStage ? style.glow : style.accent)
                .font(.system(size: Self.illustrationSize * 0.45, weight: .light))
        } else {
            RecordDisc(style: style)
                .padding(Self.illustrationSize * 0.08)
        }
    }

    @ViewBuilder private var buttons: some View {
        if let action {
            if action.identifier == "first-launch-new" {
                button(action).buttonStyle(.saudadePrimary).onboardingTarget(.newSong)   // the tutorial's step 2
            } else {
                button(action).buttonStyle(.saudadePrimary)
            }
        }
        if let secondaryAction {
            button(secondaryAction).buttonStyle(.saudadeSecondary)
        }
    }

    private func button(_ a: Action) -> some View {
        Button(action: a.perform) {
            if let glyph = a.glyph {
                Label { Text(a.title) } icon: { Image(saudade: glyph) }
            } else {
                Text(a.title)
            }
        }
        .accessibilityIdentifier(a.identifier ?? "")
    }
}

#Preview("Empty states") {
    VStack {
        EmptyStateView(title: "No songs yet", message: "Pick a mood and Saudade writes the music. Or just listen.",
                       action: .init("Generate a Song") {}, secondaryAction: .init("Start Radio", glyph: .radio) {})
        EmptyStateView(title: "Nothing deleted", message: "Deleted songs stay here for 30 days.", glyph: .soundNone)
    }
}
