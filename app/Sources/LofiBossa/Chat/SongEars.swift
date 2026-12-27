import Foundation

/// What Talk knows about a song from its notes alone: when each part plays, what it repeats, the
/// chords, the full and the quiet moments. Nothing here is guessed by a language model, and the
/// sound itself isn't heard. Everything the band says in Talk starts from a `Fact` found here.
struct SongEars: Equatable, Sendable {
    /// One part, over the bars of the song.
    struct Part: Equatable, Sendable {
        var track: TrackID
        /// The first note's start and the last one's end, in seconds.
        var enters: Double
        var leaves: Double
        /// Silences of two bars or more between its notes.
        var rests: [ClosedRange<Double>]
        var notesPerBar: [Int]
        /// How many of its bars play what one of the bars just before did, 0...1.
        var repetition: Double
    }

    struct Chord: Equatable, Sendable {
        /// The root as a pitch class (0 = C), and the rest of its name: "m7", "maj7", "" for major.
        var root: Int
        var suffix: String
        var start: Double
        var end: Double

        /// Its notes from a low root up, to sound it.
        var pitches: [Int] { (SongEars.shapes.first { $0.suffix == suffix }?.notes ?? [0]).map { 48 + root + $0 } }
        /// "Am7": what Talk works with.
        var name: String { NoteName.letters[root] + suffix }
        /// "Am7", "Lam7": as the reader's musicians write it.
        func title(locale: Locale = .current) -> String { NoteName.localized(pitchClass: root, locale: locale) + suffix }
    }

    /// Something true about the song, which the part it concerns can bring up.
    enum Fact: Equatable, Sendable {
        /// It comes in well after the song starts.
        case entersLate(TrackID, at: Double)
        /// It stops well before the song ends.
        case leavesEarly(TrackID, at: Double)
        /// Its longest silence.
        case rests(TrackID, ClosedRange<Double>)
        /// Its busiest bars. `alone`: nobody else plays more than usual there.
        case busiest(TrackID, at: Double, alone: Bool)
        /// It plays nearly the same thing all the way through.
        case repeats(TrackID)
        /// Two parts sound a half step apart, first here.
        case clash(TrackID, TrackID, at: Double)
        /// Two parts play mostly in the same register.
        case crowded(TrackID, TrackID)
        case fullest(at: Double)
        case quietest(at: Double)

        var tracks: [TrackID] {
            switch self {
            case .entersLate(let t, _), .leavesEarly(let t, _), .rests(let t, _), .busiest(let t, _, _), .repeats(let t): [t]
            case .clash(let a, let b, _), .crowded(let a, let b): [a, b]
            case .fullest, .quietest: []
            }
        }

        /// Where to listen, in seconds; nil when it is about the whole song.
        var moment: Double? {
            switch self {
            case .entersLate(_, let at), .leavesEarly(_, let at), .busiest(_, let at, _), .clash(_, _, let at),
                 .fullest(let at), .quietest(let at): at
            case .rests(_, let range): range.lowerBound
            case .repeats, .crowded: nil
            }
        }
    }

    var key: String?
    var tempo: Double?
    var length: Double
    /// The song's bars; stretches of `looseBar` seconds when it has no tempo.
    var bars: [ClosedRange<Double>]
    var parts: [Part]
    /// One for each stretch whose notes clearly spell a chord; unclear bars are left out.
    var chords: [Chord]
    var facts: [Fact]

    func part(_ track: TrackID) -> Part? { parts.first { $0.track == track } }
    func facts(about track: TrackID) -> [Fact] { facts.filter { $0.tracks.contains(track) } }
    func chord(at time: Double) -> Chord? { chords.first { $0.start <= time && time < $0.end } }

    /// The chords that come back, in the order they first appear: at most `limit`.
    func mainChords(limit: Int = 4) -> [Chord] {
        var count: [String: Int] = [:], order: [Chord] = []
        for c in chords {
            if count[c.name] == nil { order.append(c) }
            count[c.name, default: 0] += 1
        }
        let kept = order.enumerated().sorted { (-count[$0.element.name]!, $0.offset) < (-count[$1.element.name]!, $1.offset) }.prefix(limit)
        return kept.sorted { $0.offset < $1.offset }.map(\.element)
    }

