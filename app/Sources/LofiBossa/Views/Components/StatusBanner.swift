import SwiftUI

/// Inline status at the top of the content (components/Banner): full width, a 2 pt top rule in
/// the status colour, `surface` ground, the status glyph, one sentence and one action. Put it in
/// a `safeAreaInset(edge: .top)` under the band.
///
///     StatusBanner(.caution, "Generator offline. Notes stay editable.",
///                  action: .init("Restart") { restart() })
///
/// Kinds: `.caution` (generator offline), `.failure` (generation failed), `.ready` (only after a
/// recovery, "Back online"; hide it after 4 s), `.working` (writing, with a spinner and the style
/// accent) and `.neutral` (starting). Never for the normal ready state: there is no
/// "Generator ready" indicator. Colour is never the only cue: each kind has its glyph.
struct StatusBanner<Detail: View>: View {
    enum Kind: Sendable {
        case caution, failure, ready, working, neutral
    }

    typealias Action = SaudadeAction

    let kind: Kind
    let message: Text
    var action: Action? = nil
    var secondaryAction: Action? = nil
    @ViewBuilder var detail: Detail

    @Environment(\.saudadeStyle) private var style

    init(_ kind: Kind, _ message: Text, action: Action? = nil, secondaryAction: Action? = nil,
         @ViewBuilder detail: () -> Detail) {
        self.kind = kind
        self.message = message
        self.action = action
        self.secondaryAction = secondaryAction
        self.detail = detail()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SaudadeSpace.s12) {
            icon
            VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                message
                    .saudadeFont(.body)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                detail
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let secondaryAction {
                Button(secondaryAction.title, action: secondaryAction.perform)
                    .buttonStyle(.saudadePlain).controlSize(.small)
                    .accessibilityIdentifier(secondaryAction.identifier ?? "")
            }
            if let action {
                Button(action.title, action: action.perform)
                    .buttonStyle(.saudadeSecondary).controlSize(.small)
                    .accessibilityIdentifier(action.identifier ?? "")
            }
        }
        .padding(.horizontal, SaudadeSpace.contentInset)
        .padding(.vertical, SaudadeSpace.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface)
        .overlay(alignment: .top) { Rectangle().fill(tint).frame(height: 2) }
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline) }
        .accessibilityElement(children: .contain)
    }

    var tint: Color {
        switch kind {
        case .caution: .statusCaution
        case .failure: .statusFailure
        case .ready: .statusReady
        case .working: style.accent
        case .neutral: .ink3
        }
    }

    @ViewBuilder private var icon: some View {
        switch kind {
        case .working, .neutral:
            ProgressView().controlSize(.small).tint(tint)
        case .caution:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(tint)
                .accessibilityLabel("Caution")
        case .failure:
            Image(systemName: "exclamationmark.octagon.fill").foregroundStyle(tint)
                .accessibilityLabel("Failed")
        case .ready:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(tint)
                .accessibilityHidden(true)
        }
    }
}

extension StatusBanner where Detail == EmptyView {
    init(_ kind: Kind, _ message: Text, action: Action? = nil, secondaryAction: Action? = nil) {
        self.init(kind, message, action: action, secondaryAction: secondaryAction) { EmptyView() }
    }

    init(_ kind: Kind, _ message: LocalizedStringKey, action: Action? = nil, secondaryAction: Action? = nil) {
        self.init(kind, Text(message), action: action, secondaryAction: secondaryAction) { EmptyView() }
    }
}

// MARK: - Actions

/// One button in an empty state, banner or toast: a Title Case label, an optional glyph and an
/// accessibility identifier for UI tests.
struct SaudadeAction {
    let title: LocalizedStringKey
    var glyph: SaudadeGlyph? = nil
    var identifier: String? = nil
    let perform: () -> Void

    init(_ title: LocalizedStringKey, glyph: SaudadeGlyph? = nil, identifier: String? = nil,
         perform: @escaping () -> Void) {
        self.title = title
        self.glyph = glyph
        self.identifier = identifier
        self.perform = perform
    }
}

// MARK: - Toast

