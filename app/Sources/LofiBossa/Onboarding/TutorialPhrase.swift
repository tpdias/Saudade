import Foundation

/// The four bars the tutorial plays from the first choice until the song: in the key and tempo of
/// the song to come, with more notes the livelier it is, on the instrument that leads the style. A
/// bass and brushes join once the song is being written. Written here, not by the model.
enum TutorialPhrase {
    static func track(for style: MusicStyle) -> TrackID { style == .lofi ? .piano : .guitar }

    /// The song it is played as, with the mix of the song to come. The place's own sound is already
    /// playing under it.
    static func song(from draft: ProjectDraft) -> SongSnapshot {
        let bpm = draft.tempo ?? 76, id = track(for: draft.style)
        var song = SongSnapshot.empty(style: draft.style, length: Double(rounds) * 16 * 60 / bpm, tracks: [id, .bass, .drums])
        song.tempo = bpm
        song.beatOffset = 0
        song.detectedKey = draft.key
        if let effects = draft.effects { song.effects = effects }
        song.effects.background = BackgroundSound()
        for i in song.tracks.indices {
            switch song.tracks[i].id {
            case .bass: song.tracks[i].notes = bass(key: draft.key, bpm: bpm, style: draft.style)
            case .drums: song.tracks[i].notes = brushes(bpm: bpm, style: draft.style)
            default: song.tracks[i].notes = notes(key: draft.key, bpm: bpm, style: draft.style, pace: Pace(busyness: draft.busyness))
            }
            let round = song.tracks[i].notes
            song.tracks[i].notes = (0..<rounds).flatMap { n in
                round.map { Note(pitch: $0.pitch, start: $0.start + Double(n) * 16 * 60 / bpm, duration: $0.duration, velocity: $0.velocity) }
            }
        }
        return song
    }

    /// It is written out this many times, over a minute and a half of it: going back to the start is
    /// never quite on the beat.
    static let rounds = 8

    /// How many notes it has.
    enum Pace: Equatable {
        case sparse, medium, busy
        init(busyness: Double) { self = busyness < 0.28 ? .sparse : busyness < 0.46 ? .medium : .busy }
    }

    /// Seventh chords that go round, all of them inside the key.
    private static func chords(isMinor: Bool) -> [[Int]] {
        isMinor ? [[0, 3, 7, 10], [8, 12, 15, 19], [3, 7, 10, 14], [10, 14, 17, 20]]
                : [[0, 4, 7, 11], [9, 12, 16, 19], [2, 5, 9, 12], [7, 11, 14, 17]]
    }

    static func bass(key: String?, bpm: Double, style: MusicStyle) -> [Note] {
        let (root, isMinor) = CelebrationChime.parse(key), beat = 60 / bpm
        return chords(isMinor: isMinor).enumerated().flatMap { bar, chord in
            let low = fold(chord[0] + root, into: 28)
            let plays: [(at: Double, length: Double, up: Int)] = style == .lofi ? [(0, 1.8, 0), (2.5, 1.2, 0)]
                                                                               : [(0, 1.3, 0), (1.5, 0.4, 7), (2, 1.3, 7), (3.5, 0.4, 0)]
            return plays.map { Note(pitch: low + $0.up, start: (Double(bar) * 4 + $0.at) * beat, duration: $0.length * beat, velocity: 74) }
        }
    }

    /// No kick: the mix would dip at each one, also before the brushes are heard.
    static func brushes(bpm: Double, style: MusicStyle) -> [Note] {
        let beat = 60 / bpm
        return (0..<4).flatMap { bar in
            let hats = (0..<8).map { (at: Double($0) / 2, pitch: 42, velocity: $0.isMultiple(of: 2) ? 46 : 34) }
            let taps = style == .lofi ? [(at: 1.0, pitch: 38, velocity: 48), (at: 3.0, pitch: 38, velocity: 52)]
                : (bar.isMultiple(of: 2) ? [0.0, 1.5, 3] : [1, 2.5]).map { (at: $0, pitch: 37, velocity: 50) }
            return (hats + taps).map { Note(pitch: $0.pitch, start: (Double(bar * 4) + $0.at) * beat, duration: 0.2 * beat, velocity: $0.velocity) }
        }.sorted { $0.start < $1.start }
    }

