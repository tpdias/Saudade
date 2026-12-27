import Foundation

/// Answers a question, or a word about someone's day, from what the app knows: the song's notes,
/// its settings and the glossary. The language model has no say in what is true here.
@MainActor
enum ChatAnswers {
    struct Answer: Equatable {
        var blocks: [ChatBlock] = []
        /// Short messages to tap next.
        var suggestions: [String] = []

        /// The answer read aloud.
        var spoken: String {
            blocks.compactMap { block in
                switch block {
                case .says(_, let text, _): text
                case .chords(let chords): chords.map { $0.title() }.joined(separator: ", ")
                default: nil
                }
            }.joined(separator: " ")
        }
    }

    static func answer(to route: ChatRoute, about model: ProjectViewModel) -> Answer {
        if route.kind == .mood { return answer(to: route.mood) }
        guard let song = model.displayedSnapshot, !route.needsNoSong else { return withoutSong(route) }
        return answer(to: route, about: song, ears: SongEars(song, key: model.displayedKey, tempo: model.displayedTempo))
    }

    static func answer(to mood: ChatMood) -> Answer {
        switch mood {
        case .rough: says(L("Sorry to hear that. The song can go easy on you."), next: [L("Slower, with rain"), L("Calmer")])
        case .sleepy: says(L("Time to slow down, then."), next: [L("Slower, with rain"), L("Calmer")])
        case .focused: says(L("Good luck. The band can stay in the background."), next: [L("Calmer"), L("Warmer")])
        case .happy: says(L("Good to hear. The band can keep up."), next: [L("Faster"), L("Brighter")])
        case .hello: says(L("Hello. The band is ready."), next: questions)
        case .thanks: says(L("Any time."))
        // Nothing about the song belongs here.
        case .crisis: says(L("That sounds very hard. Please talk to someone you trust now, or call your local emergency number."))
        }
    }

    /// Questions to tap that always have an answer.
    static var questions: [String] { [L("Which chords are these?"), L("When is it fullest?"), L("What does wobble do?")] }

    private static func withoutSong(_ route: ChatRoute) -> Answer {
        switch route.topic {
        case .word: lesson(route.terms)
        case .help: says(L("Ask for a change, or ask about the song."), next: questions)
        case .hearing: says(L("I read the notes, not the sound itself."))
        default: says(L("Write a take first, and the band can talk about it."))
        }
    }

    private static func answer(to route: ChatRoute, about song: SongSnapshot, ears: SongEars) -> Answer {
        switch route.topic {
        case .word: return lesson(route.terms)
        case .help, .hearing: return withoutSong(route)

        case .key:
            guard let key = ears.key else { return says(L("The key isn’t clear from the notes.")) }
            return says(L("The key is \(MusicKey.display(key)).") + " " + meaning(of: key), next: [L("Which chords are these?")])
        case .tempo:
            guard let tempo = ears.tempo else { return says(L("There is no steady beat to count.")) }
            return says(beat(tempo), next: [L("Slower"), L("Faster")])
        case .chords:
            let chords = ears.mainChords()
            guard !chords.isEmpty else { return says(L("No chord stands out clearly in the notes.")) }
            return Answer(blocks: [.says(.producer, L("These chords come back most.")), .chords(chords)])
        case .length:
            return says(L("The song lasts \(formatTimecode(song.lengthSeconds))."))
        case .players:
            return says(L("Playing now: \(ears.parts.map(\.track.inlineTitle).joined(separator: ", "))."))

        case .feeling:
            var words: [String] = []
            if let key = ears.key { words.append(L("The key is \(MusicKey.display(key)).") + " " + meaning(of: key)) }
            if let tempo = ears.tempo { words.append(beat(tempo)) }
            let chords = ears.mainChords()
            let isMinor = ears.key?.hasSuffix("minor") == true
            return Answer(blocks: [.says(.producer, words.joined(separator: " "))] + (chords.isEmpty ? [] : [.chords(chords)]),
                          suggestions: isMinor ? [L("Brighter"), L("Faster")] : [L("Warmer"), L("Slower")])

        case .entries:
            if let track = route.track { return about(track, ears, first: { if case .entersLate = $0 { true } else { if case .leavesEarly = $0 { true } else { false } } }) }
            let late = ears.facts.filter { if case .entersLate = $0 { true } else { false } }
            return late.isEmpty ? says(L("Everyone comes in at the start.")) : band(late)
        case .moments:
            if let track = route.track { return about(track, ears, first: { if case .busiest = $0 { true } else { false } }) }
            let found = ears.facts.filter { $0.tracks.isEmpty }
            return found.isEmpty ? says(L("The notes stay even from start to end.")) : band(found)
        case .repeats:
            let same = ears.facts.filter { if case .repeats = $0 { true } else { false } }
                .filter { route.track == nil || $0.tracks == [route.track!] }
            return same.isEmpty ? says(L("Nobody just repeats themselves.")) : band(same)
        case .clashes:
            let rubs = ears.facts.filter { if case .clash = $0 { true } else { false } }
                .filter { route.track == nil || $0.tracks.contains(route.track!) }
            return rubs.isEmpty ? says(L("No notes clash.")) : band(rubs)

        case .other:
            if let track = route.track { return about(track, ears) }
            if route.isOpinion { return says(L("That is yours to judge. The band can say what it hears."), next: [L("What does the band think?")]) }
            return says(L("The notes can’t tell. These they can:"), next: questions)
        }
    }

