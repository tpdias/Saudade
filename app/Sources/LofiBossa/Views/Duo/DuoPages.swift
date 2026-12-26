#if os(iOS)
import SwiftUI

/// Two pages with a gap centred on the iPhone Duo's fold. The gap sits where the system says the
/// fold is (`FoldInfo.frame`) and falls back to the middle, so the same split is used flat and
/// half folded and nothing jumps when the hinge moves. Nothing interactive spans the gap.
///
/// `axis` is the fold's axis: `.vertical` puts the pages side by side, `.horizontal` stacks them.
struct DuoPages<First: View, Second: View>: View {
    var axis: FoldInfo.Axis = .vertical
    @ViewBuilder var first: First
    @ViewBuilder var second: Second
    @Environment(\.foldInfo) private var fold

    var body: some View {
        GeometryReader { geo in
            let split = splitPosition(in: geo)
            let gap = gapLength
            if axis == .vertical {
                HStack(spacing: gap) {
                    first.frame(width: max(split - gap / 2, 0))
                    second.frame(width: max(geo.size.width - split - gap / 2, 0))
                }
                .frame(maxHeight: .infinity)
            } else {
                VStack(spacing: gap) {
                    first.frame(height: max(split - gap / 2, 0))
                    second.frame(height: max(geo.size.height - split - gap / 2, 0))
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// Wider than 24 pt only if the system reports a wider fold.
    private var gapLength: CGFloat {
        guard let frame = fold?.frame else { return LFBPhoneSize.foldGap }
        return max(LFBPhoneSize.foldGap, axis == .vertical ? frame.width : frame.height)
    }

    private func splitPosition(in geo: GeometryProxy) -> CGFloat {
        let length = axis == .vertical ? geo.size.width : geo.size.height
        if let frame = fold?.frame {
            let global = geo.frame(in: .global)
            let mid = axis == .vertical ? frame.midX - global.minX : frame.midY - global.minY
            // Only trust a fold that actually crosses this view (not, say, a narrow window).
            if mid > length * 0.25 && mid < length * 0.75 { return mid }
        }
        return length / 2
    }
}
#endif
