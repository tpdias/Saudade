import SwiftUI

/// After the tutorial, its song points at the Mixer once: it has one instrument with a sound of
/// its own to find there. Gone for good when the Mixer is opened, from anywhere, or it is closed.
@MainActor @Observable
final class MixerInvitation {
    /// Unit tests run inside the Mac app: they must not answer it in the player's own settings.
    static let shared = MixerInvitation(defaults: TestRun.isUnitTests ? UserDefaults(suiteName: "unit-tests") ?? .standard : .standard)
    /// The song that shows it, or empty when it was answered.
    static let key = "lfb.mixer.invitation"

    private(set) var songID: UUID?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        songID = defaults.string(forKey: Self.key).flatMap(UUID.init)
    }

    /// The tutorial is over. Nothing if the Mixer is known already. `delay`: the tutorial's last
    /// message is in the same place for its first seconds.
    func offer(on song: ProjectViewModel, after delay: Double = 0) {
        guard defaults.string(forKey: Self.key) != "" else { return }
        let id = song.project.id
        defaults.set(id.uuidString, forKey: Self.key)
        guard delay > 0 else { songID = id; return }
        Task {
            try? await Task.sleep(for: .seconds(delay))
            if defaults.string(forKey: Self.key) == id.uuidString { songID = id }
        }
    }
    func answer() {
        guard defaults.string(forKey: Self.key) != "" else { return }
        songID = nil
        defaults.set("", forKey: Self.key)
    }
    func shows(on song: ProjectViewModel) -> Bool {
        songID == song.project.id && song.canOpenMixer && !song.isMixerOpen && !song.isPianoRollOpen && song.displayedSnapshot != nil
    }
}

extension View {
    /// The invitation above the transport, its point over the Mixer button, this far from the end.
    func mixerInvitation(_ model: ProjectViewModel, fromEnd: CGFloat, open: @escaping () -> Void) -> some View {
        modifier(MixerInvitationModifier(model: model, fromEnd: fromEnd, open: open))
    }
}

private struct MixerInvitationModifier: ViewModifier {
    let model: ProjectViewModel
    let fromEnd: CGFloat
    let open: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.saudadeStyle) private var style

    func body(content: Content) -> some View {
        let shows = MixerInvitation.shared.shows(on: model)
        content
            .overlay(alignment: .top) {
                // Stands on the top edge.
                Color.clear.frame(height: 0).overlay(alignment: .bottomTrailing) {
                    if shows {
                        bubble
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.trailing, max(fromEnd - 36, SaudadeSpace.s8))
                            .transition(.opacity)
                    }
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: shows)
    }

    private var bubble: some View {
        VStack(alignment: .trailing, spacing: 0) {
            HStack(spacing: 0) {
                Button(action: open) {
                    HStack(spacing: SaudadeSpace.s12) {
                        Image(systemName: "slider.vertical.3").font(.system(size: 18, weight: .semibold)).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Shape the sound").saudadeFont(.headline)
                            Text("Open the Mixer and try the keys.").saudadeFont(.caption)
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, SaudadeSpace.s12)
                    .padding(.vertical, SaudadeSpace.s8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mixer-invitation")
                Button(action: MixerInvitation.shared.answer) {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .foregroundStyle(style.onAccent)
            .background(style.accent, in: shape)
            Image(systemName: "arrowtriangle.down.fill")
                .font(.system(size: 14))
                .foregroundStyle(style.accent)
                .padding(.top, -4)   // the glyph has air above it
                .padding(.trailing, min(fromEnd, 36) - 8)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: 300, alignment: .trailing)
        .environment(\.colorScheme, .light)   // the deep accent stands out on the stage and on paper
        .accessibilityElement(children: .contain)
    }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous) }
}
