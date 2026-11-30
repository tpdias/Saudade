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
    func saudadeFocusRing<S: InsettableShape>(_ isFocused: Bool, in shape: S, onStage: Bool = false) -> some View {
        overlay {
            if isFocused {
                shape
                    .inset(by: -(SaudadeStroke.focusOffset + SaudadeStroke.focus / 2))
                    .stroke(onStage ? Color.focusStage : .focus, lineWidth: SaudadeStroke.focus)
                    .allowsHitTesting(false)
            }
        }
    }

    /// Draws the Saudade focus ring around a rounded rectangle while `isFocused`.
    func saudadeFocusRing(_ isFocused: Bool, cornerRadius: CGFloat = SaudadeRadius.control, onStage: Bool = false) -> some View {
        saudadeFocusRing(isFocused, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), onStage: onStage)
    }
}
