import SwiftUI

/// The part of the song Talk just changed, shown on its lanes for a while.
struct TalkMark: Equatable {
    var tracks: Set<TrackID>
    var range: ClosedRange<Double>
    /// "Softer".
    var text: String
}

/// A frame over the changed part of a lane, with what happened to it. It draws from `x`, `width` points wide.
struct TalkMarkFrame: View {
    let text: String
    let color: Color
    /// What the lane is drawn on: the words are cut out of the tag in it.
    let ground: Color
    let x: CGFloat
    let width: CGFloat
    let laneWidth: CGFloat

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: SaudadeRadius.control, style: .continuous) }

    var body: some View {
        shape.fill(color.opacity(0.16))
            .overlay { shape.strokeBorder(color, lineWidth: 2) }
            // A short part near the end: the words run back into the lane instead of out of it.
            .overlay(alignment: x + width / 2 > laneWidth / 2 ? .topTrailing : .topLeading) {
                Text(text)
                    .saudadeFont(.caption)
                    .foregroundStyle(ground)
                    .fixedSize()
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(color, in: .rect(cornerRadius: 4))
                    .padding(4)
            }
            .frame(width: max(width, 6))
            .offset(x: x)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .transition(.opacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)   // Talk says it
    }
}
