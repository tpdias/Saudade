import Foundation

// Arrange: the tracks against each other (tidyTrack only ever sees one track). A Swift port of
// `arrange` in training/tidy.py; the golden fixtures check the two match.
//
// The model writes each part without hearing the others well: a pad holds a note through the
// chord change another part just made (a half step apart), a part copies another note for note,
// the lead sits under the chords, a piano goes below the bass, a note lands far outside an
// instrument's range. `arrange` fixes those on the notes just written (`new`), with the song's
// other notes (`context`: locked tracks, the song before an extension, the other tracks of a
// rewrite) heard but never changed. Deterministic, no randomness.

extension Tidy {
    /// Comfortable range per track (MIDI pitch, inclusive); notes outside move by octaves.
    static func range(_ track: TrackID) -> ClosedRange<Int> {
        switch track {
        case .piano: 36...96
        case .guitar: 40...86
        case .bass: 28...55
        case .keys: 40...91
        case .lead: 55...96
        case .vibes: 53...89
        case .drums: 0...127
        }
    }

    /// Which part gives way when two clash: later in this list moves.
    static let arrangePriority: [TrackID] = [.bass, .lead, .piano, .guitar, .keys, .vibes]
    static let chordTracks: Set<TrackID> = [.piano, .guitar, .keys, .vibes]
    static let heardOverlap = 0.08    // notes sounding together at least this long are heard together
    static let minHeld = 0.10         // a held note is cut where a clash starts only if this much is left
    static let copyShare = 0.5        // a track with this share of its notes doubling another is a copy
    static let leadPhraseGap = 0.5

    static func rank(_ track: TrackID) -> Int { arrangePriority.firstIndex(of: track) ?? arrangePriority.count }

    /// Copy of `new` arranged against itself and `context` (heard, never changed): ranges,
    /// copies moved an octave, the lead on top, nothing under the bass, then half-step clashes.
    /// `key` is a set of pitch classes or nil. Drums pass through.
    static func arrange(_ new: [TrackID: [Note]], context: [TrackID: [Note]] = [:], key: Set<Int>? = nil) -> [TrackID: [Note]] {
        let a = Arrangement(new: new, context: context)
        for t in a.newTracks where t != .drums {
            for n in a.new[t] ?? [] { n.intoRange() }
        }
        a.unshiftCopies()
        a.leadOnTop()
        a.bassLowest()
        a.clashes(key: key)
        var out: [TrackID: [Note]] = [:]
        for t in a.newTracks {
            let notes = (a.new[t] ?? []).map(\.note)
            out[t] = t == .drums ? notes : mergeSamePitch(notes)
        }
        return out
    }

    /// A note shared by reference while the passes move it, like the dicts in tidy.py.
    fileprivate final class Slot {
        let track: TrackID
        let isNew: Bool
        var note: Note
        init(_ track: TrackID, _ note: Note, isNew: Bool) { self.track = track; self.note = note; self.isNew = isNew }

        var pitch: Int {
            get { note.pitch }
            set { note.pitch = newValue }
        }
        var start: Double { note.start }
        var end: Double { note.start + note.duration }

        func overlap(_ other: Slot) -> Double { min(end, other.end) - max(start, other.start) }
        func fits(_ p: Int) -> Bool { Tidy.range(track).contains(p) }

        func intoRange() {
            let r = Tidy.range(track)
            while pitch < r.lowerBound, pitch + 12 <= 127 { pitch += 12 }
            while pitch > r.upperBound, pitch - 12 >= 0 { pitch -= 12 }
        }
    }

