import Foundation

/// A picture's idea and a description's idea, weighed into one song: the New Song settings
/// (`draft`), the starting mix, a title, and who decided what.
struct BlendedIdea: Equatable {
    var draft: ProjectDraft
    var effects: MixEffects
    /// The mood the settings started from.
    var mood: ScenePreset
    var title: String
    /// What the interpreters saw or read, heavier first.
    var why: String
    /// Which input decided each choice (only the inputs that were given).
    var decided: [IdeaField: IdeaSource]
    /// Choices where the picture and the words disagreed and the words' outright request won.
    var overridden: [IdeaField]
}

/// Weighs a photo's `SongIdea` and a description's into the generator's settings. Pure: no model,
/// so every rule is unit tested (`InspireTests`).
///
/// - Each idea's weight is its share of the Picture ↔ Words slider times its confidence; with only
///   one idea it has all the weight.
/// - A choice the words state outright (`SongIdea.explicit`) wins over the picture, whatever the
///   weights.
/// - Choices that are categories (style, minor or major, the background) go by a weighted vote;
///   a tie goes to the more confident idea, then to the words.
/// - Choices that are amounts (tempo, busyness, note length, warmth…) are weighted averages of each
///   idea's target, clamped to the app's ranges.
enum IdeaBlender {
    /// nil when neither idea is given.
    static func blend(photo: SongIdea?, words: SongIdea?, photoShare: Double = 0.5, length: Double = 90,
                      avoidingTitles: [String] = [], using rng: inout some RandomNumberGenerator) -> BlendedIdea? {
        guard photo != nil || words != nil else { return nil }
        let share = min(max(photoShare, 0), 1)
        var wp = photo.map { share * $0.confidence.weight } ?? 0
        var ww = words.map { (1 - share) * $0.confidence.weight } ?? 0
        if photo == nil { ww = 1 }
        if words == nil { wp = 1 }
        if wp + ww == 0 { wp = photo == nil ? 0 : 1; ww = words == nil ? 0 : 1 }
        let total = wp + ww
        let voter = Voter(photo: photo, words: words, wp: wp / total, ww: ww / total)

        // The style, then the mood to start from (one of that style).
        let style = voter.pick(.style, \.style, skip: { $0 == .either })?.musicStyle
        let mood = Self.mood(for: style, preferring: voter.heavierFirst.compactMap(\.nearestMood))
        let finalStyle = style ?? mood.style

        var draft = ProjectDraft()
        draft.apply(mood)
        draft.style = finalStyle
        draft.length = min(max(length, ProjectDraft.lengthRange.lowerBound), ProjectDraft.lengthRange.upperBound)

        let tempos = finalStyle == .lofi ? [62.0, 70, 80, 90] : [72.0, 82, 94, 108]
        draft.tempo = min(max(voter.amount(.energy) { tempos[$0.energy.index] }.rounded(), Project.tempoRange.lowerBound),
                          Project.tempoRange.upperBound)
        let energyBusy = voter.amount(.energy) { [0.2, 0.3, 0.45, 0.6][$0.energy.index] }
        let densityBusy = voter.amount(.density) { [0.2, 0.4, 0.6][$0.density.index] }
        draft.busyness = clamp01((energyBusy + densityBusy) / 2)
        draft.dynamics = clamp01(voter.amount(.energy) { [0.25, 0.35, 0.5, 0.6][$0.energy.index] })
        draft.groove = clamp01(mood.groove + voter.amount(.energy) { [-0.1, -0.05, 0, 0.1][$0.energy.index] })
        draft.noteLength = clamp01(voter.amount(.noteFeel) { [0.3, 0.55, 0.8][$0.noteFeel.index] })

        let brightness = voter.pick(.brightness, \.brightness, skip: { $0 == .neutral })
        let baseKey = mood.key
        draft.key = switch brightness {
        case .dark: relative(baseKey, mode: "minor")
        case .bright: relative(baseKey, mode: "major")
        default: baseKey
        }

        let place = voter.pick(.place, \.place)
        draft.background = place?.background ?? mood.effects.background

        // The mix: warmth from the light and the texture, vinyl from the texture. Bossa is a
        // cleaner sound, so it gets half of each.
        let styleScale = finalStyle == .lofi ? 1.0 : 0.5
        let light = voter.amount(.brightness) { [0.75, 0.5, 0.25][$0.brightness.index] }
        let worn = voter.amount(.texture) { [0.3, 0.55, 0.8][$0.texture.index] }
        var effects = mood.effects
        effects.warmth = clamp01((0.6 * light + 0.4 * worn) * styleScale)
        effects.vinyl = clamp01(voter.amount(.texture) { [0, 0.35, 0.6][$0.texture.index] } * styleScale)
        effects.tape = clamp01(voter.amount(.texture) { [0.05, 0.4, 0.7][$0.texture.index] } * styleScale)
        effects.wobble = clamp01(voter.amount(.texture) { [0, 0.35, 0.6][$0.texture.index] } * styleScale)
        // The pump is a beat thing: more of it the livelier the song (none when very calm).
        effects.pump = clamp01(voter.amount(.energy) { [0, 0.15, 0.3, 0.4][$0.energy.index] } * styleScale)
        effects.background = draft.background
        draft.effects = effects

        let title = Self.title(voter.heavierFirst.map(\.title), mood: mood, avoiding: avoidingTitles, using: &rng)
        draft.name = title
        let why = voter.heavierFirst.map { $0.why.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: " ")

        return BlendedIdea(draft: draft, effects: effects, mood: mood, title: title, why: why,
                           decided: voter.decided, overridden: voter.overridden)
    }

