import SwiftUI
#if os(macOS)
import AppKit
#endif

/// A value row (components/Slider): the name and the value on one line, a thin track beneath,
/// a hairline under the row. A small tick marks the style's default; double-click returns to it.
/// No explanatory sentence: help goes in the tooltip and the accessibility hint.
struct ValueSlider: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var step: Double? = nil
    /// The style's default: a tick on the track, and where double-click returns.
    var defaultValue: Double? = nil
    /// The value as shown on the right (mono, tabular).
    var format: (Double) -> String = { "\(Int(($0 * 100).rounded()))" }
    var help: LocalizedStringKey? = nil
    var showsRule = true
    var accessibilityIdentifier: String? = nil
    var onEditingChanged: (Bool) -> Void = { _ in }
    /// Set by hand in the Mixer: a dot after the title, which gives it back.
    var giveBack: (() -> Void)? = nil

    @State private var isDragging = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.saudadeStyle) private var style
    @Environment(\.colorSchemeContrast) private var contrast
    @FocusState private var focused: Bool

    private var touch: Bool { SaudadePlatform.current.isTouch }
    private var thumb: CGFloat { touch ? 24 : 16 }
    private var span: Double { max(range.upperBound - range.lowerBound, .ulpOfOne) }
    private func fraction(_ v: Double) -> Double { min(max((v - range.lowerBound) / span, 0), 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).saudadeFont(.body).foregroundStyle(isEnabled ? Color.ink : .ink3)
                if let giveBack { HandSetDot(giveBack: giveBack) }
                Spacer(minLength: SaudadeSpace.s8)
                Text(verbatim: format(value)).saudadeFont(.readout).monospacedDigit()
                    .foregroundStyle(isEnabled ? Color.ink2 : .ink3)
            }
            track
        }
        .padding(.vertical, SaudadeSpace.s8)
        .overlay(alignment: .bottom) {
            if showsRule { Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline) }
        }
        .modifier(OptionalHelp(help: help))
        .accessibilityRepresentation {
            Slider(value: $value, in: range) { Text(title) }
                .accessibilityValue(format(value))
                .modifier(OptionalGiveBack(giveBack: giveBack))
                .modifier(OptionalHint(hint: help))
                .modifier(OptionalIdentifier(id: accessibilityIdentifier))
        }
    }

    private var track: some View {
        GeometryReader { geo in
            let w = geo.size.width - thumb
            let x = CGFloat(fraction(value)) * w
            ZStack(alignment: .leading) {
                Capsule().fill(Color.surfaceSunk)
                    .overlay(Capsule().strokeBorder(Color.hairline, lineWidth: SaudadeStroke.hairline))
                    .frame(height: 4)
                    .padding(.horizontal, thumb / 2)
                Capsule().fill(isEnabled ? style.accent : .ink3)
                    .frame(width: max(x, 0), height: 4)
                    .padding(.leading, thumb / 2)
                if let d = defaultValue {
                    Rectangle().fill(Color.ink3).frame(width: 1, height: 10)
                        .offset(x: thumb / 2 + CGFloat(fraction(d)) * w - 0.5)
                }
                Circle().fill(.white)
                    .overlay(Circle().strokeBorder(contrast == .increased ? Color.controlStroke : .black.opacity(0.12),
                                                   lineWidth: contrast == .increased ? 1.5 : 0.5))
                    .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
                    .frame(width: thumb, height: thumb)
                    .saudadeFocusRing(focused, in: Circle())   // before the offset, which moves only what is drawn
                    .offset(x: x)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                focused = true
                if !isDragging { isDragging = true; onEditingChanged(true) }
                set(range.lowerBound + Double((g.location.x - thumb / 2) / max(w, 1)) * span)
            }.onEnded { _ in
                isDragging = false
                onEditingChanged(false)
            })
            // simultaneous: the drag claims every press, so a plain tap gesture would never hear a click
            .simultaneousGesture(TapGesture(count: 2).onEnded { if let defaultValue { set(defaultValue) } })
        }
        .frame(height: touch ? SaudadeSize.Touch.hit - 12 : 20)
        .focusable(isEnabled)
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            let up = press.key == .rightArrow || press.key == .upArrow
            let unit = step ?? span / 100
            set(value + (up ? 1 : -1) * unit * (press.modifiers.contains(.shift) ? 10 : 1))
            return .handled
        }
    }

    private func set(_ v: Double) {
        var v = min(max(v, range.lowerBound), range.upperBound)
        if let step { v = (v / step).rounded() * step }
        guard v != value else { return }
        #if os(iOS)
        if let d = defaultValue, (value - d) * (v - d) <= 0, v != d || value != d { StageHaptics.selection() }
        #endif
        value = v
    }
}

private struct OptionalHelp: ViewModifier {
    let help: LocalizedStringKey?
    func body(content: Content) -> some View {
        if let help { content.help(help) } else { content }
    }
}

private struct OptionalGiveBack: ViewModifier {
    let giveBack: (() -> Void)?
    func body(content: Content) -> some View {
        if let giveBack { content.accessibilityAction(named: "Give Back to the Character Pad", giveBack) } else { content }
    }
}

private struct OptionalHint: ViewModifier {
    let hint: LocalizedStringKey?
    func body(content: Content) -> some View {
        if let hint { content.accessibilityHint(hint) } else { content }
    }
}

private struct OptionalIdentifier: ViewModifier {
    let id: String?
    func body(content: Content) -> some View {
        if let id { content.accessibilityIdentifier(id) } else { content }
    }
}

/// A section head in the inspector and sheets: `label` caps in `ink-3`.
struct SectionHead: View {
    let title: LocalizedStringKey
    init(_ title: LocalizedStringKey) { self.title = title }
    var body: some View {
        Text(title).textCase(.uppercase).saudadeFont(.label).foregroundStyle(Color.ink3)
            .accessibilityAddTraits(.isHeader)
    }
}

#Preview("Value rows") {
    struct P: View {
        @State var a = 0.7
        @State var b = 0.3
        var body: some View {
            VStack(spacing: 0) {
                ValueSlider(title: "Warmth", value: $a, defaultValue: 0.6, help: "Low-pass filter on the whole mix")
                ValueSlider(title: "Reverb", value: $b, defaultValue: 0.3)
                ValueSlider(title: "Vinyl", value: $b).disabled(true)
            }
            .padding()
            .frame(width: 272)
        }
    }
    return P()
}
