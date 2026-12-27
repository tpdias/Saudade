import SwiftUI

#if os(iOS)
import UIKit

// Small building blocks shared by the iPhone screens, on the Saudade design system
// (docs/design/saudade/README.md; code.md lists the Swift API).

// MARK: - Haptics

/// The README's haptics table (iOS): selection for segmented changes, tiles and snapping; light
/// impact for play/pause, mute, solo and lock; medium for a section picked by long press; and a
/// notification when a generation finishes, the generator goes offline or a generation fails.
/// Nothing on scroll or while the playhead runs.
@MainActor enum PhoneHaptics {
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
    static func light() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func medium() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

// MARK: - Stage toggles

/// Mute, solo and lock on the stage (TrackCard): a 32 pt key inside a 44 × 44 hit target.
/// They are `Toggle`s, so VoiceOver reads their state; colour is never the only cue (the letter
/// or glyph stays, an on key is filled and an off key is outlined).
struct PhoneStageKeyStyle: ToggleStyle {
    /// Fill when on: `stage-ink` for mute and lock, the style's `glow` for solo.
    var onFill: Color = .stageInk
    var onInk: Color = .stage
    var size: CGFloat = 32

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
            PhoneHaptics.light()
        } label: {
            configuration.label
                .labelStyle(.iconOnly)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(configuration.isOn ? onInk : Color.stageInk2)
                .frame(width: size, height: size)
                .background {
                    RoundedRectangle(cornerRadius: SaudadeRadius.control, style: .continuous)
                        .fill(configuration.isOn ? onFill : .clear)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: SaudadeRadius.control, style: .continuous)
                        .strokeBorder(configuration.isOn ? .clear : Color.stageLineStrong, lineWidth: SaudadeStroke.control)
                }
                .frame(width: SaudadeSize.Phone.hit, height: SaudadeSize.Phone.hit)
                .contentShape(Rectangle())
        }
        .buttonStyle(PhonePressStyle())
    }
}

/// Press feedback for custom controls: 0.94 for `dur-tap`, instant under Reduce Motion.
struct PhonePressStyle: ButtonStyle {
    var scale: CGFloat = 0.94
    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration, scale: scale)
    }

    private struct PressBody: View {
        let configuration: ButtonStyleConfiguration
        let scale: CGFloat
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled
        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? scale : 1)
                .opacity(isEnabled ? 1 : 0.4)
                .animation(SaudadeMotion.animation(SaudadeMotion.press, reduceMotion: reduceMotion),
                           value: configuration.isPressed)
        }
    }
}

/// A 44 pt icon button on the stage or the transport, `stage-ink-2` (or `glow` when on).
struct PhoneStageIconStyle: ButtonStyle {
    var isOn = false
    func makeBody(configuration: Configuration) -> some View {
        IconBody(configuration: configuration, isOn: isOn)
    }

    private struct IconBody: View {
        let configuration: ButtonStyleConfiguration
        let isOn: Bool
        @Environment(\.saudadeStyle) private var style
        @Environment(\.isEnabled) private var isEnabled
        var body: some View {
            configuration.label
                .font(.system(size: 19, weight: .regular))
                .foregroundStyle(isOn ? style.glow : Color.stageInk2)
                .frame(width: SaudadeSize.Phone.hit, height: SaudadeSize.Phone.hit)
                .background(Circle().fill(isOn ? style.glow.opacity(0.16) : .clear))
                .contentShape(Rectangle())
                .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
        }
    }
}

/// The small play disc where the transport isn't (the piano roll's bars): `glow` fill, `on-glow`
/// glyph. Same look as `.saudadePlayDisc`, at a size the bar has room for.
struct PhonePlayDisc: View {
    let isPlaying: Bool
    var size: CGFloat = 44
    let action: () -> Void
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        Button {
            action()
            PhoneHaptics.light()
        } label: {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.37, weight: .semibold))
                .foregroundStyle(style.onGlow)
                .frame(width: size, height: size)
                .background(Circle().fill(style.glow))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Circle())
        }
        .buttonStyle(PhonePressStyle())
        .accessibilityLabel(isPlaying ? L("Pause") : L("Play"))
    }
}

// MARK: - Sheets

/// A Saudade sheet (components/Sheet): system sheet chrome, `surface` ground, the title in
/// `display-s` in the nav bar and Done on the right. No subtitle sentence.
struct PhoneSheetScaffold<Content: View, Leading: View>: View {
    let title: String
    @ViewBuilder var leading: Leading
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
                .background(Color.surface)
                .scrollContentBackground(.hidden)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text(title).saudadeFont(.displayS).foregroundStyle(.ink)
                            .lineLimit(1)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ToolbarItem(placement: .topBarLeading) { leading }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { dismiss() }.fontWeight(.semibold)
                            .accessibilityIdentifier("sheet-done")
                    }
                }
        }
    }
}

extension PhoneSheetScaffold where Leading == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, leading: { EmptyView() }, content: content)
    }
}