    // MARK: Lines

    private static func says(_ text: String, next: [String] = []) -> Answer {
        Answer(blocks: [.says(.producer, text)], suggestions: next)
    }

    private static func lesson(_ terms: [GlossaryTerm]) -> Answer {
        guard let term = terms.first else { return says(L("The notes can’t tell. These they can:"), next: questions) }
        return Answer(blocks: [.says(.producer, term.meaning)] + (term.isHeardAtOnce ? [.lesson(term)] : []))
    }

    private static func meaning(of key: String) -> String {
        key.hasSuffix("minor") ? GlossaryTerm.minor.meaning : GlossaryTerm.major.meaning
    }

    private static func beat(_ tempo: Double) -> String {
        let bpm = "\(Int(tempo.rounded()))"
        return tempo < 80 ? L("The beat is slow, at \(bpm) BPM.") : tempo > 110 ? L("The beat is quick, at \(bpm) BPM.") : L("The beat runs at \(bpm) BPM.")
    }

    /// At most two speak in one answer.
    static func band(_ facts: [SongEars.Fact]) -> Answer {
        Answer(blocks: facts.prefix(2).map(line))
    }

    /// What an instrument says about itself: what was asked about first.
    private static func about(_ track: TrackID, _ ears: SongEars, first: (SongEars.Fact) -> Bool = { _ in true }) -> Answer {
        guard let part = ears.part(track) else {
            return Answer(blocks: [.says(.producer, L("Not playing in this song: \(track.inlineTitle)."))])
        }
        if let fact = ears.facts(about: track).first(where: first) { return Answer(blocks: [line(fact, by: track)]) }
        return Answer(blocks: [.says(.band(track), L("I play from \(formatTimecode(part.enters)) to \(formatTimecode(part.leaves))."), at: part.enters)])
    }

    /// A fact in the words of the instrument it is about, or the producer's.
    static func line(_ fact: SongEars.Fact) -> ChatBlock { line(fact, by: fact.tracks.first) }

    static func line(_ fact: SongEars.Fact, by track: TrackID?) -> ChatBlock {
        let at = fact.moment.map(formatTimecode) ?? ""
        let other = fact.tracks.first { $0 != track }?.inlineTitle ?? ""
        let text = switch fact {
        case .entersLate: L("I don’t come in until \(at).")
        case .leavesEarly: L("I play my last note at \(at).")
        case .rests(_, let range): L("I rest from \(at) to \(formatTimecode(range.upperBound)).")
        case .busiest(_, _, alone: true): L("I’m busiest at \(at), and nobody answers me.")
        case .busiest: L("I’m busiest at \(at).")
        case .repeats: L("I play nearly the same thing all the way through.")
        case .clash: L("At \(at) I clash with another part: \(other).")
        case .crowded: L("I play in the same range as another part: \(other).")
        case .fullest: L("The song is fullest at \(at).")
        case .quietest: L("The song is quietest at \(at).")
        }
        return .says(track.map(ChatSpeaker.band) ?? .producer, text, at: fact.moment)
    }
}

private extension ChatRoute {
    var needsNoSong: Bool { [.word, .help, .hearing].contains(topic) }
}
