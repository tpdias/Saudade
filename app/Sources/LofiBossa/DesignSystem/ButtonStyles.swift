import SwiftUI

// Buttons (docs/design/saudade/components/Button/README.md).
//
//     Button("Generate") { … }.buttonStyle(.saudadePrimary)       // one per view, style accent
//     Button("Cancel") { … }.buttonStyle(.saudadeSecondary)       // outlined
//     Button("Show All") { … }.buttonStyle(.saudadePlain)         // text in accent
//     Button("Delete", role: .destructive) { … }.buttonStyle(.saudadeDestructive)
//     Button("Generate New Take") { … }.buttonStyle(.saudadeBand(primary: true))   // on the band only
//     Button { … } label: { Image(systemName: "play.fill") }.buttonStyle(.saudadePlayDisc)
//
// Capsules are only for band actions and the play disc. Every other button is a rounded
// rectangle: `radius-control` 6 on Mac and iPad, `radius-tile` 10 on iPhone. States: hover
// (primary brightens 8%, secondary fills `surface-sunk`), pressed (scale 0.97 over `dur-tap`),
// disabled (`surface-sunk` fill, `ink-3` label, no outline) and keyboard focus (3 pt `focus`
// ring, 2 pt outside; the system ring is turned off so it isn't drawn twice).

// MARK: - Metrics

/// Per-platform button metrics from the Button README.
struct SaudadeButtonMetrics: Equatable, Sendable {
    var height: CGFloat
    var padding: CGFloat
    var radius: CGFloat
    var fontSize: CGFloat

    static func `for`(_ platform: SaudadePlatform, controlSize: ControlSize = .regular) -> SaudadeButtonMetrics {
        var m: SaudadeButtonMetrics
        switch platform {
        case .mac: m = SaudadeButtonMetrics(height: SaudadeSize.control, padding: 12, radius: SaudadeRadius.control, fontSize: 13)
        case .pad: m = SaudadeButtonMetrics(height: SaudadeSize.Touch.control, padding: 16, radius: SaudadeRadius.control, fontSize: 15)
        case .phone: m = SaudadeButtonMetrics(height: SaudadeSize.Phone.control, padding: 18, radius: SaudadeRadius.tile, fontSize: 17)
        }
        switch controlSize {
        case .mini, .small:
            // Inline buttons in banners and editors; `saudadeHitTarget` keeps a finger's 44 pt.
            m.height -= platform == .mac ? 6 : 8
            m.padding -= 4
        case .large, .extraLarge:
            m.height += platform == .mac ? 6 : 8
            m.padding += 4
        default: break
        }
        return m
    }
}

// MARK: - Kinds

enum SaudadeButtonKind: Sendable {
    case primary, secondary, plain, destructive
}

/// The four chrome buttons.
struct SaudadeButtonStyle: ButtonStyle {
    var kind: SaudadeButtonKind
    /// A working primary button (Generate while generating) keeps its look and pulses its glow.
    var isBusy = false

    func makeBody(configuration: Configuration) -> some View {
        SaudadeButtonBody(configuration: configuration, kind: kind, isBusy: isBusy)
    }
}

