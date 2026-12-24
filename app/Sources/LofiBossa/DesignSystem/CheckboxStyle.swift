#if os(macOS)
import SwiftUI

/// The Mac's checkbox in the app's own accent, with the check in `on-accent`. The system one takes
/// the Mac's accent wherever no tint reaches it, and draws a white check on Bossa's light teal
/// at night. Use it through `checkboxToggleStyle()`, which is a switch on iOS.
struct SaudadeCheckboxStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: { configuration.label }
            .buttonStyle(BoxStyle(isOn: configuration.isOn))
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.checkbox)
            }
    }

    private struct BoxStyle: ButtonStyle {
        let isOn: Bool
        func makeBody(configuration: Configuration) -> some View { BoxBody(configuration: configuration, isOn: isOn) }
    }

    private struct BoxBody: View {
        let configuration: ButtonStyleConfiguration
        let isOn: Bool
        @Environment(\.saudadeStyle) private var style
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused
        @State private var hovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                shape
                    .fill(isOn ? style.accent : Color.surface)
                    .overlay { if !isOn { shape.fill(Color.ink.opacity(configuration.isPressed ? 0.16 : (hovered ? 0.08 : 0))) } }
                    .overlay { if !isOn { shape.strokeBorder(Color.ink3, lineWidth: SaudadeStroke.control) } }
                    .overlay {
                        if isOn { Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(style.onAccent) }
                    }
                    .opacity(isOn && configuration.isPressed ? 0.8 : 1)
                    .frame(width: 14, height: 14)
                    .saudadeFocusRing(isFocused, in: shape)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                configuration.label
            }
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(Rectangle())
            .focusEffectDisabled()
            .onHover { hovered = $0 }
        }
    }
}
#endif