    // MARK: Listening

    static let looseBar = 3.0
    /// The length of a "moment", in bars.
    static let window = 4

    /// Reads a song. Muted parts aren't heard, so they are left out.
    /// `key` and `tempo` are the ones shown for the song, when it doesn't carry its own.
    init(_ song: SongSnapshot, key: String? = nil, tempo: Double? = nil) {
        let heard = song.tracks.filter { !$0.isMuted && !$0.notes.isEmpty }
        let all = heard.flatMap(\.notes)
        let grid = song.beatGrid ?? tempo.map { BeatGrid(bpm: $0) } ?? BeatGrid.estimate(from: all)
        self.key = key ?? song.detectedKey ?? (all.isEmpty ? nil : MusicKey.detect(in: heard.filter { $0.id != .drums }.flatMap(\.notes)))
        self.tempo = grid?.bpm
        length = song.lengthSeconds
        bars = Self.bars(of: length, grid: grid)
        let bars = bars
        parts = heard.map { Self.part($0, bars: bars) }
        chords = Self.chords(in: heard, bars: bars)
        facts = Self.facts(heard: heard, parts: parts, bars: bars, length: song.lengthSeconds)
    }

    private static func bars(of length: Double, grid: BeatGrid?) -> [ClosedRange<Double>] {
        let bar = grid?.bar ?? looseBar
        guard length > 0, bar > 0 else { return [] }
        // A pickup before the first beat joins the first bar.
        let first = (grid?.offset ?? 0).truncatingRemainder(dividingBy: bar)
        var out: [ClosedRange<Double>] = []
        var start = max(first, 0)
        while start < length - 0.01 {
            let end = min(start + bar, length)
            // A last sliver isn't a bar.
            if end - start >= bar * 0.5 || out.isEmpty { out.append((out.isEmpty ? 0 : start)...end) }
            start += bar
        }
        return out
    }

    /// The bar a time is in: a note played a touch early belongs to the bar it leads into.
    private static func barIndex(of time: Double, in bars: [ClosedRange<Double>]) -> Int? {
        guard !bars.isEmpty else { return nil }
        let t = time + 0.05
        return bars.lastIndex { $0.lowerBound <= t }
    }

    private static func part(_ track: Track, bars: [ClosedRange<Double>]) -> Part {
        let notes = track.notes.sorted { $0.start < $1.start }
        var counts = [Int](repeating: 0, count: bars.count)
        var patterns = [Set<Int>](repeating: [], count: bars.count)
        for n in notes {
            guard let b = barIndex(of: n.start, in: bars) else { continue }
            counts[b] += 1
            // Where in the bar (in sixteenths) and which note, or which drum.
            let size = bars[min(1, bars.count - 1)].upperBound - bars[min(1, bars.count - 1)].lowerBound
            let step = Int(((n.start - bars[b].lowerBound) / size * 16).rounded())
            let what = track.id == .drums ? DrumCategory.allCases.firstIndex(of: DrumCategory(pitch: n.pitch))! : n.pitch
            patterns[b].insert(step * 128 + what)
        }
        let bar = bars.count > 1 ? bars[1].upperBound - bars[1].lowerBound : looseBar
        var rests: [ClosedRange<Double>] = [], until = notes[0].start + notes[0].duration
        for n in notes.dropFirst() {
            if n.start - until >= bar * 2 { rests.append(until...n.start) }
            until = max(until, n.start + n.duration)
        }
        let playing = patterns.indices.filter { !patterns[$0].isEmpty }
        var same = 0
        for (i, b) in playing.enumerated() where i > 0 {
            let earlier = playing[max(0, i - 4)..<i]
            if earlier.contains(where: { alike(patterns[$0], patterns[b]) >= 0.75 }) { same += 1 }
        }
        return Part(track: track.id, enters: notes[0].start, leaves: until, rests: rests, notesPerBar: counts,
                    repetition: playing.count > 1 ? Double(same) / Double(playing.count - 1) : 0)
    }

