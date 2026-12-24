import SwiftUI

/// What both piano rolls draw behind the notes: bar and beat lines.
enum RollGuides {
    /// The snap menus' beat choices; tagged "b:<beats>" (`NoteSnap.init(choice:grid:)`).
    static let beatSnapOptions: [(beats: Double, label: String)] =
        [(0.25, "1/16"), (0.5, "1/8"), (1, L("Beat")), (4, L("Bar"))]

    // MARK: Bar and beat lines

    enum Weight { case bar, beat, fine }
    struct Line: Equatable {
        var time: Double
        var weight: Weight
    }

    /// Lines of one kind are at least this far apart; closer ones are left out.
    static let minSpacing = 14.0

    /// The lines between two times, counted from the song's first beat: bars (every second or
    /// fourth one when far out), beats once there is room, then eighths and sixteenths. nil when
    /// the song has no beat to count from: the roll keeps its time grid.
    static func lines(grid: BeatGrid?, from: Double, to: Double, pointsPerSecond: Double) -> [Line]? {
        guard let grid, grid.isUsable, pointsPerSecond > 0 else { return nil }
        let beatWidth = grid.beat * pointsPerSecond
        let showsBeats = beatWidth >= minSpacing
        let split = beatWidth / 4 >= minSpacing ? 4 : beatWidth / 2 >= minSpacing ? 2 : 1
        var bars = 1
        while Double(bars) * grid.bar * pointsPerSecond < minSpacing, bars < 1024 { bars *= 2 }
        let step = showsBeats ? grid.beat / Double(split) : grid.bar * Double(bars)
        let perBar = split * grid.beatsPerBar

        let start = max(from, 0)
        var out: [Line] = []
        var i = Int(((start - grid.offset) / step - 1e-6).rounded(.up))
        while true {
            let t = grid.offset + Double(i) * step
            guard t <= to else { return out }
            out.append(Line(time: t, weight: !showsBeats || i % perBar == 0 ? .bar : i % split == 0 ? .beat : .fine))
            i += 1
        }
    }
}