private struct SaudadeButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: SaudadeButtonKind
    let isBusy: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused
    @Environment(\.controlSize) private var controlSize
    @Environment(\.saudadeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        let m = SaudadeButtonMetrics.for(.current, controlSize: controlSize)
        let enabled = isEnabled || isBusy
        let shape = RoundedRectangle(cornerRadius: m.radius, style: .continuous)
        configuration.label
            .font(.system(size: m.fontSize, weight: kind == .primary ? .semibold : .regular))
            .lineLimit(1)
            .foregroundStyle(foreground(enabled))
            .padding(.horizontal, kind == .plain ? m.padding / 2 : m.padding)
            .frame(minHeight: m.height)
            .background { if let fill = fill(enabled) { shape.fill(fill) } }
            .brightness(kind == .primary && enabled && isHovered ? 0.08 : 0)
            .overlay { if let stroke = stroke(enabled) { shape.strokeBorder(stroke, lineWidth: SaudadeStroke.control) } }
            .background { if isBusy { BreathingGlow(color: style.glow, still: reduceMotion) } }
            .saudadeHitTarget(shape)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(SaudadeMotion.animation(SaudadeMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
            .saudadeFocusRing(isFocused, in: shape)
            .focusEffectDisabled()
            .onHover { isHovered = $0 }
    }

    private func foreground(_ enabled: Bool) -> Color {
        guard enabled else { return .ink3 }
        switch kind {
        case .primary: return style.onAccent
        case .secondary: return .ink
        case .plain: return style.accent
        case .destructive: return .statusFailure
        }
    }

    private func fill(_ enabled: Bool) -> Color? {
        guard enabled else { return kind == .plain ? nil : .surfaceSunk }
        switch kind {
        case .primary: return style.accent
        case .secondary, .destructive: return isHovered || configuration.isPressed ? .surfaceSunk : nil
        case .plain: return configuration.isPressed ? .surfaceSunk : nil
        }
    }

    private func stroke(_ enabled: Bool) -> Color? {
        guard enabled else { return nil }
        switch kind {
        case .secondary: return .controlStroke
        case .destructive: return .statusFailure
        case .primary, .plain: return nil
        }
    }
}

/// Band actions (StyleBand): 34 pt capsules. The one primary is the glow capsule (the Bossa
/// accent on the light-mode sun band); the others are band ink at 14%.
struct SaudadeBandButtonStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        BandBody(configuration: configuration, primary: primary)
    }

    private struct BandBody: View {
        let configuration: ButtonStyleConfiguration
        let primary: Bool
        @Environment(\.saudadeStyle) private var style
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovered = false

        var body: some View {
            let lifted = isHovered && isEnabled
            configuration.label
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(primary ? style.onBandAction : style.bandInk)
                .padding(.horizontal, SaudadeSpace.s16)
                .frame(minHeight: SaudadePlatform.current.isTouch ? SaudadeSize.Phone.hit : SaudadeSize.bandAction)   // a finger's 44 pt on iPad
                // A button, not a tag: a rounded rectangle, and the quiet ones get an edge.
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(primary ? style.bandAction : style.bandInk.opacity(lifted ? 0.24 : 0.14)))
                .overlay {
                    if !primary {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(style.bandInk.opacity(0.38), lineWidth: 1)
                    }
                }
                .brightness(primary && lifted ? 0.08 : 0)
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .opacity(isEnabled ? 1 : 0.45)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(SaudadeMotion.animation(SaudadeMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
                .saudadeFocusRing(isFocused, in: RoundedRectangle(cornerRadius: 10, style: .continuous), color: style.bandFocus)
                .focusEffectDisabled()
                .onHover { isHovered = $0 }
        }
    }
}

/// The play disc on the transport: `stageGlow` fill (the glow; the accent on a light stage) and
/// its glyph, brighter under the pointer, pressed 0.94, dimmed when disabled. The only filled
/// circle in the app.
struct SaudadePlayDiscStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        DiscBody(configuration: configuration)
    }

    private struct DiscBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.saudadeStyle) private var style
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovered = false

        var body: some View {
            let size = SaudadeSize.playDisc()
            configuration.label
                .font(.system(size: size * 0.37, weight: .semibold))
                .foregroundStyle(style.onStageGlow)
                .frame(width: size, height: size)
                .background(Circle().fill(style.stageGlow))
                .brightness(isHovered && isEnabled ? 0.08 : 0)
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(Circle())
                .scaleEffect(configuration.isPressed ? 0.94 : 1)
                .animation(SaudadeMotion.animation(SaudadeMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
                .saudadeFocusRing(isFocused, in: Circle(), onStage: true)
                .focusEffectDisabled()
                .onHover { isHovered = $0 }
        }
    }
}

extension ButtonStyle where Self == SaudadeButtonStyle {
    static var saudadePrimary: SaudadeButtonStyle { SaudadeButtonStyle(kind: .primary) }
    static var saudadeSecondary: SaudadeButtonStyle { SaudadeButtonStyle(kind: .secondary) }
    static var saudadePlain: SaudadeButtonStyle { SaudadeButtonStyle(kind: .plain) }
    static var saudadeDestructive: SaudadeButtonStyle { SaudadeButtonStyle(kind: .destructive) }
}

extension ButtonStyle where Self == SaudadeBandButtonStyle {
    static func saudadeBand(primary: Bool = false) -> SaudadeBandButtonStyle { SaudadeBandButtonStyle(primary: primary) }
}

extension ButtonStyle where Self == SaudadePlayDiscStyle {
    static var saudadePlayDisc: SaudadePlayDiscStyle { SaudadePlayDiscStyle() }
}

