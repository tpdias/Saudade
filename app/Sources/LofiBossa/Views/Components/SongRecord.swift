import SwiftUI

/// The song's piano roll wrapped round a small record: one ring per track, piano outermost, the
/// song starting at the top and running clockwise once round. The label in the middle is the
/// play button; while the song plays a white needle sweeps the rings and what is still to come
/// is dimmed. Sits at the bottom right of a cover in the Library (`ProjectCardExtras`).
struct SongRecord: View {
    let snapshot: SongSnapshot
    let duration: Double
    let style: SaudadeStyle
    let isPlaying: Bool
    /// Where the song is, in seconds; read only while it plays.
    var position: @MainActor () -> Double = { 0 }

    /// The record's diameter on a sleeve this wide.
    static func size(onSleeve side: CGFloat) -> CGFloat { min(max(side * 0.42, 60), 104) }
    /// The label's diameter, as a fraction of the record's.
    private static let label: CGFloat = 0.38

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            ZStack {
                RecordRings(snapshot: snapshot, duration: duration, style: style)
                if isPlaying {
                    TimelineView(.animation(minimumInterval: 1 / 15)) { _ in
                        needle(turn: Self.turn(at: position(), of: duration))
                    }
                }
                Circle().fill(style.glow)
                    .overlay {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: d * 0.17, weight: .semibold))
                            .foregroundStyle(style.onGlow)
                    }
                    .frame(width: d * Self.label, height: d * Self.label)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .contentShape(Circle())
    }

    private func needle(turn: Double) -> some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2, c = CGPoint(x: size.width / 2, y: size.height / 2)
            let now = Self.angle(turn)
            var ahead = Path()
            ahead.move(to: c)
            ahead.addArc(center: c, radius: r, startAngle: now, endAngle: Self.angle(1), clockwise: false)
            ahead.closeSubpath()
            ctx.fill(ahead, with: .color(style.stage.opacity(0.55)))
            var line = Path()
            line.move(to: c)
            line.addLine(to: CGPoint(x: c.x + r * 0.97 * cos(now.radians), y: c.y + r * 0.97 * sin(now.radians)))
            ctx.stroke(line, with: .color(.playhead), style: StrokeStyle(lineWidth: SaudadeStroke.playhead, lineCap: .round))
        }
    }

    /// How far round the record a moment of the song is: 0 at the start, 1 at the end.
    static func turn(at seconds: Double, of duration: Double) -> Double {
        duration > 0 ? min(max(seconds / duration, 0), 1) : 0
    }

    /// 0 is at the top; turns run clockwise.
    static func angle(_ turn: Double) -> Angle { .degrees(turn * 360 - 90) }

    /// The ring of track `index` of `count`, as fractions of the record's radius: the first
    /// track is the outermost, all between the label and the edge.
    static func ring(_ index: Int, of count: Int) -> (inner: Double, outer: Double) {
        let edge = 0.94, hub = label + 0.05
        let width = (edge - hub) / Double(max(count, 1))
        let outer = edge - Double(index) * width
        return (outer - width, outer)
    }
}

/// The record and its notes, drawn once.
private struct RecordRings: View {
    let snapshot: SongSnapshot
    let duration: Double
    let style: SaudadeStyle

    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2, c = CGPoint(x: size.width / 2, y: size.height / 2)
            let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            ctx.fill(disc, with: .color(style.stage))
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r + 0.5, y: c.y - r + 0.5, width: r * 2 - 1, height: r * 2 - 1)),
                       with: .color(.stageLineStrong), lineWidth: 1)
            let ids = snapshot.trackIDs
            for (index, id) in ids.enumerated() {
                let ring = SongRecord.ring(index, of: ids.count)
                draw(snapshot.track(id).notes, isDrums: id == .drums, color: id.stageColor,
                     inner: ring.inner * r, outer: ring.outer * r, center: c, in: &ctx)
            }
        }
    }

    private func draw(_ notes: [Note], isDrums: Bool, color: Color, inner: CGFloat, outer: CGFloat, center: CGPoint,
                      in ctx: inout GraphicsContext) {
        guard let low = notes.map(\.pitch).min(), let high = notes.map(\.pitch).max() else { return }
        let gap: CGFloat = 1, line = max((outer - inner - gap) * 0.42, 1)
        let room = max(outer - inner - gap - line, 0)
        for note in notes {
            let height = isDrums ? 1 - Double(NoteLaneView.kitRow(note.pitch)) / 4
                : Double(note.pitch - low) / Double(max(high - low, 11))
            let radius = inner + line / 2 + room * height
            let start = SongRecord.turn(at: note.start, of: duration)
            // Never shorter than a dot.
            let end = max(SongRecord.turn(at: note.start + note.duration, of: duration), start + line / (2 * .pi * radius))
            var arc = Path()
            arc.addArc(center: center, radius: radius, startAngle: SongRecord.angle(start), endAngle: SongRecord.angle(end),
                       clockwise: false)
            let opacity = 0.55 + 0.45 * Double(min(max(note.velocity, 1), 127)) / 127
            ctx.stroke(arc, with: .color(color.opacity(opacity)), lineWidth: line)
        }
    }
}