    fileprivate final class Arrangement {
        let newTracks: [TrackID]
        let new: [TrackID: [Slot]]
        let context: [TrackID: [Slot]]
        /// Every track's notes, the context's before the new ones, tracks in priority order.
        let all: [(TrackID, [Slot])]

        init(new newNotes: [TrackID: [Note]], context contextNotes: [TrackID: [Note]]) {
            func ordered(_ keys: some Sequence<TrackID>) -> [TrackID] {
                PythonMath.sorted(Array(keys).sorted { $0.rawValue < $1.rawValue }) { Tidy.rank($0) < Tidy.rank($1) }
            }
            newTracks = ordered(newNotes.keys)
            var n: [TrackID: [Slot]] = [:]
            for t in newTracks { n[t] = PythonMath.sorted(newNotes[t] ?? [], by: Tidy.byOnset).map { Slot(t, $0, isNew: true) } }
            var c: [TrackID: [Slot]] = [:]
            for (t, ns) in contextNotes { c[t] = PythonMath.sorted(ns, by: Tidy.byOnset).map { Slot(t, $0, isNew: false) } }
            new = n
            context = c
            // Sorted by onset, the context's first among equals (starts never change here).
            all = ordered(Set(newNotes.keys).union(contextNotes.keys)).map { t in
                (t, PythonMath.sorted((c[t] ?? []) + (n[t] ?? [])) { Tidy.byOnset($0.note, $1.note) })
            }
        }

        /// Notes heard together with `slot`, from every track but `skip` (and the drums).
        func sounding(_ slot: Slot, skip: TrackID?) -> [Slot] {
            var out: [Slot] = []
            let end = slot.end
            for (t, slots) in all where t != skip && t != .drums {
                for m in slots {
                    if m.start > end { break }   // sorted by onset: nothing later can overlap
                    if m !== slot && m.overlap(slot) >= Tidy.heardOverlap { out.append(m) }
                }
            }
            return out
        }

        /// A part that mostly doubles another part in unison moves an octave up (or down, or two
        /// octaves, whichever first fits its range and stops the doubling). Parts are visited
        /// lowest priority first, so of two copies the lower-priority one moves.
        func unshiftCopies() {
            struct Onset: Hashable { let pitch: Int; let slot: Int }
            func onset(_ pitch: Int, _ start: Double) -> Onset { Onset(pitch: pitch, slot: Int(PythonMath.round(start / Tidy.group))) }
            for t in newTracks.reversed() where t != .drums && t != .bass {
                let notes = new[t] ?? []
                guard !notes.isEmpty else { continue }
                func doubled(_ step: Int) -> Int {
                    let onsets = Set(all.filter { $0.0 != t && $0.0 != .drums }.flatMap(\.1).map { onset($0.pitch, $0.start) })
                    return notes.filter { onsets.contains(onset($0.pitch + step, $0.start)) }.count
                }
                let limit = Tidy.copyShare * Double(notes.count)
                guard Double(doubled(0)) >= limit else { continue }
                for step in [12, -12, 24, -24] where notes.allSatisfy({ $0.fits($0.pitch + step) }) && Double(doubled(step)) < limit {
                    for n in notes { n.pitch += step }
                    break
                }
            }
        }

        /// Lead phrases sitting mostly under the chords go up an octave, if the lead's range allows.
        func leadOnTop() {
            let lead = PythonMath.sorted(new[.lead] ?? []) { $0.start < $1.start }
            guard !lead.isEmpty else { return }
            let chords = all.filter { Tidy.chordTracks.contains($0.0) }.flatMap(\.1)
            var phrases: [[Slot]] = []
            var lastEnd: Double?
            for n in lead {
                if lastEnd == nil || n.start - lastEnd! >= Tidy.leadPhraseGap { phrases.append([]) }
                phrases[phrases.count - 1].append(n)
                lastEnd = max(lastEnd ?? 0, n.end)
            }
            for phrase in phrases {
                for _ in 0..<2 {
                    var under = 0
                    for n in phrase {
                        let tops = chords.filter { $0.overlap(n) >= Tidy.heardOverlap }.map(\.pitch)
                        if let top = tops.max(), n.pitch < top { under += 1 }
                    }
                    if under * 2 <= phrase.count || !phrase.allSatisfy({ $0.fits($0.pitch + 12) }) { break }
                    for n in phrase { n.pitch += 12 }
                }
            }
        }

        /// Nothing plays under the bass: a new note below a bass note it sounds with goes up an
        /// octave (a new bass note above a fixed lower part goes down), within its range.
        func bassLowest() {
            let bass = all.first { $0.0 == .bass }?.1 ?? []
            for t in newTracks where t != .drums && t != .bass {
                for n in new[t] ?? [] {
                    for _ in 0..<3 {
                        let under = bass.contains { $0.overlap(n) >= Tidy.heardOverlap && $0.pitch > n.pitch }
                        if !under || !n.fits(n.pitch + 12) { break }
                        n.pitch += 12
                    }
                }
            }
            let fixedLow = context.filter { $0.key != .drums && $0.key != .bass }.values.flatMap { $0 }
            for b in new[.bass] ?? [] {
                for _ in 0..<3 {
                    let lower = fixedLow.contains { $0.overlap(b) >= Tidy.heardOverlap && $0.pitch < b.pitch }
                    if !lower || !b.fits(b.pitch - 12) { break }
                    b.pitch -= 12
                }
            }
        }

        /// Two parts a half step (or a minor ninth) apart while both sound. Usually a note still
        /// held when another part has moved on: the held note stops where the other starts. Two
        /// notes starting together: the lower-priority new note moves to the nearest pitch that
        /// clashes with nothing (in the key, when there is one).
        func clashes(key: Set<Int>?) {
            func halfStep(_ a: Int, _ b: Int) -> Bool { [1, 11].contains(abs(a - b) % 12) }
            let order = PythonMath.sorted(all.filter { $0.0 != .drums }.flatMap(\.1)) { a, b in
                (a.start, Tidy.rank(a.track), a.pitch) < (b.start, Tidy.rank(b.track), b.pitch)
            }
            for n in order {
                let clashing = sounding(n, skip: n.track).filter { halfStep($0.pitch, n.pitch) }
                for m in clashing {
                    if !halfStep(m.pitch, n.pitch) || m.overlap(n) < Tidy.heardOverlap { continue }  // already settled
                    let (first, second) = (m.start, Tidy.rank(m.track)) < (n.start, Tidy.rank(n.track)) ? (m, n) : (n, m)
                    if first.isNew, second.start - first.start >= Tidy.minHeld {
                        first.note.duration = second.start - first.start
                        continue
                    }
                    // Starting together (or the held note is fixed): move a new note.
                    var mover: Slot?
                    for x in [n, m] where x.isNew {
                        if let best = mover, (Tidy.rank(x.track), x.start) <= (Tidy.rank(best.track), best.start) { continue }
                        mover = x
                    }
                    guard let mover else { continue }
                    for d in [-1, 1, -2, 2] {
                        let p = mover.pitch + d
                        if let key, !key.contains(PythonMath.mod(p, 12)) { continue }
                        if !mover.fits(p) { continue }
                        if sounding(mover, skip: mover.track).contains(where: { halfStep($0.pitch, p) }) { continue }
                        mover.pitch = p
                        break
                    }
                }
            }
        }
    }
}