    private static func alike(_ a: Set<Int>, _ b: Set<Int>) -> Double {
        Double(a.intersection(b).count) / Double(max(a.union(b).count, 1))
    }

    // MARK: Chords

    fileprivate static let shapes: [(suffix: String, notes: [Int])] = [
        ("maj7", [0, 4, 7, 11]), ("m7", [0, 3, 7, 10]), ("7", [0, 4, 7, 10]), ("m7b5", [0, 3, 6, 10]),
        ("", [0, 4, 7]), ("m", [0, 3, 7]),
    ]

    private static func chords(in tracks: [Track], bars: [ClosedRange<Double>]) -> [Chord] {
        let harmony = tracks.filter { Tidy.chordTracks.contains($0.id) }.flatMap(\.notes)
        let bass = tracks.first { $0.id == .bass }?.notes ?? []
        var out: [Chord] = []
        for bar in bars {
            guard let found = chord(harmony: weights(of: harmony, in: bar), bass: weights(of: bass, in: bar)) else { continue }
            if let last = out.last, last.root == found.root, last.suffix == found.suffix, abs(last.end - bar.lowerBound) < 0.01 { out[out.count - 1].end = bar.upperBound }
            else { out.append(Chord(root: found.root, suffix: found.suffix, start: bar.lowerBound, end: bar.upperBound)) }
        }
        return out
    }

    /// How long each of the twelve notes sounds within a stretch.
    private static func weights(of notes: [Note], in range: ClosedRange<Double>) -> [Double] {
        var out = [Double](repeating: 0, count: 12)
        for n in notes {
            let sounding = min(n.start + n.duration, range.upperBound) - max(n.start, range.lowerBound)
            if sounding > 0 { out[PythonMath.mod(n.pitch, 12)] += sounding }
        }
        return out
    }

    /// The chord a bar spells, or nil when its notes don't clearly spell one: nearly all of what
    /// sounds must be in it, every one of its notes must be heard, and no other may fit as well.
    static func chord(harmony: [Double], bass: [Double]) -> (root: Int, suffix: String)? {
        let both = zip(harmony, bass).map(+)
        let total = both.reduce(0, +), low = bass.reduce(0, +)
        guard total > 0, harmony.contains(where: { $0 > 0 }) else { return nil }
        var found: [(root: Int, suffix: String, score: Double)] = []
        for root in 0..<12 {
            for shape in shapes {
                let tones = shape.notes.map { (root + $0) % 12 }
                let inside = tones.reduce(0) { $0 + both[$1] } / total
                guard inside >= 0.8, tones.allSatisfy({ both[$0] / total >= 0.06 }) else { continue }
                // The bass says which note is the root: Am7 and C6 are the same four notes.
                let rooted = low > 0 ? bass[root] / low : both[root] / total
                found.append((root, shape.suffix, inside + rooted * 0.5 + Double(tones.count) * 0.02))
            }
        }
        found.sort { $0.score > $1.score }
        guard let best = found.first else { return nil }
        if found.count > 1, best.score - found[1].score < 0.04 { return nil }
        return (best.root, best.suffix)
    }

    // MARK: Facts

