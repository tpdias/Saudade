import SwiftUI

/// The part of a control that answers a click or a finger: what is drawn, or, where that is
/// smaller than `minimum`, a rectangle that size around its middle.
struct SaudadeHitShape<S: Shape>: Shape {
    var drawn: S
    var minimum: CGSize

    func path(in rect: CGRect) -> Path {
        let dx = max(minimum.width - rect.width, 0) / 2, dy = max(minimum.height - rect.height, 0) / 2
        return dx == 0 && dy == 0 ? drawn.path(in: rect) : Path(rect.insetBy(dx: -dx, dy: -dy))
    }
}

extension View {
    /// At least 44 × 44 pt to hit on iPhone and iPad, without drawing or laying out any bigger;
    /// on the Mac, just `shape`. Leave room between neighbours, or pass a smaller `width`.
    func saudadeHitTarget<S: Shape>(_ shape: S = Rectangle(), width: CGFloat = SaudadeSize.Touch.hit) -> some View {
        contentShape(SaudadeHitShape(drawn: shape, minimum: SaudadePlatform.current.isTouch
            ? CGSize(width: width, height: SaudadeSize.Touch.hit) : .zero))
    }
}
