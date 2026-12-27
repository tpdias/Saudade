import Foundation

/// A copied stretch of one track: its length and the notes inside it, with start times
/// relative to the start of the stretch, so it can be pasted anywhere.
struct SectionClip: Equatable {
    var length: Double
    var notes: [Note]
    /// The track it came from (a clip may be pasted onto a different track).
    var source: TrackID?
}

/// Section operations on a track's notes: pure functions, no UI and no audio, so the rules
/// are in one place and testable.
///
/// Rules, all following from "a section is a stretch of time on one track":
/// - A range is half-open, `[lowerBound, upperBound)`. A note belongs to the section it
///   *starts* in, so a note starting exactly at the end belongs to the next section.
/// - Clearing a range (cut, delete, or being pasted over) also shortens a note that starts
///   before the range and rings into it, so the cleared stretch really is silent.
/// - Pasting overwrites the destination: whatever was in that stretch is replaced, not mixed.
/// - Nothing may start at or after the end of the song, and notes are clipped at it.
/// - Pasted notes are new notes (fresh ids) so selections and edits never see two notes
///   sharing an id.
enum NoteEditing {
    /// Smallest note that survives being truncated; anything shorter is dropped.
    static let minimumDuration = 0.02

    static func notes(_ notes: [Note], in range: ClosedRange<Double>) -> [Note] {
        notes.filter { $0.start >= range.lowerBound && $0.start < range.upperBound }
    }

    /// The notes with the range cleared (see the rules above).
    static func removing(_ notes: [Note], range: ClosedRange<Double>) -> [Note] {
        var result: [Note] = []
        for var note in notes {
            if note.start >= range.lowerBound && note.start < range.upperBound { continue }
            if note.start < range.lowerBound, note.start + note.duration > range.lowerBound {
                note.duration = range.lowerBound - note.start
                if note.duration < minimumDuration { continue }
            }
            result.append(note)
        }
        return result
    }

    /// The notes that start in the range, played louder or softer. Soft ones stay audible.
    static func scaling(_ notes: [Note], range: ClosedRange<Double>, by factor: Double) -> [Note] {
        notes.map { note in
            guard note.start >= range.lowerBound, note.start < range.upperBound else { return note }
            var n = note
            n.velocity = min(max(Int((Double(note.velocity) * factor).rounded()), min(note.velocity, 10)), 127)
            return n
        }
    }

    static func copy(_ notes: [Note], range: ClosedRange<Double>) -> SectionClip {
        let length = range.upperBound - range.lowerBound
        let inside: [Note] = Self.notes(notes, in: range).map { note in
            var n = note
            n.start = note.start - range.lowerBound
            n.duration = min(note.duration, length - n.start)   // stay inside the section
            return n
        }
        return SectionClip(length: length, notes: inside.filter { $0.duration >= minimumDuration }, source: nil)
    }

    /// Replaces the stretch `[at, at + clip.length)` with the clip's notes.
    static func pasting(_ clip: SectionClip, into notes: [Note], at: Double, songLength: Double) -> [Note] {
        let start = max(at, 0)
        guard start < songLength else { return notes }
        let end = min(start + clip.length, songLength)
        var result = removing(notes, range: start...end)
        for var note in clip.notes {
            note.id = UUID()
            note.start += start
            guard note.start < end else { continue }
            note.duration = min(note.duration, end - note.start)
            if note.duration >= minimumDuration { result.append(note) }
        }
        return sorted(result)
    }

    /// A copy of the section placed right after it.
    static func duplicating(_ notes: [Note], range: ClosedRange<Double>, songLength: Double) -> [Note] {
        pasting(copy(notes, range: range), into: notes, at: range.upperBound, songLength: songLength)
    }

    /// Moves the section by `offset` seconds, overwriting what's at the destination and leaving
    /// the old place empty. The move is limited so the section stays inside the song; the range
    /// it ended up in is returned so a selection can follow it.
    static func moving(_ notes: [Note], range: ClosedRange<Double>, by offset: Double, songLength: Double)
        -> (notes: [Note], range: ClosedRange<Double>) {
        let length = range.upperBound - range.lowerBound
        let newStart = min(max(range.lowerBound + offset, 0), max(songLength - length, 0))
        let clip = copy(notes, range: range)
        let vacated = removing(notes, range: range)
        let moved = pasting(clip, into: vacated, at: newStart, songLength: songLength)
        return (moved, newStart...(newStart + length))
    }

    static func sorted(_ notes: [Note]) -> [Note] {
        notes.sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) }
    }
}

// MARK: - Piano-roll edits: drawing, moving and stretching

/// The piano roll's snap points: `step` seconds apart (0 = off), counted from `origin` (the
/// song's first beat when snapping to beats).
struct NoteSnap: Equatable {
    var step: Double
    var origin = 0.0