    private static func facts(heard: [Track], parts: [Part], bars: [ClosedRange<Double>], length: Double) -> [Fact] {
        guard bars.count >= window, !parts.isEmpty else { return [] }
        var out: [Fact] = []
        let bar = bars[1].upperBound - bars[1].lowerBound
        let start = parts.map(\.enters).min()!, end = parts.map(\.leaves).max()!

        for p in parts {
            if p.enters - start >= bar * 2 { out.append(.entersLate(p.track, at: p.enters)) }
            if end - p.leaves >= bar * 2 { out.append(.leavesEarly(p.track, at: p.leaves)) }
            if let rest = p.rests.max(by: { $0.upperBound - $0.lowerBound < $1.upperBound - $1.lowerBound }) { out.append(.rests(p.track, rest)) }
            if let peak = busiest(p) {
                let others = parts.filter { $0.track != p.track }
                let alone = !others.contains { other in
                    let usual = average(other.notesPerBar), there = average(Array(other.notesPerBar[peak..<(peak + window)]))
                    return there > usual * 1.1
                }
                out.append(.busiest(p.track, at: bars[peak].lowerBound, alone: alone && !others.isEmpty))
            }
            if p.repetition >= 0.8, p.notesPerBar.filter({ $0 > 0 }).count >= 8 { out.append(.repeats(p.track)) }
        }

        let pitched = heard.filter { $0.id != .drums }
        for (i, a) in pitched.enumerated() {
            for b in pitched.dropFirst(i + 1) {
                if let at = firstClash(a.notes, b.notes) { out.append(.clash(a.id, b.id, at: at)) }
                if Tidy.chordTracks.contains(a.id), Tidy.chordTracks.contains(b.id), sharedRegister(a.notes, b.notes) >= 0.7 {
                    out.append(.crowded(a.id, b.id))
                }
            }
        }

        // The whole band: how many notes sound in each moment, loud ones counting more.
        var energy = [Double](repeating: 0, count: bars.count)
        for t in heard {
            for n in t.notes { if let b = barIndex(of: n.start, in: bars) { energy[b] += Double(n.velocity) / 127 * t.volume } }
        }
        let moments = (0...(bars.count - window)).map { average(Array(energy[$0..<($0 + window)])) }
        let usual = average(energy)
        if let top = moments.max(), top >= usual * 1.2 { out.append(.fullest(at: bars[moments.firstIndex(of: top)!].lowerBound)) }
        if let low = moments.min(), low <= usual * 0.7 { out.append(.quietest(at: bars[moments.firstIndex(of: low)!].lowerBound)) }
        return out
    }

    private static func average(_ values: [Int]) -> Double { average(values.map(Double.init)) }
    private static func average(_ values: [Double]) -> Double { values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count) }

    /// The bar where its busiest moment starts, if it clearly stands out from the rest of what it plays.
    private static func busiest(_ part: Part) -> Int? {
        let counts = part.notesPerBar
        guard counts.count > window else { return nil }
        let usual = average(counts.filter { $0 > 0 })
        let moments = (0...(counts.count - window)).map { average(Array(counts[$0..<($0 + window)])) }
        guard let top = moments.max(), usual >= 1, top >= usual * 1.3 else { return nil }
        return moments.firstIndex(of: top)
    }

    /// Two notes a half step (or a minor ninth) apart that sound together long enough to rub.
    private static func firstClash(_ a: [Note], _ b: [Note]) -> Double? {
        let b = b.sorted { $0.start < $1.start }, longest = b.map(\.duration).max() ?? 0
        for n in a.sorted(by: { $0.start < $1.start }) {
            let end = n.start + n.duration
            for m in b where m.start + longest > n.start {
                if m.start >= end { break }
                let together = min(end, m.start + m.duration) - max(n.start, m.start)
                if together >= 0.25, [1, 13].contains(abs(n.pitch - m.pitch)) { return max(n.start, m.start) }
            }
        }
        return nil
    }

    /// The share of the narrower part's middle register that the other one also plays in.
    private static func sharedRegister(_ a: [Note], _ b: [Note]) -> Double {
        func middle(_ notes: [Note]) -> ClosedRange<Int> {
            let p = notes.map(\.pitch).sorted()
            return p[p.count / 10]...p[p.count * 9 / 10]
        }
        guard a.count >= 8, b.count >= 8 else { return 0 }
        let x = middle(a), y = middle(b)
        let shared = min(x.upperBound, y.upperBound) - max(x.lowerBound, y.lowerBound) + 1
        return Double(max(shared, 0)) / Double(min(x.count, y.count))
    }
}
