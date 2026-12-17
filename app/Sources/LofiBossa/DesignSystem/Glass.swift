import SwiftUI

/// The app's glass, with its accessibility fallbacks in one place:
/// - **Reduce Transparency:** a solid fill (`solid`, the surface by default) with a hairline
///   edge, instead of glass that shows what's behind it;
/// - **Increase Contrast:** a firmer edge (`controlStroke`, or `edge` when the glass sits on the
///   dark stage) around either.
struct SaudadeGlass<S: Shape>: ViewModifier {
    let shape: S
    var interactive = false
    /// A tint for the glass (and the solid fill with Reduce Transparency).
    var tint: Color? = nil
    var solid: Color = .surface
    var edge: Color = .controlStroke

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let high = contrast == .increased
        Group {
            if reduceTransparency {
                content
                    .background(solid, in: shape)
                    .overlay { if !high { shape.stroke(edge.opacity(0.6), lineWidth: 1) } }
            } else {
                content.glassEffect(glass, in: shape)
            }
        }
        .overlay { if high { shape.stroke(edge, lineWidth: 1.5) } }
    }

    private var glass: Glass {
        var g = Glass.regular
        if let tint { g = g.tint(tint) }
        return interactive ? g.interactive() : g
    }
}

extension View {
    /// Glass in `shape`, solid with Reduce Transparency and edged with Increase Contrast.
    func saudadeGlass<S: Shape>(in shape: S, interactive: Bool = false, tint: Color? = nil,
                                solid: Color = .surface, edge: Color = .controlStroke) -> some View {
        modifier(SaudadeGlass(shape: shape, interactive: interactive, tint: tint, solid: solid, edge: edge))
    }
}
