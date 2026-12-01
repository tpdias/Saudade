import SwiftUI

/// How writing looks (components/GenerationProgress): a write head, a 2 pt glow line with a
/// 12 pt halo, moving left to right across a lane while the generator writes it.
///
/// The generator doesn't stream notes or report progress, so the head follows an estimate from
/// the elapsed time that eases towards the end and never claims to be finished. While the
/// generator is starting it waits at the left edge and pulses. Reduce Motion: no pulse and no
/// halo animation, and the head moves in steps.
struct WriteHead: View {
    /// When writing began; nil while the generator is still starting.
    var startedAt: Date?
    /// Roughly how long this kind of write takes, in seconds.
    var expected: Double = 40
    /// The stretch of the lane being written, as fractions of its width.
    var span: ClosedRange<CGFloat> = 0...1

    @Environment(\.saudadeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(reduceMotion ? .periodic(from: .now, by: 2) : .animation(minimumInterval: 1 / 30)) { tl in
            GeometryReader { geo in
                let p = startedAt.map { WriteHead.estimate(elapsed: tl.date.timeIntervalSince($0), expected: expected) } ?? 0
                let x = geo.size.width * (span.lowerBound + (span.upperBound - span.lowerBound) * CGFloat(p))
                let pulse = startedAt == nil && !reduceMotion
                    ? 0.45 + 0.55 * (sin(tl.date.timeIntervalSinceReferenceDate * 2 * .pi / SaudadeMotion.writePulse) + 1) / 2
                    : 1
                ZStack(alignment: .leading) {
                    Rectangle().fill(style.glow.opacity(0.35 * pulse)).frame(width: 12).blur(radius: 6)
                        .offset(x: x - 6)
                    Rectangle().fill(style.glow.opacity(pulse)).frame(width: SaudadeStroke.playhead)
                        .offset(x: x - 1)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 0 → 1 easing out over `expected` seconds, capped short of the end.
    static func estimate(elapsed: Double, expected: Double) -> Double {
        min(1 - exp(-max(elapsed, 0) / max(expected / 2.2, 0.1)), 0.96)
    }
}

/// The tag column's progress while its track is written: a 6 pt bar in the track colour, or
/// "Kept" for a locked track that Generate leaves alone.
struct TagWriteProgress: View {
    let track: TrackID
    var startedAt: Date?
    var expected: Double = 40
    var isKept = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if isKept {
            Text("Kept").saudadeFont(.readout).foregroundStyle(Color.stageInk2)
        } else {
            TimelineView(.periodic(from: .now, by: reduceMotion ? 2 : 0.25)) { tl in
                let p = startedAt.map { WriteHead.estimate(elapsed: tl.date.timeIntervalSince($0), expected: expected) } ?? 0
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.stageLine)
                        Capsule().fill(track.stageColor).frame(width: max(geo.size.width * CGFloat(p), 6))
                    }
                }
                .frame(height: 6)
                .accessibilityElement()
                .accessibilityLabel("Writing \(track.title)")
            }
        }
    }
}
