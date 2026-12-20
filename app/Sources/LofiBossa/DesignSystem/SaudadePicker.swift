import SwiftUI

/// A segmented picker in the app's own tint. On the Mac the system one follows the person's
/// accent colour (green, say) and always draws white text, which is unreadable on a light accent
/// in the dark appearance. This one fills the chosen segment with the style's `accent` and draws
/// its label in `on-accent`, the pair the design system already guarantees contrast for. VoiceOver
/// and the keyboard see a normal segmented picker. On iOS it is the system picker, which follows
/// the app's tint.
struct SaudadePicker<Value: Hashable, Label: View>: View {
    @Binding var selection: Value
    let options: [Value]
    var isDisabled: (Value) -> Bool = { _ in false }
    @ViewBuilder var label: (Value) -> Label

    #if os(macOS)
    @Environment(\.saudadeStyle) private var style
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let on = option == selection
                Button { selection = option } label: {
                    label(option)
                        .font(.system(size: 13, weight: on ? .semibold : .regular))
                        .lineLimit(1)
                        // Switched off (the tutorial locks them): the choice stays readable, as accent text
                        // on a soft accent fill, instead of dimming the filled segment into the background.
                        .foregroundStyle(on ? (isEnabled ? style.onAccent : style.accent) : Color.ink.opacity(isEnabled ? 1 : 0.5))
                        .padding(.horizontal, SaudadeSpace.s12)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, minHeight: 22)
                        .background {
                            if on { RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isEnabled ? style.accent : style.accent.opacity(0.22)) }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isDisabled(option))
                .opacity(isDisabled(option) ? 0.4 : 1)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.ink.opacity(0.09)))
        .overlay {
            if contrast == .increased {
                RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.ink.opacity(0.5), lineWidth: 1)
            }
        }
        .accessibilityRepresentation {
            Picker("", selection: $selection) {
                ForEach(options, id: \.self) { option in label(option).tag(option).disabled(isDisabled(option)) }
            }
            .pickerStyle(.segmented)
        }
    }
    #else
    var body: some View {
        Picker("", selection: $selection) {
            ForEach(options, id: \.self) { option in label(option).tag(option).disabled(isDisabled(option)) }
        }
        .pickerStyle(.segmented)
    }
    #endif
}