/// A section head in a sheet: `label` caps in `ink-3`, 20 pt above.
struct PhoneSectionHead<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).saudadeFont(.label).textCase(.uppercase).foregroundStyle(.ink3)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: SaudadeSpace.s8)
            trailing
        }
        .padding(.top, SaudadeSpace.s20)
    }
}

extension PhoneSectionHead where Trailing == EmptyView {
    init(_ title: String) { self.init(title: title) { EmptyView() } }
}

/// A value row (components/Slider): the name on the left, the value as a `readout` on the right,
/// the slider under them. 44 pt slider row.
struct PhoneValueRow: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var step: Double? = nil
    var tint: Color? = nil
    /// The readout; percent of the range by default.
    var format: (Double) -> String = { "\(Int(($0 * 100).rounded()))" }
    var onEditingChanged: (Bool) -> Void = { _ in }
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).saudadeFont(.body).foregroundStyle(.ink)
                Spacer(minLength: SaudadeSpace.s8)
                Text(format(value)).saudadeFont(.readout).foregroundStyle(.ink2).monospacedDigit()
            }
            Group {
                if let step {
                    Slider(value: $value, in: range, step: step, onEditingChanged: onEditingChanged)
                } else {
                    Slider(value: $value, in: range, onEditingChanged: onEditingChanged)
                }
            }
            .tint(tint ?? style.accent)
            .frame(minHeight: SaudadeSize.Phone.hit)
            .accessibilityLabel(title)
            .accessibilityValue(format(value))
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Lanes

/// Note bars for a lane on the stage, `thickness` tall, spread over the lane's height by pitch.
/// `rect` is shared with the glow layer so glows sit exactly on the bars.
enum PhoneLaneGeometry {
    static func rect(for n: Note, in notes: [Note], size: CGSize, duration: Double, thickness: CGFloat,
                     inset: CGFloat = 10) -> CGRect? {
        guard duration > 0, let lo = notes.map(\.pitch).min(), let hi = notes.map(\.pitch).max() else { return nil }
        let span = Double(max(hi - lo, 11))
        let x = CGFloat(n.start / duration) * size.width
        let w = max(CGFloat(n.duration / duration) * size.width, 3)
        guard x + w >= 0, x <= size.width else { return nil }
        let t = 1 - Double(n.pitch - lo) / span
        let y = inset + CGFloat(t) * max(size.height - inset * 2 - thickness, 1)
        return CGRect(x: x, y: y, width: w, height: thickness)
    }
}

/// Draws a lane's notes on the stage; under Increase Contrast each bar gets a 1 pt `stage-ink`
/// outline at 30% (README › Accessibility).
struct PhoneLaneNotes: View {
    let notes: [Note]
    let duration: Double
    let color: Color
    var thickness: CGFloat = SaudadeSize.Touch.note
    var track = TrackID.piano
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Canvas { ctx, size in
            for n in notes {
                guard let r = PhoneLaneGeometry.rect(for: n, in: notes, size: size, duration: duration, thickness: thickness)
                else { continue }
                let path = Path(roundedRect: r, cornerRadius: SaudadeRadius.note)
                ctx.fill(path, with: .color(color))
                if contrast == .increased {
                    ctx.stroke(path, with: .color(Color.stageInk.opacity(0.3)), lineWidth: 1)
                }
            }
        }
        .modifier(NoteRevealMask(track: track))
    }
}

/// Seconds between time labels, so they never crowd: about four labels across the phone.
func phoneLabelStep(for duration: Double) -> Double {
    [5, 10, 15, 30, 60].first { duration / $0 <= 4.5 } ?? 60
}

// MARK: - Orientation

/// iPhone is portrait everywhere except the piano roll, which may rotate (HANDOFF §5.5, §11.5).
/// The app delegate answers `supportedInterfaceOrientationsFor` from `allowed`; screens change
/// it as they appear. iPad ignores it (`.all`).
enum PhoneOrientation {
    @MainActor static var allowed: UIInterfaceOrientationMask = .all
    /// An iPhone that folds is never locked: held upright and opened, its inner display is wide,
    /// and a portrait lock left the app lying on its side there.
    @MainActor static var deviceFolds = false {
        didSet { if deviceFolds, !oldValue { apply(.all) } }
    }

    @MainActor static func set(_ mask: UIInterfaceOrientationMask) {
        guard UIDevice.current.userInterfaceIdiom == .phone, !deviceFolds else { return }
        apply(mask)
    }

    @MainActor private static func apply(_ mask: UIInterfaceOrientationMask) {
        guard allowed != mask else { return }
        allowed = mask
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            // Only when it lies on its side: iOS holds on to the request, also past an unlock.
            if mask == .portrait, !scene.effectiveGeometry.interfaceOrientation.isPortrait {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
            }
        }
    }
}

final class PhoneAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated { PhoneOrientation.allowed }
    }
}
#endif