    /// `blend` with the system's random numbers (only the fallback title uses them).
    static func blend(photo: SongIdea?, words: SongIdea?, photoShare: Double = 0.5, length: Double = 90,
                      avoidingTitles: [String] = []) -> BlendedIdea? {
        var rng = SystemRandomNumberGenerator()
        return blend(photo: photo, words: words, photoShare: photoShare, length: length,
                     avoidingTitles: avoidingTitles, using: &rng)
    }

    /// The first named mood of the style (or any style when it is nil), else the style's first
    /// mood, else Rainy study.
    static func mood(for style: MusicStyle?, preferring names: [String]) -> ScenePreset {
        let fits = { (preset: ScenePreset) in style == nil || preset.style == style }
        for name in names {
            if let preset = ScenePreset.all.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }), fits(preset) {
                return preset
            }
        }
        return ScenePreset.all.first(where: fits) ?? ScenePreset.all[0]
    }

    /// The key in `mode`: the same key when it already is, otherwise its relative major or minor
    /// (A minor ↔ C major), so the song keeps the mood's notes.
    static func relative(_ key: String, mode: String) -> String {
        let parts = key.split(separator: " ")
        guard parts.count == 2, parts[1] != mode,
              let root = keyNotes.firstIndex(of: String(parts[0])) else { return key }
        let shifted = (root + (mode == "major" ? 3 : 9)) % 12
        return "\(keyNotes[shifted]) \(mode)"
    }

    /// The first title that is fit to show and not taken, else one from the mood's own words.
    static func title(_ candidates: [String], mood: ScenePreset, avoiding: [String],
                      using rng: inout some RandomNumberGenerator) -> String {
        let taken = Set(avoiding.map { $0.lowercased() })
        for candidate in candidates {
            if let title = RadioSongNames.clean(candidate), !taken.contains(title.lowercased()) { return title }
        }
        return RadioSongNames.offline(for: mood, avoiding: avoiding, using: &rng)
    }

    private static let keyNotes = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    private static func clamp01(_ x: Double) -> Double { min(max(x, 0), 1) }
}

/// Weighs the two ideas field by field, and notes who decided each one.
private final class Voter {
    let photo: SongIdea?
    let words: SongIdea?
    let wp: Double
    let ww: Double
    private(set) var decided: [IdeaField: IdeaSource] = [:]
    private(set) var overridden: [IdeaField] = []

    init(photo: SongIdea?, words: SongIdea?, wp: Double, ww: Double) {
        self.photo = photo
        self.words = words
        self.wp = wp
        self.ww = ww
    }

    /// The ideas, the heavier first (the words on a tie).
    var heavierFirst: [SongIdea] {
        let both: [(SongIdea?, Double)] = ww >= wp ? [(words, ww), (photo, wp)] : [(photo, wp), (words, ww)]
        return both.compactMap(\.0)
    }

    /// The words decide this field on their own: they stated it, and the picture (if any)
    /// disagrees or agrees.
    private func wordsInsist(_ field: IdeaField) -> SongIdea? {
        guard let words, words.explicit.contains(field) else { return nil }
        return words
    }

    /// A category by weighted vote. `skip` marks values that mean "no opinion".
    func pick<T: Hashable>(_ field: IdeaField, _ value: KeyPath<SongIdea, T>, skip: (T) -> Bool = { _ in false }) -> T? {
        if let words = wordsInsist(field), !skip(words[keyPath: value]) {
            if let photo, !skip(photo[keyPath: value]), photo[keyPath: value] != words[keyPath: value] {
                overridden.append(field)
            }
            decided[field] = .words
            return words[keyPath: value]
        }
        var votes: [(value: T, weight: Double, source: IdeaSource, confidence: Double)] = []
        if let photo, !skip(photo[keyPath: value]) { votes.append((photo[keyPath: value], wp, .photo, photo.confidence.weight)) }
        if let words, !skip(words[keyPath: value]) { votes.append((words[keyPath: value], ww, .words, words.confidence.weight)) }
        guard !votes.isEmpty else { return nil }
        // Same value from both: one vote with both weights.
        if votes.count == 2, votes[0].value == votes[1].value {
            decided[field] = votes[0].weight > votes[1].weight ? votes[0].source : votes[1].source
            return votes[0].value
        }
        let winner = votes.max { a, b in
            if a.weight != b.weight { return a.weight < b.weight }
            if a.confidence != b.confidence { return a.confidence < b.confidence }
            return a.source == .photo   // a tie goes to the words (the photo counts as less)
        }!
        decided[field] = winner.source
        return winner.value
    }

    /// An amount: the weighted average of each idea's target, or the words' alone when they
    /// stated it.
    func amount(_ field: IdeaField, _ target: (SongIdea) -> Double) -> Double {
        if let words = wordsInsist(field) {
            if let photo, target(photo) != target(words) { if !overridden.contains(field) { overridden.append(field) } }
            decided[field] = .words
            return target(words)
        }
        var sum = 0.0, weights = 0.0
        if let photo { sum += wp * target(photo); weights += wp }
        if let words { sum += ww * target(words); weights += ww }
        if decided[field] == nil { decided[field] = photo != nil && (words == nil || wp > ww) ? .photo : .words }
        return weights > 0 ? sum / weights : (photo ?? words).map(target) ?? 0
    }
}

private extension CaseIterable where Self: Equatable {
    var index: Int { Array(Self.allCases).firstIndex(of: self)! }
}