    /// `t` moved to the nearest snap point, never before 0:00.
    func nearest(_ t: Double) -> Double {
        guard step > 0 else { return max(t, 0) }
        return max(origin + ((t - origin) / step).rounded() * step, 0)
    }

    /// The snap points on either side of `t`: the cell a click lands in. The first cell starts at
    /// 0:00 even when the first beat comes later.
    func cell(at t: Double) -> ClosedRange<Double> {
        guard step > 0 else { return max(t, 0)...max(t, 0) }
        let index = ((t - origin) / step + 1e-6).rounded(.down)
        let start = max(origin + index * step, 0)
        return start...max(origin + (index + 1) * step, start)
    }
}

extension NoteSnap {
    /// The snap menus' choice, in both rolls: "s:<seconds>" ("s:0" = off) or "b:<beats>", which
    /// counts from the song's first beat (a quarter of a second in a song without a beat).
    init(choice: String, grid: BeatGrid?) {
        let value = Double(choice.dropFirst(2)) ?? 0
        guard choice.hasPrefix("b:") else { self.init(step: value); return }
        if let grid, grid.isUsable { self.init(step: grid.beat * value, origin: grid.offset) } else { self.init(step: 0.25) }
    }
}

extension BeatGrid {
    /// Whether lines and snap points can be counted from it.
    var isUsable: Bool { bpm.isFinite && bpm > 0 && offset.isFinite && beatsPerBar > 0 }
}

/// Both rolls edit through these. A drag always works from the notes as they were when it began
/// (`originals`), so the whole distance is applied once rather than piling up on every step.
extension NoteEditing {
    /// The shortest note drawing or stretching makes.
    static let shortestDrawn = 0.05

    /// A new note filling the snap cell at `time`; with snap off it starts right there and is
    /// `freeLength` long.
    static func newNote(at time: Double, pitch: Int, snap: NoteSnap, songLength: Double,
                        freeLength: Double = 0.25) -> Note {
        let cell = snap.cell(at: min(max(time, 0), max(songLength - shortestDrawn, 0)))
        let length = snap.step > 0 ? cell.upperBound - cell.lowerBound : freeLength
        let room = songLength - cell.lowerBound
        return Note(pitch: pitch, start: cell.lowerBound, duration: max(min(length, room), shortestDrawn), velocity: 90)
    }

    /// Moves the notes in `originals` together. The shared distance is limited where the first of
    /// them reaches an edge (0:00, the song's end, the lowest or highest key), so a chord keeps
    /// its intervals and a phrase its rhythm.
    static func shifting(_ notes: [Note], from originals: [Note.ID: Note], by seconds: Double, semitones: Int,
                         songLength: Double) -> [Note] {
        let group = originals.values
        guard let first = group.map(\.start).min(), let end = group.map({ $0.start + $0.duration }).max(),
              let lowest = group.map(\.pitch).min(), let highest = group.map(\.pitch).max() else { return notes }
        let dt = min(max(seconds, min(-first, 0)), max(songLength - end, 0))
        let dp = min(max(semitones, min(lowestPitch - lowest, 0)), max(highestPitch - highest, 0))
        return notes.map { n in
            guard let original = originals[n.id] else { return n }
            var m = n
            m.start = original.start + dt
            m.pitch = original.pitch + dp
            return m
        }
    }

    /// Drags the notes in `originals` by `seconds`, with the start of the one held (`anchor`) on
    /// a snap point.
    static func dragging(_ notes: [Note], from originals: [Note.ID: Note], anchor: Note.ID, by seconds: Double,
                         semitones: Int, snap: NoteSnap, songLength: Double) -> [Note] {
        guard let held = originals[anchor] else { return notes }
        return shifting(notes, from: originals, by: snap.nearest(held.start + seconds) - held.start,
                        semitones: semitones, songLength: songLength)
    }

    /// Stretches the notes in `originals` by `seconds`: the end of each goes to a snap point after
    /// its start, or to the end of the song.
    static func stretching(_ notes: [Note], from originals: [Note.ID: Note], by seconds: Double, snap: NoteSnap,
                           songLength: Double) -> [Note] {
        notes.map { n in
            guard let original = originals[n.id] else { return n }
            var m = n
            m.duration = original.duration
            guard seconds != 0 else { return m }
            var end = snap.nearest(original.start + original.duration + seconds)
            if end < original.start + shortestDrawn {
                end = original.start + shortestDrawn
                if snap.step > 0 { end = snap.cell(at: end).upperBound }
            }
            m.duration = max(min(end, songLength) - original.start, shortestDrawn)
            return m
        }
    }
}

// MARK: - Copy, paste and duplicate in the piano rolls (keyboard and touch)

