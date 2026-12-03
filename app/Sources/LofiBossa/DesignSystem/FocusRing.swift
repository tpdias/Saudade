import SwiftUI

// Keyboard focus for custom views (lanes, tiles, cards, knobs): a 3 pt solid ring 2 pt outside
// the control, `focus` in chrome and `focus-stage` on the stage and the dark bands. Where a system
// control draws its own ring on the Mac, keep the system ring instead.
//
//     @FocusState private var focused: Bool
//     tile
//         .focusable()
//         .focused($focused)
//         .focusEffectDisabled()
//         .saudadeFocusRing(focused, cornerRadius: SaudadeRadius.tile)

extension View {
    /// Draws the Saudade focus ring around `shape` while `isFocused`.
    ///
    /// Inside a focusable container that has focus itself (`saudadeFocusContainer`), no ring is
    /// drawn: a control there reads the container's focus as its own (`isFocused` is the nearest
    /// focusable ancestor's when the control itself can't take focus, as when keyboard
    /// navigation is off), so every control in it would light up at once.
    func saudadeFocusRing<S: InsettableShape>(_ isFocused: Bool, in shape: S, onStage: Bool = false) -> some View {
        modifier(SaudadeFocusRing(isFocused: isFocused, shape: shape, onStage: onStage))
    }

    /// Marks this view's contents as inside a focusable container (put it right before
    /// `.focusable()`), so the controls in it don't draw rings while the container has focus.
    func saudadeFocusContainer(_ isFocused: Bool) -> some View {
        environment(\.saudadeFocusContainerHasFocus, isFocused)
    }

    /// Draws the Saudade focus ring around a rounded rectangle while `isFocused`.
    func saudadeFocusRing(_ isFocused: Bool, cornerRadius: CGFloat = SaudadeRadius.control, onStage: Bool = false) -> some View {
        saudadeFocusRing(isFocused, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), onStage: onStage)
    }
}

private struct SaudadeFocusRing<S: InsettableShape>: ViewModifier {
    let isFocused: Bool
    let shape: S
    let onStage: Bool
    @Environment(\.saudadeFocusContainerHasFocus) private var containerHasFocus

    func body(content: Content) -> some View {
        content.overlay {
            if isFocused && !containerHasFocus {
                shape
                    .inset(by: -(SaudadeStroke.focusOffset + SaudadeStroke.focus / 2))
                    .stroke(onStage ? Color.focusStage : .focus, lineWidth: SaudadeStroke.focus)
                    .allowsHitTesting(false)
            }
        }
    }
}

extension EnvironmentValues {
    /// True inside a focusable container (`saudadeFocusContainer`) while it has focus itself.
    @Entry var saudadeFocusContainerHasFocus = false
}
