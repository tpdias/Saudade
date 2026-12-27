import SwiftUI

/// The floating glass toolbar over a selected section (components/SectionBar):
/// Cut · Copy · Paste · Duplicate · Delete | Loop | **Rewrite**. Labels show when there is room,
/// otherwise icons with tooltips. It sits on the stage, so it follows the window's appearance.
struct SectionBar: View {
    var showsLabels: Bool
    var canPaste: Bool
    /// Why Rewrite is off under the tutorial (nil = it works).
    var writingBlocker: String? = nil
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
            .disabled(writingBlocker != nil)
            .help(writingBlocker ?? L("Rewrite this section with the model"))
            .accessibilityLabel("Rewrite section")
        }
        .padding(4)
        .frame(height: height)
        .modifier(GlassTile())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Section")
    }

    private var divider: some View {
        Rectangle().fill(Color.sgLineStrong).frame(width: 1, height: height * 0.5).padding(.horizontal, 3)
    }

    private func item(_ symbol: String, _ title: LocalizedStringKey, _ action: SectionAction,
                      help: LocalizedStringKey, enabled: Bool = true) -> some View {
        Button { onAction(action) } label: {
            Label(title, systemImage: symbol).labelStyle(SectionBarLabelStyle(showsTitle: showsLabels))
        }
        .buttonStyle(SectionBarButtonStyle(height: height - 8))
        .disabled(!enabled)
        .help(help)
        .accessibilityLabel(Text(title))   // also when only the icon shows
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
                .foregroundStyle(primary ? style.onStageGlow : (isEnabled ? Color.sgInk : .sgInk2.opacity(0.6)))
                .padding(.horizontal, 8)
                .frame(minWidth: height, minHeight: height)
                .background(shape.fill(primary ? style.stageGlow
                                       : Color.sgInk.opacity(configuration.isPressed ? 0.14 : (hovered ? 0.08 : 0))))
                .opacity(primary && !isEnabled ? 0.45 : 1)
                .saudadeHitTarget(shape, width: height)   // the buttons sit side by side
                .saudadeFocusRing(isFocused, in: shape, onStage: true)
                .focusEffectDisabled()
                .onHover { hovered = $0 }
        }
    }
}

/// System glass (solid with Reduce Transparency); `shadow-raised` (a border under Increase
/// Contrast).
struct GlassTile: ViewModifier {
    var cornerRadius: CGFloat = SaudadeRadius.tile

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .saudadeGlass(in: shape)
            .saudadeShadow(.raised, in: shape)
    }
}
