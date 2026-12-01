import SwiftUI

/// The floating glass toolbar over a selected section (components/SectionBar):
/// Cut · Copy · Paste · Duplicate · Delete | Loop | **Rewrite**. Labels show when there is room,
/// otherwise icons with tooltips. It sits on the stage, so it is always drawn dark.
struct SectionBar: View {
    var showsLabels: Bool
    var canPaste: Bool
    var onAction: (SectionAction) -> Void

    @Environment(\.saudadeStyle) private var style
    private var touch: Bool { SaudadePlatform.current.isTouch }
    private var height: CGFloat { touch ? SaudadeSize.Touch.hit : 36 }

    var body: some View {
        HStack(spacing: 2) {
            item("scissors", "Cut", .cut, help: "Cut (⌘X)")
            item("doc.on.doc", "Copy", .copy, help: "Copy (⌘C)")
            item("doc.on.clipboard", "Paste", .paste, help: "Paste at the playhead (⌘V)", enabled: canPaste)
            item("plus.square.on.square", "Duplicate", .duplicate, help: "Duplicate after (⌘D)")
            item("trash", "Delete", .delete, help: "Delete (⌫)")
            divider
            item("repeat", "Loop", .useAsLoop, help: "Loop this section")
            divider
            Button { onAction(.rewrite) } label: {
                Label("Rewrite", systemImage: "arrow.triangle.2.circlepath")
                    .labelStyle(SectionBarLabelStyle(showsTitle: true))
            }
            .buttonStyle(SectionBarButtonStyle(height: height - 8, primary: true))
            .help("Rewrite this section with the model")
            .accessibilityLabel("Rewrite section")
        }
        .padding(4)
        .frame(height: height)
        .modifier(GlassTile())
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Section")
    }

    private var divider: some View {
        Rectangle().fill(Color.stageLineStrong).frame(width: 1, height: height * 0.5).padding(.horizontal, 3)
    }

    private func item(_ symbol: String, _ title: LocalizedStringKey, _ action: SectionAction,
                      help: LocalizedStringKey, enabled: Bool = true) -> some View {
        Button { onAction(action) } label: {
            Label(title, systemImage: symbol).labelStyle(SectionBarLabelStyle(showsTitle: showsLabels))
        }
        .buttonStyle(SectionBarButtonStyle(height: height - 8))
        .disabled(!enabled)
        .help(help)
    }
}

private struct SectionBarLabelStyle: LabelStyle {
    var showsTitle: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon
            if showsTitle { configuration.title }
        }
    }
}

private struct SectionBarButtonStyle: ButtonStyle {
    var height: CGFloat
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        StyledBody(configuration: configuration, height: height, primary: primary)
    }

    private struct StyledBody: View {
        let configuration: ButtonStyleConfiguration
        let height: CGFloat
        let primary: Bool
        @Environment(\.saudadeStyle) private var style
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused
        @State private var hovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: SaudadeRadius.control, style: .continuous)
            configuration.label
                .font(.system(size: 12, weight: primary ? .semibold : .medium))
                .lineLimit(1)
                .foregroundStyle(primary ? style.onGlow : (isEnabled ? Color.stageInk : .stageInk2.opacity(0.6)))
                .padding(.horizontal, 8)
                .frame(minWidth: height, minHeight: height)
                .background(shape.fill(primary ? style.glow
                                       : .white.opacity(configuration.isPressed ? 0.14 : (hovered ? 0.08 : 0))))
                .contentShape(shape)
                .saudadeFocusRing(isFocused, in: shape, onStage: true)
                .focusEffectDisabled()
                .onHover { hovered = $0 }
        }
    }
}

/// System glass on macOS / iOS 26 and later, the regular material before; `shadow-raised`
/// (a border under Increase Contrast).
struct GlassTile: ViewModifier {
    var cornerRadius: CGFloat = SaudadeRadius.tile

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, iOS 26.0, *) {
            content
                .glassEffect(.regular, in: shape)
                .saudadeShadow(.raised, in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .saudadeShadow(.raised, in: shape)
        }
    }
}
