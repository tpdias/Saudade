import Foundation

/// How far a wish is taken. Each goes in the same direction, with more moves and bigger steps.
enum ChatWay: Int, CaseIterable, Identifiable, Sendable {
    case close, further, bold
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .close: L("Close (way)")
        case .further: L("Further")
        case .bold: L("Bold")
        }
    }

    fileprivate var moves: Int { [2, 3, 5][rawValue] }
    fileprivate var amount: ChatAmount { [.little, .some, .lot][rawValue] }
}

extension ChatPlan {
    /// The changes of one way.
    func changes(_ way: ChatWay) -> [ChatChange] { ways.isEmpty ? [] : ways[way.rawValue] }
}

extension MoveBook {
    /// Three ways to one wish, from the mix and the sounds alone, so all of them can be heard at
    /// once. Nil when the song has too little left to change for three that differ.
    static func ways(to wish: String, _ themes: [ChatTheme], for model: ProjectViewModel, offered: Set<String>, taste: TalkTaste) -> ChatPlan? {
        guard let song = model.project.currentSnapshot, model.mixBlocker == nil, !themes.isEmpty else { return nil }
        let ears = SongEars(song, key: model.displayedKey, tempo: model.displayedTempo)
        let all = (moves(for: song, ears: ears, canWrite: false, canAdd: false) + sounds(for: song))
            .filter { !$0.themes.isDisjoint(with: themes) && $0.id != "no drums" }
        let moves = pick(all, for: themes, offered: offered, taste: taste, limit: ChatWay.bold.moves)
        let ways = ChatWay.allCases.map { way in
            moves.prefix(way.moves).flatMap(\.changes).map { sized($0, way.amount, in: song) }
                .filter { change in row(change, in: song).map { $0.before != $0.after } ?? false }
        }
        let mixes = [MixState(song)] + ways.map { mix(after: $0, of: song) }
        guard mixes.indices.allSatisfy({ i in !mixes[..<i].contains(mixes[i]) }) else { return nil }
        return ChatPlan(title: name(of: wish) ?? themes[0].title, moves: moves, themes: themes, ways: ways)
    }

    /// The sound of an instrument that suits a wish. Only for one that still sounds as recorded.
    private static func sounds(for song: SongSnapshot) -> [ChatMove] {
        let book: [(TrackID, String, Set<ChatTheme>)] = [
            (.piano, "Felt", [.calm, .dark]), (.piano, "Glass", [.dreamy, .bright]), (.piano, "Tape Keys", [.dusty]),
            (.guitar, "Crystal", [.bright]), (.guitar, "Old Radio", [.dusty]), (.guitar, "Muted", [.calm, .dark]),
            (.drums, "Brushed", [.calm, .dreamy, .dark]), (.drums, "Crisp", [.lively, .bright]), (.drums, "Dusty", [.dusty]),
            (.keys, "Glow", [.dreamy, .bright]), (.bass, "Round", [.calm, .dark]), (.bass, "Rubber", [.lively]),
        ]
        return book.compactMap { track, name, themes in
            guard let part = song.tracks.first(where: { $0.id == track }), !part.isMuted, !part.notes.isEmpty, part.sound == nil,
                  let sound = ReadyMadeSound.all(for: track).first(where: { $0.name == name }) else { return nil }
            return ChatMove(id: "sound \(track.rawValue)", title: ChatApplier.soundTitle(.sound, track) + ": " + sound.title,
                            changes: [ChatChange(action: .sound, track: track, direction: .set, value: name)], themes: themes)
        }
    }

    /// The change by this much; an instrument is never taken down to nearly nothing.
    private static func sized(_ change: ChatChange, _ amount: ChatAmount, in song: SongSnapshot) -> ChatChange {
        guard [.more, .less].contains(change.direction) else { return change }
        var change = change
        change.amount = amount
        if change.action == .volume, change.direction == .less, let track = change.track,
           ChatApplier.step(song.track(track).volume, change) < 0.25 { change.amount = .little }
        return change
    }

    /// What a change would do, as the card writes it once it is done; nil for one that isn't in the mix.
    static func row(_ c: ChatChange, in song: SongSnapshot) -> AppliedChange? {
        let old = MixState(song), new = mix(after: [c], of: song)
        func knob(_ label: String, _ value: (MixState) -> Double) -> AppliedChange {
            AppliedChange(action: c.action, kind: .mix, track: c.track, label: label, before: ChatApplier.pct(value(old)), after: ChatApplier.pct(value(new)))
        }
        if let id = c.track {
            guard song.hasTrack(id) else { return nil }
            func track(_ mix: MixState) -> Track { mix.tracks.first { $0.id == id }! }
            switch c.action {
            case .volume: return knob(L("\(id.title) volume")) { track($0).volume }
            case .reverb: return knob(ChatApplier.trackEffectTitle(.reverb, id)) { track($0).effects.reverb }
            case .echo: return knob(ChatApplier.trackEffectTitle(.echo, id)) { track($0).effects.echo }
            case .sound:
                func name(_ mix: MixState) -> String { (track(mix).sound ?? TrackSound()).title(for: id) }
                return AppliedChange(action: .sound, kind: .mix, track: id, label: ChatApplier.soundTitle(.sound, id), before: name(old), after: name(new))
            default: return nil
            }
        }
        switch c.action {
        case .warmth: return knob(ChatApplier.effectTitle(.warmth)) { $0.effects.warmth }
        case .reverb: return knob(ChatApplier.effectTitle(.reverb)) { $0.effects.reverb }
        case .tape: return knob(ChatApplier.effectTitle(.tape)) { $0.effects.tape }
        case .vinyl: return knob(ChatApplier.effectTitle(.vinyl)) { $0.effects.vinyl }
        case .wobble: return knob(ChatApplier.effectTitle(.wobble)) { $0.effects.wobble }
        case .pump: return knob(ChatApplier.effectTitle(.pump)) { $0.effects.pump }
        case .background:
            return AppliedChange(action: .background, kind: .mix, label: L("Background"),
                                 before: old.effects.background.ambience.title, after: new.effects.background.ambience.title)
        default: return nil
        }
    }

    // MARK: Whether a wish is one to try out, and its name

    /// It says what the song should feel like, not what is wrong with it or wanted from it.
    static func isFeeling(_ message: String) -> Bool {
        let text = OfflineIdeas.fold(message)
        guard !OfflineChat.has(ChatSort.advice, in: text) else { return false }
        return OfflineChat.has(ChatSort.feeling + leads.map(OfflineIdeas.fold), in: text)
            || OfflineChat.has(["give it", "make it"], in: text) && OfflineChat.has(["feeling", "mood"], in: text)
    }

    /// Words a feeling follows.
    private static let leads = ["feel like", "feels like", "sound like", "sounds like", "vibe of", "atmosphere of", "klingen wie", "klingt wie", "stimmung von", "gefühl von",
                                "suene a", "suene como", "ambiente de", "sensación de", "sonne comme", "ambiance de", "suoni come", "atmosfera di", "soe como", "clima de", "sensação de"]

    /// "Make it feel like Lisbon at night": "Lisbon at night".
    static func name(of wish: String) -> String? {
        let ends = leads.compactMap { wish.range(of: $0 + " ", options: [.caseInsensitive, .diacriticInsensitive])?.upperBound }
        guard let start = ends.max() else { return nil }
        var name = wish[start...].trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        for article in ["a ", "an ", "the "] where name.lowercased().hasPrefix(article) { name = String(name.dropFirst(article.count)); break }
        guard (3...36).contains(name.count), let first = name.first else { return nil }
        return first.uppercased() + name.dropFirst()
    }
}
