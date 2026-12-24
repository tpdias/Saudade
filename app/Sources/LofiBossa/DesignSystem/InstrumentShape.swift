import SwiftUI

// Instrument shape cues. Colour is never the only cue: every instrument also has a shape, shown
// beside its name in every track tag, legend and menu (README "Track colours").
//
//     InstrumentShape(.guitar).fill(Color.trackGuitarInk).frame(width: 10, height: 10)
//     TrackShapeCue(track: .guitar)                    // sized and coloured for chrome
//     TrackShapeCue(track: .guitar, onStage: true)     // stage colour

/// The seven cue shapes.
enum InstrumentShapeKind: String, CaseIterable, Sendable {
    case square, triangle, circle, diamond, bar, chevron, ring
}

extension TrackID {
    /// Piano ■, guitar ▲, bass ●, drums ◆, keys ▬, lead ▶ chevron, vibes ○.
    var shapeCue: InstrumentShapeKind {
        switch self {
        case .piano: .square
        case .guitar: .triangle
        case .bass: .circle
        case .drums: .diamond
        case .keys: .bar
        case .lead: .chevron
        case .vibes: .ring
        }
    }

    /// `track-<name>`: the note colour on the stage (3:1 on both stages, every appearance).
    var stageColorToken: SaudadeColorToken {
        switch self {
        case .piano: .trackPiano
        case .guitar: .trackGuitar
        case .bass: .trackBass
        case .drums: .trackDrums
        case .keys: .trackKeys
        case .lead: .trackLead
        case .vibes: .trackVibes
        }
    }

    /// `track-<name>-ink`: the instrument as text or icon in chrome (4.5:1 on canvas and surface).
    var inkColorToken: SaudadeColorToken {
        switch self {
        case .piano: .trackPianoInk
        case .guitar: .trackGuitarInk
        case .bass: .trackBassInk
        case .drums: .trackDrumsInk
        case .keys: .trackKeysInk
        case .lead: .trackLeadInk
        case .vibes: .trackVibesInk
        }
    }

    var stageColor: Color { stageColorToken.color }
    var inkColor: Color { inkColorToken.color }
}

/// A filled cue shape, drawn in its frame (centred, aspect kept). Fill it with the track colour.
struct InstrumentShape: Shape {
    var kind: InstrumentShapeKind

    init(_ kind: InstrumentShapeKind) { self.kind = kind }
    init(_ track: TrackID) { kind = track.shapeCue }

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let r = CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * side, y: r.minY + y * side) }
        var p = Path()
        switch kind {
        case .square:
            p.addRect(r.insetBy(dx: side * 0.1, dy: side * 0.1))
        case .triangle:
            p.addLines([pt(0.5, 0.06), pt(0.97, 0.9), pt(0.03, 0.9)])
            p.closeSubpath()
        case .circle:
            p.addEllipse(in: r.insetBy(dx: side * 0.05, dy: side * 0.05))
        case .diamond:
            p.addLines([pt(0.5, 0), pt(1, 0.5), pt(0.5, 1), pt(0, 0.5)])
            p.closeSubpath()
        case .bar:
            let bar = CGRect(x: r.minX, y: r.midY - side * 0.21, width: side, height: side * 0.42)
            p.addRoundedRect(in: bar, cornerSize: CGSize(width: side * 0.12, height: side * 0.12))
        case .chevron:
            // A notched arrowhead pointing right, so it never reads as the guitar triangle.
            p.addLines([pt(0.12, 0.04), pt(0.96, 0.5), pt(0.12, 0.96), pt(0.4, 0.5)])
            p.closeSubpath()
        case .ring:
            // Outer circle clockwise, inner counter-clockwise: the non-zero fill leaves a hole.
            let c = CGPoint(x: r.midX, y: r.midY)
            p.addArc(center: c, radius: side * 0.46, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
            p.closeSubpath()
            p.addArc(center: c, radius: side * 0.26, startAngle: .zero, endAngle: .degrees(-360), clockwise: true)
            p.closeSubpath()
        }
        return p
    }
}

/// A track's cue shape, coloured: `track-<name>-ink` in chrome or `track-<name>` on a stage that is
/// always dark (iPhone, Radio). `TrackGlyph` passes the Mac and iPad stage's own colour as `tint`.
/// Decorative to VoiceOver; the track name beside it carries the meaning.
struct TrackShapeCue: View {
    var track: TrackID
    var onStage = false
    var size: CGFloat = 9
    var tint: Color? = nil

    var body: some View {
        InstrumentShape(track)
            .fill(tint ?? (onStage ? track.stageColor : track.inkColor))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

#Preview("Shape cues") {
    HStack(spacing: 16) {
        ForEach(TrackID.allCases) { t in
            VStack(spacing: 6) {
                TrackShapeCue(track: t, size: 18)
                Text(t.title).saudadeFont(.caption).foregroundStyle(.ink2)
            }
        }
    }
    .padding()
    .background(.canvas)
}