    /// What leads from the phrase into the song: the last beat's sixteenths, rising.
    static func fill(style: MusicStyle) -> [(beats: Double, pitch: Int, velocity: Int)] {
        (0..<4).map { (Double($0) / 4, style == .lofi ? 38 : 37, 44 + 9 * $0) }
    }

    /// The note to move in it: the highest one on its own in the second bar.
    static func pick(in song: SongSnapshot) -> (track: TrackID, note: Note)? {
        guard let bar = song.beatGrid?.bar else { return nil }
        let track = track(for: song.style), notes = song.track(track).notes
        let alone = notes.filter { n in !notes.contains { $0.id != n.id && abs($0.start - n.start) < 0.05 } }
        return alone.filter { $0.start >= bar && $0.start < 2 * bar }.max { $0.pitch < $1.pitch }.map { (track, $0) }
    }

    static func notes(key: String?, bpm: Double, style: MusicStyle, pace: Pace = .medium) -> [Note] {
        let (root, isMinor) = CelebrationChime.parse(key)
        let beat = 60 / bpm
        var notes: [Note] = []
        func add(_ pitch: Int, at beats: Double, for length: Double, _ velocity: Int, late: Double = 0) {
            notes.append(Note(pitch: pitch, start: beats * beat + late, duration: length * beat - late, velocity: velocity))
        }
        for (bar, chord) in chords(isMinor: isMinor).enumerated() {
            let at = Double(bar) * 4
            // Near the middle of the keyboard, so the hand hardly moves between chords.
            let voices = chord.map { fold($0 + root, into: 55) }.sorted(), low = fold(chord[0] + root, into: 40)
            func strum(_ beats: Double, _ length: Double, _ velocity: Int) {
                for (i, pitch) in voices.enumerated() { add(pitch, at: at + beats, for: length, velocity - i * 2, late: Double(i) * 0.018) }
            }
            switch style {
            case .lofi:
                add(low, at: at, for: 2.2, 70)
                strum(0, pace == .sparse ? 3.4 : 1.8, 62)
                if pace != .sparse { strum(2.5, 1.3, 50) }
                add(voices[3] + 12, at: at + 1.5, for: 0.9, 66)
                if pace != .sparse { add(voices[bar.isMultiple(of: 2) ? 2 : 1] + 12, at: at + 3, for: pace == .busy ? 0.45 : 0.9, 60) }
                if pace == .busy {
                    add(voices[2] + 12, at: at + 0.75, for: 0.6, 54)
                    add(voices[3] + 12, at: at + 3.5, for: 0.45, 56)
                }
            case .bossa:
                add(low, at: at, for: 1.4, 72)
                add(low + 7, at: at + 2, for: 1.4, 64)
                let strums = switch pace {
                case .sparse: [bar.isMultiple(of: 2) ? 0.0 : 0.5, 2.5]
                case .medium: bar.isMultiple(of: 2) ? [0.0, 1, 2.5] : [0.5, 1.5, 3]
                case .busy: bar.isMultiple(of: 2) ? [0.0, 1, 1.5, 2.5, 3.5] : [0.5, 1.5, 2.5, 3]
                }
                for beats in strums { strum(beats, 0.6, 62) }
                add(voices[bar.isMultiple(of: 2) ? 3 : 2] + 12, at: at + (bar.isMultiple(of: 2) ? 1.75 : 2.25), for: 1.2, 68)
            }
        }
        return NoteEditing.sorted(notes)
    }

    /// The note an octave or more away that lies in the twelve from `lowest`.
    private static func fold(_ pitch: Int, into lowest: Int) -> Int { lowest + (((pitch - lowest) % 12) + 12) % 12 }
}
