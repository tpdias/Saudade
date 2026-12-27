import SwiftUI

/// One instrument's notes as bars (components/NoteLane). Pure drawing, one Canvas per lane.
/// Click anywhere to seek. Time maps to x through `window` (the stage's timeline zoom), the same
/// mapping the ruler uses (`TimelineRuler`); only the notes in view are drawn.
///
/// Pitch maps to rows within the lane (drums: five rows by kit piece). Velocity maps to opacity
/// 0.55–1.0. With `dimsAhead`, notes the playhead hasn't reached yet draw at 62%.
struct NoteLaneView: View {
    let notes: [Note]
    let duration: Double
    var window = TimelineWindow()
    let color: Color
    var ghostNotes: [Note] = []
    var ghostColor: Color = .clear
    var onSeek: (Double) -> Void = { _ in }
    /// Bar and beat lines behind the notes, when the song has a tempo.
    var grid: BeatGrid? = nil
    /// Notes light up while they sound (see `NoteGlowLayer`). Off for thumbnails.
    var glows = false
    var isDrums = false
    /// Whose lane it is, for the order they arrive in.
    var track = TrackID.piano
    /// `size-note`: 6 on the Mac stage, 8 on touch. Thumbnails keep the thinner default.
    var noteThickness: CGFloat = 4
    /// Notes ahead of the playhead draw at 62% while a song plays or is paused partway.
    var dimsAhead = false

    @Environment(\.noteClock) private var clock
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { geo in
            Group {
                if dimsAhead {
                    let state = clock.read()
                    TimelineView(.animation(minimumInterval: 1 / 20, paused: !state.isPlaying)) { _ in
                        canvas(playhead: playheadForDimming())
                    }
                } else {
                    canvas(playhead: nil)
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in
                onSeek(min(max(window.time(atX: tap.location.x, width: geo.size.width, duration: duration), 0), duration))
            })
        }
        .overlay {
            if glows { NoteGlowLayer(notes: notes, color: color, isDrums: isDrums, rect: glowRect) }
        }
        .modifier(NoteRevealMask(track: track))
        .accessibilityLabel("Notes overview")
        .accessibilityHint("Click to move the playhead")
    }

    private func playheadForDimming() -> Double? {
        let state = clock.read()
        return state.isPlaying || state.position > 0.05 ? state.position : nil
    }

    private func canvas(playhead: Double?) -> some View {
        Canvas { ctx, size in
            guard duration > 0 else { return }
            if let grid {
                TimelineRuler.drawLaneGrid(&ctx, size: size, duration: duration, window: window, grid: grid)
            }
            if !ghostNotes.isEmpty {
                draw(ghostNotes, in: &ctx, size: size, color: ghostColor.opacity(0.35), playhead: nil)
            }
            draw(notes, in: &ctx, size: size, color: color, playhead: playhead)
        }
    }

    // MARK: Layout

    private struct Rows {
        var lo: Int
        var span: Double
    }

    private func rows(_ notes: [Note]) -> Rows {
        let lo = notes.map(\.pitch).min() ?? 0
        let hi = notes.map(\.pitch).max() ?? 0
        return Rows(lo: lo, span: Double(max(hi - lo, 11)))
    }

    /// 0 (top) … 1 (bottom).
    private func row(_ n: Note, _ r: Rows) -> Double {
        if isDrums { return Double(Self.kitRow(n.pitch)) / 4 }
        return 1 - Double(n.pitch - r.lo) / r.span
    }

    /// Drums by kit piece, top to bottom: cymbals, hats, toms, snare, kick.
    static func kitRow(_ pitch: Int) -> Int {
        switch pitch {
        case 35, 36: 4
        case 37, 38, 39, 40: 3
        case 42, 44, 46: 1
        case 41, 43, 45, 47, 48, 50: 2
        case 49, 51, 52, 53, 55, 57, 59: 0
        default: pitch < 41 ? 3 : 1
        }
    }

    private func rect(_ n: Note, _ r: Rows, _ size: CGSize) -> CGRect? {
        let x = window.x(for: n.start, width: size.width, duration: duration)
        let w = max(window.width(of: n.duration, width: size.width, duration: duration), isDrums ? noteThickness * 0.75 : 3)
        guard x + w >= 0, x <= size.width else { return nil }
        let pad = max(noteThickness * 1.5, 8)
        let y = pad + CGFloat(row(n, r)) * max(size.height - pad * 2 - noteThickness, 0)
        return CGRect(x: x, y: y, width: w, height: noteThickness)
    }

    /// Where `draw` puts a note, for the glow layer.
    private func glowRect(_ n: Note, _ size: CGSize) -> CGRect? {
        guard duration > 0, !notes.isEmpty else { return nil }
        return rect(n, rows(notes), size)
    }

    private func draw(_ notes: [Note], in ctx: inout GraphicsContext, size: CGSize, color: Color, playhead: Double?) {
        guard !notes.isEmpty else { return }
        let r = rows(notes)
        let radius = min(SaudadeRadius.note, noteThickness / 2)
        for n in notes {
            guard let box = rect(n, r, size) else { continue }
            var opacity = 0.55 + 0.45 * Double(min(max(n.velocity, 1), 127)) / 127
            if let playhead, n.start > playhead { opacity *= 0.62 }
            let bar = Path(roundedRect: box, cornerRadius: radius)
            ctx.fill(bar, with: .color(color.opacity(opacity)))
            if contrast == .increased { ctx.stroke(bar, with: .color(Color.sgInk.opacity(0.3)), lineWidth: 1) }
        }
    }
}
