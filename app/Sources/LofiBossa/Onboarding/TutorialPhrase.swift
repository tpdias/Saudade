import Foundation

/// The four bars the tutorial's sound pad plays, in the key and tempo of the song being written
/// meanwhile: the instrument that leads the style, so what is heard is what the song will have.
/// Written here, not by the model.
enum TutorialPhrase {
    static func track(for style: MusicStyle) -> TrackID { style == .lofi ? .piano : .guitar }

    /// The song it is played as, with the mix of the song to come. The place's own sound is already
    /// playing under it.
    static func song(from draft: ProjectDraft) -> SongSnapshot {
        let bpm = draft.tempo ?? 76, id = track(for: draft.style)
        var song = SongSnapshot.empty(style: draft.style, length: 16 * 60 / bpm, tracks: [id])
        song.tempo = bpm
        song.beatOffset = 0
        song.detectedKey = draft.key
        if let effects = draft.effects { song.effects = effects }
        song.effects.background = BackgroundSound()
        song.tracks[0].notes = notes(key: draft.key, bpm: bpm, style: draft.style)
        return song
    }

    /// The note to move in it: the highest one on its own in the second bar.
    static func pick(in song: SongSnapshot) -> (track: TrackID, note: Note)? {
        guard let bar = song.beatGrid?.bar else { return nil }
        let track = track(for: song.style), notes = song.track(track).notes
        let alone = notes.filter { n in !notes.contains { $0.id != n.id && abs($0.start - n.start) < 0.05 } }
        return alone.filter { $0.start >= bar && $0.start < 2 * bar }.max { $0.pitch < $1.pitch }.map { (track, $0) }
    }

    static func notes(key: String?, bpm: Double, style: MusicStyle) -> [Note] {
        let (root, isMinor) = CelebrationChime.parse(key)
        // Seventh chords that go round, all of them inside the key.
        let chords = isMinor ? [[0, 3, 7, 10], [8, 12, 15, 19], [3, 7, 10, 14], [10, 14, 17, 20]]
                             : [[0, 4, 7, 11], [9, 12, 16, 19], [2, 5, 9, 12], [7, 11, 14, 17]]
        let beat = 60 / bpm
        var notes: [Note] = []
        func add(_ pitch: Int, at beats: Double, for length: Double, _ velocity: Int, late: Double = 0) {
            notes.append(Note(pitch: pitch, start: beats * beat + late, duration: length * beat - late, velocity: velocity))
        }
        for (bar, chord) in chords.enumerated() {
            let at = Double(bar) * 4
            // Near the middle of the keyboard, so the hand hardly moves between chords.
            let voices = chord.map { fold($0 + root, into: 55) }.sorted(), low = fold(chord[0] + root, into: 40)
            func strum(_ beats: Double, _ length: Double, _ velocity: Int) {
                for (i, pitch) in voices.enumerated() { add(pitch, at: at + beats, for: length, velocity - i * 2, late: Double(i) * 0.018) }
            }
            switch style {
            case .lofi:
                add(low, at: at, for: 2.2, 70)
                strum(0, 1.8, 62)
                strum(2.5, 1.3, 50)
                add(voices[3] + 12, at: at + 1.5, for: 0.9, 66)
                add(voices[bar.isMultiple(of: 2) ? 2 : 1] + 12, at: at + 3, for: 0.9, 60)
            case .bossa:
                add(low, at: at, for: 1.4, 72)
                add(low + 7, at: at + 2, for: 1.4, 64)
                for beats in bar.isMultiple(of: 2) ? [0.0, 1, 2.5] : [0.5, 1.5, 3] { strum(beats, 0.6, 62) }
                add(voices[bar.isMultiple(of: 2) ? 3 : 2] + 12, at: at + (bar.isMultiple(of: 2) ? 1.75 : 2.25), for: 1.2, 68)
            }
        }
        return NoteEditing.sorted(notes)
    }

    /// The note an octave or more away that lies in the twelve from `lowest`.
    private static func fold(_ pitch: Int, into lowest: Int) -> Int { lowest + (((pitch - lowest) % 12) + 12) % 12 }
}