/// A transient confirmation at the bottom centre (Saved Song, Exported, Deleted), with one
/// optional action ("Undo"). Shown for 4 s and announced to VoiceOver.
///
///     @State private var toast: Toast?
///     content.toast($toast)
///     toast = Toast("Moved to Recently Deleted", action: .init("Undo") { store.restore(p) })
struct Toast: Identifiable, Equatable {
    let id = UUID()
    let message: String
    var action: SaudadeAction? = nil
    var duration: Double = 4
    /// Something went wrong: felt as an error, not a success.
    var isFailure = false

    init(_ message: String, action: SaudadeAction? = nil, duration: Double = 4, isFailure: Bool = false) {
        self.isFailure = isFailure
        self.message = message
        self.action = action
        self.duration = duration
    }

    static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
}

/// The toast itself: `ink` ground with `canvas` text (inverted), `radius-tile`.
struct ToastView: View {
    let toast: Toast
    var onDismiss: () -> Void = {}

    var body: some View {
        HStack(spacing: SaudadeSpace.s16) {
            Text(toast.message)
                .saudadeFont(.label)
                .foregroundStyle(Color.canvas)
            if let action = toast.action {
                Button {
                    action.perform()
                    onDismiss()
                } label: {
                    Text(action.title).saudadeFont(.label).fontWeight(.semibold)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.canvas)
                .underline()
                .accessibilityIdentifier(action.identifier ?? "toast-action")
            }
        }
        .padding(.horizontal, SaudadeSpace.s16)
        .padding(.vertical, SaudadeSpace.s12)
        .background(Color.ink, in: RoundedRectangle(cornerRadius: SaudadeRadius.tile, style: .continuous))
        .saudadeShadow(.raised, cornerRadius: SaudadeRadius.tile)
        .accessibilityElement(children: .contain)
    }
}

private struct ToastModifier: ViewModifier {
    @Binding var toast: Toast?
    var clearance: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let toast {
                    ToastView(toast: toast) { self.toast = nil }
                        .padding(.bottom, SaudadeSpace.s24 + clearance)
                        .padding(.horizontal, SaudadeSpace.s16)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        .task(id: toast.id) {
                            var announcement = AttributedString(toast.message)
                            announcement.accessibilitySpeechAnnouncementPriority = .high
                            AccessibilityNotification.Announcement(announcement).post()
                            try? await Task.sleep(for: .seconds(toast.duration))
                            if self.toast?.id == toast.id { self.toast = nil }
                        }
                }
            }
            .animation(SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: false), value: toast?.id)
            .sensoryFeedback(trigger: toast?.id) { _, _ in
                Haptics.areOn ? toast.map { $0.isFailure ? .error : .success } : nil
            }
    }
}

extension View {
    /// Shows `toast` at the bottom centre for its duration, then clears it. `clearance` lifts it
    /// over what is at the bottom (a song's transport).
    func toast(_ toast: Binding<Toast?>, clearance: CGFloat = 0) -> some View {
        modifier(ToastModifier(toast: toast, clearance: clearance))
    }

    /// The app's messages (`AppSession.toast`), clear of an open song's transport. A layout whose
    /// mini player sits inside this view passes `overMiniPlayer`, so the message clears that too.
    func sessionToast(_ session: AppSession, overMiniPlayer: Bool = false) -> some View {
        let isSongOpen = if case .project = session.selection { true } else { false }
        let bar = isSongOpen ? SaudadeSize.transportHeight()
            : overMiniPlayer && session.miniPlayer != nil ? SaudadeSize.Phone.transport : 0
        return toast(Binding(get: { session.toast }, set: { session.toast = $0 }), clearance: bar)
    }
}

#Preview("Banners") {
    VStack(spacing: 0) {
        StatusBanner(.caution, "Generator offline. Notes stay editable.", action: .init("Restart") {})
        StatusBanner(.failure, "Couldn't write the guitar.", action: .init("Try Again") {})
        StatusBanner(.ready, "Back online")
        StatusBanner(.working, "Writing a new take")
        Spacer()
        ToastView(toast: Toast("Saved to Library", action: .init("Open") {}))
    }
    .frame(width: 640, height: 420)
}