/// Notes are added to what is there, not written over it (that is what sections do). A copy that
/// would ring past the end of the song is trimmed to it; one that would start there is dropped.
extension NoteEditing {
    /// The chosen notes with the first one starting at 0, ready to paste anywhere.
    static func clip(of chosen: [Note]) -> [Note] {
        guard let first = chosen.map(\.start).min() else { return [] }
        return chosen.map { var n = $0; n.start -= first; return n }
    }

    /// Whether pasting at `time` would add anything.
    static func canPaste(_ clip: [Note], at time: Double, songLength: Double) -> Bool {
        !clip.isEmpty && time < songLength
    }

    /// New notes for a clip put at `time`.
    static func copies(of clip: [Note], at time: Double, songLength: Double) -> [Note] {
        clip.compactMap { n in
            var c = n
            c.id = UUID()
            c.start += time
            guard c.start < songLength else { return nil }
            c.duration = min(c.duration, songLength - c.start)
            return c
        }
    }

    /// New notes right after the chosen ones: as far along as they are long, at least `step`.
    static func duplicates(of chosen: [Note], step: Double, songLength: Double) -> [Note] {
        guard let first = chosen.map(\.start).min(), let last = chosen.map({ $0.start + $0.duration }).max() else { return [] }
        return copies(of: chosen, at: max(last - first, step), songLength: songLength)
    }
}

// MARK: - Single-note edits and spoken descriptions (VoiceOver rotor and custom actions)

extension NoteEditing {
    static let lowestPitch = 21, highestPitch = 108      // A0...C8, the range of the piano roll

    /// The note with `id` moved by `semitones`, kept inside the piano's range.
    static func transposing(_ notes: [Note], id: Note.ID, by semitones: Int) -> [Note] {
        notes.map { n in
            guard n.id == id else { return n }
            var m = n
            m.pitch = min(max(n.pitch + semitones, lowestPitch), highestPitch)
            return m
        }
    }

    /// The note with `id` made longer or shorter by `delta` seconds: never shorter than
    /// `minimumDuration`, never past the end of the song.
    static func resizing(_ notes: [Note], id: Note.ID, by delta: Double, songLength: Double) -> [Note] {
        notes.map { n in
            guard n.id == id else { return n }
            var m = n
            let room = max(songLength - n.start, minimumDuration)
            m.duration = min(max(n.duration + delta, max(minimumDuration, 0.05)), room)
            return m
        }
    }

    static func removing(_ notes: [Note], id: Note.ID) -> [Note] { notes.filter { $0.id != id } }
}

/// How a note is read out: "E4, bar 3 beat 2, eighth note, medium loud".
enum NoteDescription {
    private static let names = ["C", "C sharp", "D", "D sharp", "E", "F", "F sharp", "G", "G sharp", "A", "A sharp", "B"]

    /// "E4", "F sharp 3": spoken names, since VoiceOver reads "F#" as "F number".
    static func pitchName(_ pitch: Int) -> String { "\(names[((pitch % 12) + 12) % 12]) \(pitch / 12 - 1)" }

    static func loudness(_ velocity: Int) -> String {
        switch velocity {
        case ..<40: return "very soft"
        case ..<70: return "soft"
        case ..<95: return "medium loud"
        case ..<115: return "loud"
        default: return "very loud"
        }
    }

    /// "bar 3 beat 2" with a tempo; a time in seconds without one.
    static func position(_ start: Double, grid: BeatGrid?) -> String {
        guard let grid, grid.beat > 0 else { return "at \(formatTimecode(start))" }
        let beats = max((start - grid.offset) / grid.beat, 0) + 0.001
        let bar = Int(beats) / grid.beatsPerBar + 1
        let beat = Int(beats) % grid.beatsPerBar + 1
        return "bar \(bar) beat \(beat)"
    }

    /// The nearest plain note value ("eighth note") with a tempo; seconds without one.
    static func length(_ duration: Double, grid: BeatGrid?) -> String {
        guard let grid, grid.beat > 0 else { return String(format: "%.1f seconds", duration) }
        let beats = duration / grid.beat
        let values: [(Double, String)] = [(0.25, "sixteenth note"), (0.5, "eighth note"), (1, "quarter note"),
                                          (2, "half note"), (4, "whole note")]
        if let match = values.first(where: { abs($0.0 - beats) / $0.0 < 0.2 }) { return match.1 }
        return beats < 0.25 ? "very short" : String(format: "%.1f beats", beats)
    }

    static func text(_ note: Note, grid: BeatGrid?) -> String {
        "\(pitchName(note.pitch)), \(position(note.start, grid: grid)), \(length(note.duration, grid: grid)), \(loudness(note.velocity))"
    }
}
