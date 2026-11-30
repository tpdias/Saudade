import Foundation

/// One song the station has written, or is still writing.
struct RadioSong: Identifiable, Equatable {
    let id: Int
    var title: String
    var moodName: String
    var style: MusicStyle
    var key: String
    var tempo: Double
    /// How long it will be when finished (2–3 minutes; the first song counts its intro).
    var plannedLength: Double
    /// Its notes per track so far (and the instruments and mix it is rendered with).
    var snapshot: SongSnapshot

    var writtenSeconds: Double { snapshot.lengthSeconds }
}

/// A finished song, kept as a line in the station's log.
struct RadioSongSummary: Equatable {
    var id: Int
    var key: String
    var tempo: Double
    var length: Double
}

/// What the station plays: the mood, the style, the background sound and the budget.
struct RadioSettings: Equatable {
    var mood: ScenePreset
    var style: MusicStyle
    var background: BackgroundSound
    var budget: RadioBudget

    init(mood: ScenePreset = ScenePreset.all[0], budget: RadioBudget = .balanced) {
        self.mood = mood
        style = mood.style
        background = mood.effects.background
        self.budget = budget
    }
}

/// A stretch of a song's notes, written but not yet rendered. Its notes are moved so it starts
/// at 0 and holds only the notes that begin inside it (whole, so a long one rings on into the
/// tail and is overlap-added into the next stretch).
struct RadioStretch {
    let songID: Int
    /// Where in its song it starts.
    let songTime: Double
    let notes: SongSnapshot
    let startsSong: Bool

    var duration: Double { notes.lengthSeconds }

    /// Seconds to render past the end: the longest note's overhang plus room for its release
    /// and the reverb (at least 2.5 s, at most 12 s).
    var tail: Double {
        let overhang = notes.tracks.flatMap(\.notes).map { $0.start + $0.duration - duration }.max() ?? 0
        return min(max(2.5, overhang + 2), 12)
    }

    /// The notes of `song` that start in `from..<to`, shifted to start at 0.
    static func cut(_ song: SongSnapshot, songID: Int, from start: Double, to end: Double,
                    startsSong: Bool) -> RadioStretch {
        var part = song
        for i in part.tracks.indices {
            part.tracks[i].notes = song.tracks[i].notes
                .filter { $0.start >= start && $0.start < end }
                .map { Note(pitch: $0.pitch, start: $0.start - start, duration: $0.duration, velocity: $0.velocity) }
        }
        part.lengthSeconds = end - start
        return RadioStretch(songID: songID, songTime: start, notes: part, startsSong: startsSong)
    }
}

/// How one song leads to the next: a small drift, so the station wanders without lurching.
enum RadioDrift {
    static let tempoStep = 6.0

    /// ±6 BPM from the last song, kept within 12 BPM of the mood's tempo (and the app's range).
    static func nextTempo(after previous: Double, around base: Double, using rng: inout some RandomNumberGenerator) -> Double {
        let low = max(Project.tempoRange.lowerBound, base - 12), high = min(Project.tempoRange.upperBound, base + 12)
        let next = (previous + Double.random(in: -tempoStep...tempoStep, using: &rng)).rounded()
        return min(max(next, low), high)
    }

    /// The same key, a fifth up or down (same mode), or the relative major/minor.
    static func nextKey(after key: String, using rng: inout some RandomNumberGenerator) -> String {
        let options = neighbours(of: key)
        guard !options.isEmpty, Double.random(in: 0..<1, using: &rng) >= 0.4 else { return key }
        return options.randomElement(using: &rng) ?? key
    }

    private static let noteNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    static func neighbours(of key: String) -> [String] {
        let parts = key.split(separator: " ")
        guard parts.count == 2, let root = noteNames.firstIndex(of: String(parts[0])) else { return [] }
        let mode = String(parts[1])
        func name(_ note: Int, _ mode: String) -> String { "\(noteNames[(note % 12 + 12) % 12]) \(mode)" }
        let relative = mode == "minor" ? name(root + 3, "major") : name(root - 3, "minor")
        return [name(root + 7, mode), name(root + 5, mode), relative]
    }
}

// MARK: - Remembering the settings

extension RadioSettings {
    private static let defaultsKey = "radio.settings"

    private struct Stored: Codable {
        var mood: String
        var style: MusicStyle
        var background: BackgroundSound
        var budget: RadioBudget
    }

    /// The settings the Radio had last time (the first mood, Balanced, if none).
    static func saved(in defaults: UserDefaults = .standard) -> RadioSettings {
        guard let data = defaults.data(forKey: defaultsKey),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return RadioSettings() }
        var settings = RadioSettings(mood: ScenePreset.all.first { $0.name == stored.mood } ?? ScenePreset.all[0],
                                     budget: stored.budget)
        settings.style = stored.style
        settings.background = stored.background
        return settings
    }

    func save(in defaults: UserDefaults = .standard) {
        let stored = Stored(mood: mood.name, style: style, background: background, budget: budget)
        if let data = try? JSONEncoder().encode(stored) { defaults.set(data, forKey: Self.defaultsKey) }
    }

    /// Picks a mood: its style and background sound come with it.
    mutating func choose(_ mood: ScenePreset) {
        self.mood = mood
        style = mood.style
        background = mood.effects.background
    }
}

// MARK: - Saving a song

extension ProjectStore {
    /// Keeps a Radio song as a project: its notes so far as the first version, with the mood's
    /// feel, the song's key and tempo, and the station's background sound.
    @discardableResult
    func save(_ song: RadioSong, mood: ScenePreset, background: BackgroundSound) -> Project {
        var draft = ProjectDraft()
        draft.apply(mood)
        draft.name = song.title
        draft.style = song.style
        draft.key = song.key
        draft.tempo = song.tempo
        draft.length = min(max(song.writtenSeconds.rounded(), 15), 180)   // the length slider's range
        draft.background = background
        var project = create(from: draft)
        var snapshot = song.snapshot
        snapshot.effects.background = background
        if snapshot.tempo == nil { snapshot.tempo = song.tempo }
        if snapshot.detectedKey == nil { snapshot.detectedKey = song.key }
        let version = Version(number: 1, createdAt: Date(), kind: .fromRadio(song.title),
                              changedTracks: Set(snapshot.trackIDs), snapshot: snapshot)
        project.versions = [version]
        project.currentVersionID = version.id
        update(project)
        return project
    }
}
