import SwiftUI

/// A segmented picker in the app's own tint. On the Mac the system one follows the person's
/// accent colour (green, say) and always draws white text, which is unreadable on a light accent
/// in the dark appearance. This one fills the chosen segment with the style's `accent` and draws
/// its label in `on-accent`, the pair the design system already guarantees contrast for. VoiceOver
/// sees a normal segmented picker named `title`, and with keyboard navigation on it is one stop
/// whose arrow keys move the choice. On iOS it is the system picker, which follows the app's tint.
///
///     SaudadePicker("Style", selection: $style, options: MusicStyle.allCases) { Text($0.title) }
///     SaudadePicker("Tool", selection: $tool, options: tools, symbol: { $0.symbol }) { Text($0.name) }
struct SaudadePicker<Value: Hashable>: View {
    /// What is being chosen, for VoiceOver; it isn't drawn.
    let title: LocalizedStringKey
    @Binding var selection: Value
    let options: [Value]
    /// Draws an SF Symbol for each option; its `label` is then only spoken.
    let symbol: ((Value) -> String)?
    let isDisabled: (Value) -> Bool
    let label: (Value) -> Text

    init(_ title: LocalizedStringKey, selection: Binding<Value>, options: [Value], symbol: ((Value) -> String)? = nil,
         isDisabled: @escaping (Value) -> Bool = { _ in false }, label: @escaping (Value) -> Text) {
        self.title = title
        _selection = selection
        self.options = options
        self.symbol = symbol
        self.isDisabled = isDisabled
        self.label = label
    }

    /// The option `step` places along that can be chosen, for the arrow keys; nil at the end.
    static func neighbour(of current: Value, in options: [Value], step: Int, isDisabled: (Value) -> Bool = { _ in false }) -> Value? {
        guard var i = options.firstIndex(of: current) else { return nil }
        repeat { i += step } while options.indices.contains(i) && isDisabled(options[i])
        return options.indices.contains(i) ? options[i] : nil
    }

    #if os(macOS)
    @Environment(\.saudadeStyle) private var style
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: SaudadePickerMetrics.gap) {
            ForEach(options, id: \.self) { option in
                Button { selection = option } label: {
                    if let symbol { Image(systemName: symbol(option)) } else { label(option) }
                }
                .buttonStyle(SaudadeSegmentStyle(isOn: option == selection, padding: symbol == nil ? SaudadePickerMetrics.padding : SaudadeSpace.s12))
                .focusable(false)   // the whole picker is one stop
                .disabled(isDisabled(option))
                .opacity(isDisabled(option) ? 0.4 : 1)
            }
        }
        .padding(SaudadePickerMetrics.gap)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.ink.opacity(0.09)))
        .overlay {
            if contrast == .increased {
                RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.ink.opacity(0.5), lineWidth: 1)
            }
        }
        .saudadeFocusRing(focused, cornerRadius: 9)
        .focusable(isEnabled, interactions: .activate)
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { press in
            guard press.modifiers.isDisjoint(with: [.command, .control, .option, .shift]) else { return .ignored }
            if let next = Self.neighbour(of: selection, in: options, step: press.key == .leftArrow ? -1 : 1, isDisabled: isDisabled) {
                selection = next
            }
            return .handled
        }
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.self) { option in label(option).tag(option).disabled(isDisabled(option)) }
            }
            .pickerStyle(.segmented)
            .fixedSize(horizontal: false, vertical: true)   // or VoiceOver's frame grows far past the picker
        }
    }
    #else
    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(options, id: \.self) { option in
                Group {
                    if let symbol { Image(systemName: symbol(option)).accessibilityLabel(label(option)) } else { label(option) }
                }
                .tag(option).disabled(isDisabled(option))
            }
        }
        .pickerStyle(.segmented)
    }
    #endif
}

#if os(macOS)
enum SaudadePickerMetrics {
    static let fontSize: CGFloat = 13
    static let gap: CGFloat = 2
    /// Tight, so three tabs fit the inspector at its narrowest (240 pt) in every language.
    static let padding: CGFloat = 6
    static let minimumScale: CGFloat = 0.8
}

/// One segment: filled when chosen, a faint lift on hover and press when not.
private struct SaudadeSegmentStyle: ButtonStyle {
    let isOn: Bool
    let padding: CGFloat

    func makeBody(configuration: Configuration) -> some View { Segment(configuration: configuration, isOn: isOn, padding: padding) }

    private struct Segment: View {
        let configuration: ButtonStyleConfiguration
        let isOn: Bool
        let padding: CGFloat
        @Environment(\.saudadeStyle) private var style
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
            configuration.label
                .font(.system(size: SaudadePickerMetrics.fontSize, weight: isOn ? .semibold : .regular))
                .lineLimit(1)
                .minimumScaleFactor(SaudadePickerMetrics.minimumScale)
                // Switched off (the tutorial locks them): the choice stays readable, as accent text
                // on a soft accent fill, instead of dimming the filled segment into the background.
                .foregroundStyle(isOn ? (isEnabled ? style.onAccent : style.accent) : Color.ink.opacity(isEnabled ? 1 : 0.5))
                .padding(.horizontal, padding)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, minHeight: 22)
                .background {
                    if isOn {
                        shape.fill(isEnabled ? style.accent : style.accent.opacity(0.22))
                    } else if isEnabled {
                        shape.fill(Color.ink.opacity(configuration.isPressed ? 0.14 : (hovered ? 0.07 : 0)))
                    }
                }
                .opacity(isOn && configuration.isPressed ? 0.85 : 1)
                .contentShape(shape)
                .onHover { hovered = $0 }
        }
    }
}
#endif
