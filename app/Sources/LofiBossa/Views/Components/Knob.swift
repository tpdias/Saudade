import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Compact rotary control for the per-track effects (components/Knob): a 40 pt dial (52 on touch)
/// with a 270° sweep, the value under it in `readout` and the name in `caption`.
///
/// Drag up or down (Shift for fine steps), arrow keys ±1 (Shift ±10), double-click to reset.
/// VoiceOver and Full Keyboard Access get a native slider.
struct Knob: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    /// Pan: the arc grows from 12 o'clock.
    var bipolar = false
    var defaultValue: Double = 0
    /// The readout under the dial.
    var format: (Double) -> String = { "\(Int(($0 * 100).rounded()))" }

    @Environment(\.saudadeStyle) private var style
    @Environment(\.isEnabled) private var isEnabled
    @FocusState private var focused: Bool
    @State private var dragStart: Double?

    private var touch: Bool { SaudadePlatform.current.isTouch }
    private var dial: CGFloat { touch ? 52 : 40 }
    private var span: Double { range.upperBound - range.lowerBound }
    private var fraction: Double { (value - range.lowerBound) / span }

    /// 0 at 7:30 (225°), clockwise through 270°.
    private static let sweep = 0.75
    private static let startTrim = 0.125 + 0.25   // Circle() starts at 3 o'clock; 7:30 is 3/8 of a turn on

    var body: some View {
        VStack(spacing: SaudadeSpace.s4) {
            dialView
            Text(verbatim: format(value)).saudadeFont(.readout).foregroundStyle(isEnabled ? Color.ink : .ink3)
                .monospacedDigit()
            Text(title).saudadeFont(.caption).foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(width: touch ? 64 : 56)
        .accessibilityRepresentation {
            Slider(value: $value, in: range) { Text(title) }
                .accessibilityValue(format(value))
        }
    }

    private var dialView: some View {
        let lw: CGFloat = 3
        return ZStack {
            arc(from: 0, to: Self.sweep).stroke(Color.hairline, style: StrokeStyle(lineWidth: lw, lineCap: .round))
            valueArc.stroke(isEnabled ? style.accent : .ink3, style: StrokeStyle(lineWidth: lw, lineCap: .round))
            Circle().fill(Color.surface)
                .overlay(Circle().strokeBorder(Color.controlStroke, lineWidth: SaudadeStroke.control))
                .padding(lw + 3)
            Capsule().fill(Color.ink)
                .frame(width: 2, height: dial * 0.2)
                .offset(y: -dial * 0.2)
                .rotationEffect(.degrees(-135 + 270 * fraction))
        }
        .frame(width: dial, height: dial)
        .contentShape(Circle())
        .focusable(isEnabled)
        .focused($focused)
        .focusEffectDisabled()
        .saudadeFocusRing(focused, in: Circle())
        .gesture(drag)
        // simultaneous: the drag claims every press, so a plain tap gesture would never hear a click
        .simultaneousGesture(TapGesture(count: 2).onEnded { set(defaultValue) })
        .onKeyPress(keys: [.upArrow, .rightArrow, .downArrow, .leftArrow]) { press in
            let up = press.key == .upArrow || press.key == .rightArrow
            let step = span * (press.modifiers.contains(.shift) ? 0.1 : 0.01)
            set(value + (up ? step : -step))
            return .handled
        }
    }

    private func arc(from a: Double, to b: Double) -> some Shape {
        Circle().trim(from: a, to: b).rotation(.degrees(135))
    }

    private var valueArc: some Shape {
        if bipolar {
            let mid = Self.sweep / 2, at = fraction * Self.sweep
            return arc(from: min(mid, at), to: max(mid, at))
        }
        return arc(from: 0, to: fraction * Self.sweep)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { g in
                if dragStart == nil { dragStart = value; focused = true }
                let fine = Self.isShiftDown ? 0.25 : 1
                set((dragStart ?? value) - Double(g.translation.height) / 150 * span * fine)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func set(_ v: Double) {
        value = min(max(v, range.lowerBound), range.upperBound)
    }

    private static var isShiftDown: Bool {
        #if os(macOS)
        NSEvent.modifierFlags.contains(.shift)
        #else
        false
        #endif
    }
}

#Preview("Knobs") {
    struct P: View {
        @State var a = 0.35
        @State var pan = -0.4
        var body: some View {
            HStack {
                Knob(title: "Warmth", value: $a)
                Knob(title: "Pan", value: $pan, range: -1...1, bipolar: true, format: { "\(Int(($0 * 100).rounded()))" })
            }
            .padding()
        }
    }
    return P()
}