private struct BreathingGlow: View {
    let color: Color
    let still: Bool
    var body: some View {
        if still {
            RoundedRectangle(cornerRadius: SaudadeRadius.tile).fill(color.opacity(0.35)).blur(radius: 10)
        } else {
            TimelineView(.animation) { tl in
                let phase = (sin(tl.date.timeIntervalSinceReferenceDate * 2 * .pi / SaudadeMotion.writePulse / 2) + 1) / 2
                RoundedRectangle(cornerRadius: SaudadeRadius.tile).fill(color.opacity(0.25 + 0.4 * phase))
                    .blur(radius: 8 + 6 * phase).scaleEffect(1.04 + 0.06 * phase)
            }
        }
    }
}

// MARK: - Deprecated styles (screen PRs move to the Saudade styles above)

/// Deprecated: `.saudadePrimary`. `capsule` is ignored (capsules are for band actions only).
struct LFBPrimaryButtonStyle: ButtonStyle {
    var capsule = false
    var isBusy = false
    func makeBody(configuration: Configuration) -> some View {
        SaudadeButtonStyle(kind: .primary, isBusy: isBusy).makeBody(configuration: configuration)
    }
}

/// Deprecated toggle chip: outlined when off, accent wash and accent label when on. `capsule` is
/// ignored (chips are never capsules).
struct LFBChipStyle: ButtonStyle {
    var isOn = false
    var capsule = true

    func makeBody(configuration: Configuration) -> some View {
        ChipBody(configuration: configuration, isOn: isOn)
    }

    private struct ChipBody: View {
        let configuration: ButtonStyleConfiguration
        let isOn: Bool
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused
        @Environment(\.saudadeStyle) private var style

        var body: some View {
            let m = SaudadeButtonMetrics.for(.current, controlSize: .small)
            let shape = RoundedRectangle(cornerRadius: m.radius, style: .continuous)
            configuration.label
                .font(.system(size: m.fontSize, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(isOn ? style.accent : Color.ink)
                .padding(.horizontal, m.padding)
                .frame(minHeight: m.height)
                .background(shape.fill(isOn ? style.wash : (configuration.isPressed ? Color.surfaceSunk : .clear)))
                .overlay(shape.strokeBorder(isOn ? style.accent : Color.controlStroke, lineWidth: SaudadeStroke.control))
                .contentShape(shape)
                .opacity(isEnabled ? 1 : 0.45)
                .saudadeFocusRing(isFocused, in: shape)
                .focusEffectDisabled()
        }
    }
}

/// Deprecated icon button: a bare glyph in `ink-2`, `surface-sunk` under the press. `solid` adds
/// a surface fill and control outline.
struct LFBIconButtonStyle: ButtonStyle {
    var solid = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: SaudadeRadius.control, style: .continuous)
        configuration.label
            .foregroundStyle(configuration.isPressed ? Color.ink : .ink2)
            .background(shape.fill(solid ? Color.surface : (configuration.isPressed ? .surfaceSunk : .clear)))
            .overlay { if solid { shape.strokeBorder(Color.controlStroke, lineWidth: SaudadeStroke.control) } }
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.4)
    }
}

/// Deprecated control look used by older custom controls: the fill in its shape, flat (Saudade
/// raises almost nothing), with press feedback. `mid`/`high` elevation gets `shadow-raised`;
/// Increase Contrast swaps it for a border.
private struct LFBDepth<S: InsettableShape, F: ShapeStyle>: ViewModifier {
    let shape: S
    let fill: F
    let elevation: LFBElevation
    let pressed: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let raised = elevation.wideRadius >= LFBElevation.mid.wideRadius
        content
            .background(fill, in: shape)
            .overlay { if contrast == .increased && !raised { shape.strokeBorder(Color.controlStroke, lineWidth: 1) } }
            .modifier(OptionalRaised(raised: raised, shape: shape))
            .scaleEffect(pressed ? 0.97 : 1)
            .animation(SaudadeMotion.press, value: pressed)
    }
}

private struct OptionalRaised<S: InsettableShape>: ViewModifier {
    let raised: Bool
    let shape: S
    func body(content: Content) -> some View {
        if raised { content.saudadeShadow(.raised, in: shape) } else { content }
    }
}

extension View {
    /// Deprecated: draw controls with the Saudade button styles.
    func lfbDepth<S: InsettableShape, F: ShapeStyle>(_ shape: S, fill: F, elevation: LFBElevation = .low,
                                           pressed: Bool = false, highlight: Bool = true) -> some View {
        modifier(LFBDepth(shape: shape, fill: fill, elevation: elevation, pressed: pressed))
    }
}
