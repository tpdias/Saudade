import Foundation

extension SongSnapshot {
    /// A ready-made song moved to a draft's key, tempo, mix and background sound: what the tutorial
    /// goes on with when the person's own can't be written in time. Major and minor are never
    /// swapped: a song in A minor asked for in F major is moved to D minor, which has F major's notes.
    func fitted(to draft: ProjectDraft) -> SongSnapshot {
        var song = self
        if let from = detectedKey.flatMap(Self.majorRoot), let to = draft.key.flatMap(Self.majorRoot) {
            let up = ((to - from) % 12 + 12) % 12
            let shift = up > 6 ? up - 12 : up
            for t in song.tracks.indices where song.tracks[t].id != .drums {
                for n in song.tracks[t].notes.indices { song.tracks[t].notes[n].pitch += shift }
            }
            song.detectedKey = draft.key
        }
        if let from = tempo, let to = draft.tempo, from > 0, to > 0 {
            let stretch = from / to
            for t in song.tracks.indices {
                for n in song.tracks[t].notes.indices {
                    song.tracks[t].notes[n].start *= stretch
                    song.tracks[t].notes[n].duration *= stretch
                }
            }
            song.beatOffset = song.beatOffset.map { $0 * stretch }
            song.lengthSeconds *= stretch
            song.tempo = to
        }
        if let effects = draft.effects { song.effects = effects }
        song.effects.background = draft.background
        return song
    }

    /// The root of the major key with the same notes.
    private static func majorRoot(_ key: String) -> Int? {
        let parts = key.split(separator: " ")
        guard parts.count == 2, let root = NoteName.letters.firstIndex(of: String(parts[0])) else { return nil }
        return parts[1] == "minor" ? (root + 3) % 12 : root
    }
}

/// The note the tutorial's note step points at, picked from whatever song there is.
enum TutorialNote {
    /// It is heard soon after the song starts.
    static let window: ClosedRange<Double> = 0...15
    /// Long enough to take hold of.
    static let shortest = 0.25

    /// Instruments by how well a changed note is heard in them.
    static func tracks(for style: MusicStyle) -> [TrackID] {
        (style == .lofi ? [.piano, .guitar] : [.guitar, .piano]) + [.lead, .keys, .vibes, .bass]
    }

    /// A note on its own, high enough to stand out, near the start; else the lead's longest note.
    static func pick(in song: SongSnapshot) -> (track: TrackID, note: Note)? {
        let parts = tracks(for: song.style).filter(song.hasTrack).map { (id: $0, notes: song.track($0).notes) }
        for part in parts {
            let alone = part.notes.filter { n in
                window.contains(n.start) && n.duration >= shortest
                    && !part.notes.contains { $0.id != n.id && abs($0.start - n.start) < 0.05 }
            }
            // Not the very first ones: the loop then has some music before it.
            if let note = alone.first(where: { $0.start >= 3 }) ?? alone.first { return (part.id, note) }
        }
        for part in parts {
            let near = part.notes.filter { window.contains($0.start) }
            if let note = (near.isEmpty ? part.notes : near).max(by: { $0.duration < $1.duration }) { return (part.id, note) }
        }
        return nil
    }

    /// Where a note lands so that it stays in the key: the next of the key's notes in the direction
    /// it was moved. `from`: where it was just before.
    static func inKey(_ pitch: Int, from: Int, of classes: Set<Int>) -> Int {
        guard pitch != from, !classes.isEmpty else { return pitch }
        let step = pitch > from ? 1 : -1
        var landed = pitch
        while !classes.contains(((landed % 12) + 12) % 12) { landed += step }
        return (0...127).contains(landed) ? landed : from
    }
}
