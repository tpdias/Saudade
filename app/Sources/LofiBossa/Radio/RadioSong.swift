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

    /// The mood it was written in (nil if that mood no longer exists).
    var mood: ScenePreset? { ScenePreset.all.first { $0.name == moodName } }

    /// Notes a second across its tracks: how busy it turned out, whatever was asked for.
    var notesPerSecond: Double {
        guard writtenSeconds > 0 else { return 0 }
        return Double(snapshot.tracks.reduce(0) { $0 + $1.notes.count }) / writtenSeconds
    }
}

/// 👍 or 👎 on a Radio song.
enum RadioRating: String, Codable, Equatable {
    case like, dislike
}

/// What the listener's 👍 and 👎 taught the station about one mood: a lean in tempo and
/// busyness, and keys to drift toward or away from. Kept per mood, small and bounded.
struct RadioTaste: Codable, Equatable {
    /// BPM to lean from the mood's tempo (±12, the drift's own range).
    var tempo: Double = 0
    /// Added to the mood's busyness (±0.25).
    var busyness: Double = 0
    /// Keys of liked songs, newest first (at most 3).
    var likedKeys: [String] = []
    /// Keys of disliked songs, newest first (at most 3).
    var avoidedKeys: [String] = []

    static let tempoLimit = 12.0
    static let busynessLimit = 0.25
    static let keysKept = 3

    var isNeutral: Bool { self == RadioTaste() }

    enum Lean: Equatable { case slower, faster, sparser, busier }

    /// The leans big enough to hear (tempo first, then busyness).
    var leans: [Lean] {
        var result: [Lean] = []
        if tempo <= -2 { result.append(.slower) } else if tempo >= 2 { result.append(.faster) }
        if busyness <= -0.04 { result.append(.sparser) } else if busyness >= 0.04 { result.append(.busier) }
        return result
    }

    /// The honest readout under the 👍 / 👎: "Leaning slower and sparser" (nil when neutral).
    var readout: String? {
        let leans = leans
        switch (leans.contains(.slower) ? -1 : leans.contains(.faster) ? 1 : 0,
                leans.contains(.sparser) ? -1 : leans.contains(.busier) ? 1 : 0) {
        case (-1, -1): return L("Leaning slower and sparser")
        case (-1, 1): return L("Leaning slower and busier")
        case (1, -1): return L("Leaning faster and sparser")
        case (1, 1): return L("Leaning faster and busier")
        case (-1, _): return L("Leaning slower")
        case (1, _): return L("Leaning faster")
        case (_, -1): return L("Leaning sparser")
        case (_, 1): return L("Leaning busier")
        default: break
        }
        if let key = likedKeys.first { return L("Leaning toward \(key)") }
        if let key = avoidedKeys.first { return L("Steering away from \(key)") }
        return nil
    }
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
    /// A taste that leans slower or faster pulls the step toward `base + taste.tempo` (still at
    /// most ±6 BPM a song).
    static func nextTempo(after previous: Double, around base: Double, taste: RadioTaste = RadioTaste(),
                          using rng: inout some RandomNumberGenerator) -> Double {
        let low = max(Project.tempoRange.lowerBound, base - 12), high = min(Project.tempoRange.upperBound, base + 12)
        let pull = taste.tempo == 0 ? 0 : min(max((base + taste.tempo - previous) / 2, -tempoStep / 2), tempoStep / 2)
        let step = min(max(Double.random(in: -tempoStep...tempoStep, using: &rng) + pull, -tempoStep), tempoStep)
        let next = (previous + step).rounded()
        return min(max(next, low), high)
    }

    /// The same key (40%), a fifth up or down (same mode), or the relative major/minor (20% each).
    /// A taste drops the keys it avoids and favours liked keys
    /// and their neighbours.
    static func nextKey(after key: String, taste: RadioTaste = RadioTaste(),
                        using rng: inout some RandomNumberGenerator) -> String {
        let options = keyWeights(after: key, taste: taste)
        guard options.count > 1 else { return options.first?.key ?? key }
        var pick = Double.random(in: 0..<options.reduce(0) { $0 + $1.weight }, using: &rng)
        for option in options {
            if pick < option.weight { return option.key }
            pick -= option.weight
        }
        return options.last?.key ?? key
    }

    /// The keys the next song may take after `key`, with their weights.
    static func keyWeights(after key: String, taste: RadioTaste) -> [(key: String, weight: Double)] {
        let all = neighbours(of: key)
        guard !all.isEmpty else { return [(key, 1)] }
        var options = [(key: key, weight: 2.0)] + all.map { (key: $0, weight: 1.0) }
        let kept = options.filter { !taste.avoidedKeys.contains($0.key) }
        if !kept.isEmpty { options = kept }
        let near = Set(taste.likedKeys.flatMap(neighbours(of:)))
        for i in options.indices {
            if taste.likedKeys.contains(options[i].key) { options[i].weight *= 3 } else if near.contains(options[i].key) { options[i].weight *= 2 }
        }
        return options
    }

    /// The first song of a mood: its tempo moved by the taste's lean.
    static func firstTempo(around base: Double, taste: RadioTaste) -> Double {
        let low = max(Project.tempoRange.lowerBound, base - 12), high = min(Project.tempoRange.upperBound, base + 12)
        return min(max((base + taste.tempo).rounded(), low), high)
    }

    /// The first song of a mood: the mood's key, unless the taste avoids it (then a liked key
    /// or the first neighbour it doesn't avoid).
    static func firstKey(_ key: String, taste: RadioTaste) -> String {
        guard taste.avoidedKeys.contains(key) else { return key }
        let neighbours = neighbours(of: key)
        return neighbours.first(where: taste.likedKeys.contains)
            ?? neighbours.first { !taste.avoidedKeys.contains($0) } ?? key
    }

    static let tempoNudge = 4.0
    static let busynessNudge = 0.08

    /// What one 👍 or 👎 teaches. 👍 pulls the tempo lean halfway toward the song's tempo, leans
    /// busier or sparser if the song was busier or sparser than the others heard (`reference`,
    /// notes a second), and favours its key. 👎 pushes the tempo 4 BPM away from it, leans away
    /// from its busyness (sparser when there is nothing to compare with) and avoids its key.
    static func nudge(_ taste: RadioTaste, _ rating: RadioRating, for song: RadioSong, around base: Double,
                      reference: Double?) -> RadioTaste {
        var taste = taste
        let offset = song.tempo - base
        let density = song.notesPerSecond
        let busier: Double = reference.map { density > $0 * 1.1 ? 1 : density < $0 * 0.9 ? -1 : 0 } ?? 0
        switch rating {
        case .like:
            taste.tempo += (offset - taste.tempo) / 2
            taste.busyness += busier * busynessNudge
            taste.likedKeys.removeAll { $0 == song.key }
            taste.likedKeys.insert(song.key, at: 0)
            taste.avoidedKeys.removeAll { $0 == song.key }
        case .dislike:
            taste.tempo += offset >= taste.tempo ? -tempoNudge : tempoNudge
            taste.busyness -= (busier == 0 ? 1 : busier) * busynessNudge
            taste.avoidedKeys.removeAll { $0 == song.key }
            taste.avoidedKeys.insert(song.key, at: 0)
            taste.likedKeys.removeAll { $0 == song.key }
        }
        taste.tempo = min(max(taste.tempo.rounded(), -RadioTaste.tempoLimit), RadioTaste.tempoLimit)
        taste.busyness = min(max(taste.busyness, -RadioTaste.busynessLimit), RadioTaste.busynessLimit)
        taste.likedKeys = Array(taste.likedKeys.prefix(RadioTaste.keysKept))
        taste.avoidedKeys = Array(taste.avoidedKeys.prefix(RadioTaste.keysKept))
        return taste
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

// MARK: - Remembering the taste

extension RadioTaste {
    private static let defaultsKey = "radio.taste"

    /// Every mood's taste, by mood name (empty if none was saved).
    static func saved(in defaults: UserDefaults) -> [String: RadioTaste] {
        guard let data = defaults.data(forKey: defaultsKey),
              let stored = try? JSONDecoder().decode([String: RadioTaste].self, from: data) else { return [:] }
        return stored
    }

    static func save(_ tastes: [String: RadioTaste], in defaults: UserDefaults) {
        let kept = tastes.filter { !$0.value.isNeutral }
        if let data = try? JSONEncoder().encode(kept) { defaults.set(data, forKey: defaultsKey) }
    }
}

// MARK: - Saving a song

extension RadioSong {
    /// Its length as a project's setting (the length slider's range).
    var projectLength: Double { min(max(writtenSeconds.rounded(), 15), 180) }

    /// Its notes as a project keeps them: with the background sound, its tempo and its key.
    func projectSnapshot(background: BackgroundSound) -> SongSnapshot {
        var result = snapshot
        result.effects.background = background
        if result.tempo == nil { result.tempo = tempo }
        if result.detectedKey == nil { result.detectedKey = key }
        return result
    }
}

/// A project saved from a song the Radio is still writing: it gets the rest as it is written, as
/// long as nobody has changed it.
struct GrowingRadioSong {
    /// The project as it was last written here.
    private(set) var project: Project
    let background: BackgroundSound

    /// `now` (the same project as it is today) with everything written of `song`, or nil if
    /// anything but its folder or picture was changed since: then it is the person's, and stays.
    mutating func grown(_ now: Project, to song: RadioSong) -> Project? {
        guard now.deletedAt == nil, now.versions.count == 1, Self.music(now) == Self.music(project) else { return nil }
        var longer = now
        longer.versions[0].snapshot = song.projectSnapshot(background: background)
        longer.lengthSeconds = song.projectLength
        project = longer
        return longer
    }

    private static func music(_ project: Project) -> Project {
        var p = project
        p.modifiedAt = .distantPast
        p.folderID = nil
        p.sleeveImage = nil
        p.coverImage = nil
        return p
    }
}

extension ProjectStore {
    /// Keeps a Radio song (playing now, or one from Recently played) as a project: its notes so
    /// far as the first version, with its mood's feel (`mood`, else the mood it was written in),
    /// the song's key and tempo, and the station's background sound.
    @discardableResult
    func save(_ song: RadioSong, mood: ScenePreset? = nil, background: BackgroundSound) -> Project {
        var draft = ProjectDraft()
        if let mood = mood ?? song.mood { draft.apply(mood) }
        draft.name = song.title
        draft.style = song.style
        draft.key = song.key
        draft.tempo = song.tempo
        draft.length = song.projectLength
        draft.background = background
        var project = create(from: draft)
        let snapshot = song.projectSnapshot(background: background)
        let version = Version(number: 1, createdAt: Date(), kind: .fromRadio(song.title),
                              changedTracks: Set(snapshot.trackIDs), snapshot: snapshot)
        project.versions = [version]
        project.currentVersionID = version.id
        update(project)
        return project
    }
}
