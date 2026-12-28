import Foundation
import FoundationModels

/// Where a wish for the whole song points.
enum ChatTheme: String, CaseIterable, Sendable {
    case calm, lively, dark, bright, dreamy, dusty, fuller, simpler

    var title: String {
        switch self {
        case .calm: L("Calm it down")
        case .lively: L("Wake it up")
        case .dark: L("After dark")
        case .bright: L("Let the light in")
        case .dreamy: L("Drift off")
        case .dusty: L("Dust it off")
        case .fuller: L("Open it up")
        case .simpler: L("Less is more")
        }
    }

    /// The themes a wish names, most fitting first; empty when its words don't say.
    static func named(in message: String) -> [ChatTheme] {
        let text = OfflineIdeas.fold(message)
        return allCases.filter { OfflineChat.has($0.words, in: text) }
    }

    private var words: [String] {
        typealias L = OfflineIdeas.Lexicon
        return switch self {
        case .simpler: ["too much", "too many", "too busy", "messy", "cluttered", "crowded", "zu viel", "uberladen", "demasiad", "recargad", "trop", "charge",
                        "troppo", "confus", "demais", "carregad", "太多", "太满", "太乱"]
        case .fuller: ["missing", "empty", "too thin", "so thin", "sounds thin", "flat", "bare", "fehlt", "leer", "dunn", "falta", "vacia", "manque", "vide", "plat", "manca", "vuot", "vazi",
                       "缺", "少了", "空"]
        case .lively: L.lively + ["boring", "dull", "more life", "energy", "happi", "cheer", "langweilig", "spannend", "interessant", "aburrid", "energia", "ennuyeu", "energie",
                                  "noios", "chat", "vida", "无聊", "活力"]
        case .dreamy: ["dream", "float", "space", "ethereal", "traum", "sueno", "sonad", "reve", "sogn", "sonh", "梦", "飘"]
        case .dusty: ["dust", "old", "vintage", "retro", "nostalg", "cassette", "alt", "viej", "antigu", "vieux", "ancien", "vecchi", "antic", "velh", "旧", "复古", "怀旧"]
        case .dark: L.dark + ["3am", "3 am", "midnight", "late"]
        case .bright: L.bright + ["beach", "strand", "playa", "plage", "spiaggia", "praia", "海滩"]
        case .calm: L.calm + L.sleepy + ["rain", "regen", "lluvia", "pluie", "pioggia", "chuva", "雨"]
        }
    }
}

/// One ready thing to do to a song: only what the app can really do, offered only when it would
/// make a difference in this one.
struct ChatMove: Equatable, Identifiable, Sendable {
    /// Its name in the book; never shown.
    var id: String
    var title: String
    var changes: [ChatChange]
    var themes: Set<ChatTheme>
    /// It answers something heard in the notes.
    var isHeard = false
    /// What was heard, when one remark says it.
    var fact: SongEars.Fact? = nil
    /// Like changes this person tends to keep.
    var isLiked = false

    /// New notes have to be written for it.
    var writes: Bool { changes.contains { [.rewrite, .addTrack, .extend].contains($0.action) } }
}

@MainActor
enum MoveBook {
    /// Every move that would change this song, from its notes and its mix.
    static func moves(for song: SongSnapshot, ears: SongEars, canWrite: Bool, canAdd: Bool) -> [ChatMove] {
        var out: [ChatMove] = []
        func add(_ id: String, _ title: String, _ themes: Set<ChatTheme>, isHeard: Bool = false, fact: SongEars.Fact? = nil, if fits: Bool = true, _ changes: ChatChange...) {
            guard fits else { return }
            out.append(ChatMove(id: id, title: title, changes: changes, themes: themes, isHeard: isHeard, fact: fact))
        }
        func part(_ id: TrackID) -> Track? { song.tracks.first { $0.id == id && !$0.isMuted && !$0.notes.isEmpty } }
        let mix = song.effects

        // The mix: heard at once.
        if let drums = part(.drums) {
            add("softer drums", L("Softer drums"), [.calm, .simpler, .dreamy, .dark], if: drums.volume > 0.4, ChatChange(action: .volume, track: .drums, direction: .less))
            add("no drums", L("Drop the drums"), [.simpler], ChatChange(action: .mute, track: .drums, direction: .off))
        }
        if let bass = part(.bass) {
            add("louder bass", L("Louder bass"), [.fuller, .lively], if: bass.volume < 0.75, ChatChange(action: .volume, track: .bass, direction: .more))
        }
        if let piano = part(.piano) {
            add("piano room", L("More room on the piano"), [.dreamy, .calm, .fuller], if: piano.effects.reverb < 0.5,
                ChatChange(action: .reverb, track: .piano, direction: .more))
        }
        if let guitar = part(.guitar) {
            add("guitar echo", L("Echo on the guitar"), [.dreamy, .fuller], if: guitar.effects.echo < 0.35,
                ChatChange(action: .echo, track: .guitar, direction: .more))
        }
        if mix.background.isOn {
            add("no background", L("No background sound"), [.simpler], ChatChange(action: .background, direction: .off))
        } else {
            add("rain", L("Add rain"), [.calm, .dark, .dreamy], ChatChange(action: .background, direction: .set, value: Ambience.rain.rawValue))
            add("ocean", L("Add ocean waves"), [.bright], ChatChange(action: .background, direction: .set, value: Ambience.ocean.rawValue))
        }
        add("warmer", L("Warmer"), [.calm, .dark, .dusty], if: mix.warmth < 0.8, ChatChange(action: .warmth, direction: .more))
        add("brighter", L("Brighter"), [.bright, .lively], if: mix.warmth > 0.25, ChatChange(action: .warmth, direction: .less))
        add("more reverb", L("More reverb"), [.dreamy], if: mix.reverb < 0.6, ChatChange(action: .reverb, direction: .more))
        add("more tape", L("More tape"), [.dusty, .dark], if: mix.tape < 0.5, ChatChange(action: .tape, direction: .more))
        add("more vinyl", L("More vinyl"), [.dusty], if: mix.vinyl < 0.6, ChatChange(action: .vinyl, direction: .more))
        add("less vinyl", L("Less vinyl"), [.bright, .simpler], if: mix.vinyl > 0.3, ChatChange(action: .vinyl, direction: .less))
        add("more wobble", L("More wobble"), [.dusty, .dreamy, .dark], if: mix.wobble < 0.4, ChatChange(action: .wobble, direction: .more))
        add("more pump", L("More pump"), [.lively], if: mix.pump < 0.4 && part(.drums) != nil, ChatChange(action: .pump, direction: .more))
        if let pair = ears.facts.lazy.compactMap({ fact -> TrackID? in if case .crowded(_, let b) = fact { b } else { nil } }).first {
            add("uncrowd", L("Softer, to make room: \(pair.inlineTitle)"), [.simpler], isHeard: true, ChatChange(action: .volume, track: pair, direction: .less))
        }

        // New notes: these take a while.
        guard canWrite else { return out }
        func isFree(_ id: TrackID) -> Bool { !song.track(id).isLocked }
        for fact in ears.facts {
            switch fact {
            case .repeats(let track) where isFree(track):
                add("vary \(track.rawValue)", L("New notes: \(track.inlineTitle)"), [.lively, .fuller], isHeard: true, fact: fact, ChatChange(action: .rewrite, track: track, direction: .set))
            case .clash(let a, let b, _):
                // The part that gives way, as when the app arranges a take.
                guard let track = [a, b].filter(isFree).max(by: { Tidy.rank($0) < Tidy.rank($1) }) else { continue }
                add("unclash \(track.rawValue)", L("New notes: \(track.inlineTitle)"), [.simpler, .calm], isHeard: true, fact: fact,
                    ChatChange(action: .rewrite, track: track, direction: .set))
            case .busiest(let track, _, _) where isFree(track):
                add("calm \(track.rawValue)", L("Calmer notes: \(track.inlineTitle)"), [.simpler, .calm], isHeard: true, fact: fact,
                    ChatChange(action: .busyness, track: track, direction: .less), ChatChange(action: .rewrite, track: track, direction: .set))
            default: break
            }
        }
        guard canAdd else { return out }
        /// Someone to answer a part that is busy on its own.
        let isLonely = ears.facts.contains { if case .busiest(_, _, alone: true) = $0 { true } else { false } }
        add("add vibes", L("Add vibes"), [.fuller, .dreamy, .bright], isHeard: isLonely, if: !song.hasTrack(.vibes), ChatChange(action: .addTrack, track: .vibes, direction: .set))
        add("add keys", L("Add keys"), [.fuller, .calm, .dark], if: !song.hasTrack(.keys), ChatChange(action: .addTrack, track: .keys, direction: .set))
        add("add lead", L("Add a lead"), [.fuller, .lively], if: !song.hasTrack(.lead), ChatChange(action: .addTrack, track: .lead, direction: .set))
        add("longer", L("Make it longer"), [.fuller], if: song.lengthSeconds < 120, ChatChange(action: .extend, direction: .set))
        return out
    }

    /// The three (or `limit`) that fit the wish best. At most one writes new notes, and it comes last: the others
    /// are heard while it is written. Moves offered before come back only when little else is left.
    static func pick(_ moves: [ChatMove], for themes: [ChatTheme], offered: Set<String> = [], taste: TalkTaste? = nil, limit: Int = 3) -> [ChatMove] {
        func score(_ move: ChatMove) -> Double {
            var points = move.isHeard ? 1.0 : 0
            for (i, theme) in themes.prefix(2).enumerated() where move.themes.contains(theme) { points += i == 0 ? 3 : 2 }
            // Enough to choose between moves that fit, not to push one that doesn't.
            if let leaning = taste?.leaning(move) { points += leaning > 0 ? 1.5 : leaning < 0 ? -3 : 0 }
            return offered.contains(move.id) ? points - 4 : points
        }
        // Without a theme, only what the notes ask for and gentle changes: nothing drops out.
        let fitting = themes.isEmpty ? moves.filter { $0.id != "no drums" } : moves
        let ranked = fitting.enumerated().sorted { (-score($0.element), $0.offset) < (-score($1.element), $1.offset) }.map(\.element)
        var out: [ChatMove] = []
        for move in ranked where out.count < limit {
            if move.writes, out.contains(where: \.writes) { continue }
            // Not two moves on the same thing ("Softer drums" and "Drop the drums").
            if out.contains(where: { $0.touches.intersection(move.touches).isEmpty == false }) { continue }
            out.append(move)
        }
        for i in out.indices { out[i].isLiked = (taste?.leaning(out[i]) ?? 0) > 0 }
        return out.filter { !$0.writes } + out.filter(\.writes)
    }

    /// The song's mix after these moves, to hear before anything is changed. New notes can't be.
    static func mix(after moves: [ChatMove], of song: SongSnapshot) -> MixState { mix(after: moves.flatMap(\.changes), of: song) }

    static func mix(after changes: [ChatChange], of song: SongSnapshot) -> MixState {
        var song = song
        for c in changes {
            if let id = c.track {
                guard let i = song.tracks.firstIndex(where: { $0.id == id }) else { continue }
                switch c.action {
                case .volume: song.tracks[i].volume = ChatApplier.step(song.tracks[i].volume, c)
                case .mute: song.tracks[i].isMuted = true
                case .reverb: song.tracks[i].effects.reverb = ChatApplier.step(song.tracks[i].effects.reverb, c)
                case .echo: song.tracks[i].effects.echo = ChatApplier.step(song.tracks[i].effects.echo, c)
                case .sound:
                    if case .readyMade(let sound)? = ChatApplier.sound(c.value ?? "", for: id) { song.tracks[i].sound = TrackSound(sound) }
                default: break
                }
            } else {
                switch c.action {
                case .warmth: song.effects.warmth = ChatApplier.step(song.effects.warmth, c)
                case .reverb: song.effects.reverb = ChatApplier.step(song.effects.reverb, c)
                case .tape: song.effects.tape = ChatApplier.step(song.effects.tape, c)
                case .vinyl: song.effects.vinyl = ChatApplier.step(song.effects.vinyl, c)
                case .wobble: song.effects.wobble = ChatApplier.step(song.effects.wobble, c)
                case .pump: song.effects.pump = ChatApplier.step(song.effects.pump, c)
                case .background:
                    let ambience = c.value.flatMap(Ambience.init(rawValue:)) ?? .none
                    song.effects.background.ambience = ambience
                    if ambience != .none, song.effects.background.level <= 0 { song.effects.background.level = 0.5 }
                default: break
                }
            }
        }
        return MixState(song)
    }
}

private extension ChatMove {
    var touches: Set<String> {
        Set(changes.map { ChatMove.touch($0.action, $0.track) })
    }
    static func touch(_ action: ChatAction, _ track: TrackID?) -> String {
        "\(track?.rawValue ?? "song") \([.volume, .mute, .unmute].contains(action) ? "level" : action.rawValue)"
    }
}

/// What the producer proposes: up to three moves to tick, done together and taken back together.
struct ChatPlan: Equatable, Sendable {
    enum State: Equatable, Sendable { case offered, done, declined }
    var title: String
    var moves: [ChatMove]
    /// Where the wish pointed.
    var themes: [ChatTheme] = []
    var skipped: Set<String> = []
    var state: State = .offered
    /// The same wish taken three ways (`ChatWay`), instead of moves to tick; empty for a plan.
    var ways: [[ChatChange]] = []
    /// The way being heard; nil for the song as it is.
    var way: ChatWay?

    /// What it does when it is said yes to.
    var changes: [ChatChange] { ways.isEmpty ? chosen.flatMap(\.changes) : way.map { ways[$0.rawValue] } ?? [] }
    var chosen: [ChatMove] { moves.filter { !skipped.contains($0.id) } }
}

extension MoveBook {
    struct Proposal: Equatable {
        var said: [ChatBlock]
        var plan: ChatPlan?
    }

    /// What the band has to say, and a plan. Two of them speak at most.
    static func propose(_ themes: [ChatTheme], for model: ProjectViewModel, offered: Set<String>, writes: Bool, taste: TalkTaste) -> Proposal {
        guard let song = model.project.currentSnapshot else {
            return Proposal(said: [.says(.producer, L("Write a take first, and the band can talk about it."))])
        }
        if let why = model.mixBlocker { return Proposal(said: [.says(.producer, why)]) }
        let isOffline = if case .offline = model.status { true } else { false }
        let ears = SongEars(song, key: model.displayedKey, tempo: model.displayedTempo)
        let moves = pick(MoveBook.moves(for: song, ears: ears, canWrite: writes && !isOffline, canAdd: model.canChangeTracks), for: themes, offered: offered, taste: taste)
        guard !moves.isEmpty else { return Proposal(said: [.says(.producer, L("Nothing to add. It works as it is."))]) }

        let speakers = remarks(ears)
        let intro = switch speakers.count {
        case 0: L("Here is an idea.")
        case 1: L("One of the band has something to say.")
        default: L("Two of the band have something to say.")
        }
        return Proposal(said: [.says(.producer, intro)] + speakers.map { ChatAnswers.line($0) },
                        plan: ChatPlan(title: themes.first?.title ?? L("Three small moves"), moves: moves, themes: themes))
    }

    /// What could follow a change: two moves on something else, heard at once, in the same direction.
    static func next(after made: [AppliedChange], for model: ProjectViewModel, offered: Set<String>, taste: TalkTaste) -> [ChatMove] {
        guard let song = model.project.currentSnapshot else { return [] }
        let ears = SongEars(song, key: model.displayedKey, tempo: model.displayedTempo)
        let all = moves(for: song, ears: ears, canWrite: false, canAdd: false)
        let taken = Set(made.map { ChatMove.touch($0.action, $0.track) })
        // Where the change pointed, told by the moves that do the same.
        let like = Self.like(made, in: song)
        let themes = ChatTheme.allCases.filter(like.contains)
        let left = all.filter { $0.touches.isDisjoint(with: taken) && $0.id != "no drums" && !$0.isHeard && !offered.contains($0.id) }
        let fitting = left.filter { !$0.themes.isDisjoint(with: themes) }
        return Array(pick(fitting.isEmpty ? left : fitting, for: themes, taste: taste).prefix(2))
    }

    private static func like(_ made: [AppliedChange], in song: SongSnapshot) -> Set<ChatTheme> {
        guard let change = made.first else { return [] }
        let isLess = change.steps.map { $0.to < $0.from } ?? (change.asked?.direction == .less || change.action == .mute)
        return switch (change.action, isLess) {
        case (.volume, true), (.mute, _), (.tempo, true), (.busyness, true): [.calm]
        case (.volume, false), (.tempo, false), (.busyness, false), (.pump, false): [.lively, .fuller]
        case (.warmth, false): [.dark]
        case (.warmth, true): [.bright]
        case (.reverb, false), (.echo, false), (.noteLength, false): [.dreamy]
        case (.vinyl, false), (.tape, false), (.wobble, false), (.grit, false): [.dusty]
        case (.background, _): [.calm]
        default: []
        }
    }

    /// "Same for the bass": the instrument that goes with the one just changed.
    static func sameFor(_ made: [AppliedChange], before: [AppliedChange], in song: SongSnapshot) -> String? {
        guard made.count == 1, let change = made.first, let track = change.track, change.kind == .mix,
              change.asked.map({ $0.action != .rewrite }) ?? (change.steps != nil && change.action.soundControl == nil) else { return nil }
        let partner: [TrackID: TrackID] = [.drums: .bass, .bass: .drums, .piano: .guitar, .guitar: .piano, .keys: .piano, .lead: .vibes, .vibes: .lead]
        let done = Set(before.filter { $0.action == change.action }.compactMap(\.track) + [track])
        let playing = song.tracks.filter { t in
            !t.isMuted && !done.contains(t.id) && !(change.asked?.part.map { NoteEditing.notes(t.notes, in: $0) } ?? t.notes).isEmpty
        }.map(\.id)
        guard let other = playing.first(where: { $0 == partner[track] }) ?? playing.first else { return nil }
        return L("Same for the \(other.inlineTitle)")
    }

    /// Another move in place of those left out, on something else than the ones that stay.
    static func instead(of gone: [ChatMove], in plan: ChatPlan, for model: ProjectViewModel, offered: Set<String>, writes: Bool, taste: TalkTaste) -> ChatMove? {
        guard let song = model.project.currentSnapshot, model.mixBlocker == nil else { return nil }
        let isOffline = if case .offline = model.status { true } else { false }
        let ears = SongEars(song, key: model.displayedKey, tempo: model.displayedTempo)
        let taken = plan.moves.reduce(into: Set<String>()) { $0.formUnion($1.touches) }
        let left = moves(for: song, ears: ears, canWrite: writes && !isOffline && !plan.moves.contains { $0.writes && !gone.contains($0) }, canAdd: model.canChangeTracks)
            .filter { !offered.contains($0.id) && $0.touches.isDisjoint(with: taken)
                && (plan.themes.isEmpty || !$0.themes.isDisjoint(with: plan.themes)) }
        return pick(left, for: plan.themes, taste: taste).first
    }

    /// The remarks worth making, those that point at something to do first.
    static func remarks(_ ears: SongEars, limit: Int = 2, perTrack: Int = 1) -> [SongEars.Fact] {
        func weight(_ fact: SongEars.Fact) -> Int {
            switch fact {
            case .clash: 0
            case .busiest(_, _, alone: true): 1
            case .repeats: 2
            case .crowded: 3
            case .entersLate: 4
            case .rests: 5
            case .leavesEarly: 6
            case .busiest: 7
            case .fullest, .quietest: 9
            }
        }
        var out: [SongEars.Fact] = []
        for fact in ears.facts.filter({ weight($0) < 9 }).enumerated().sorted(by: { (weight($0.element), $0.offset) < (weight($1.element), $1.offset) }).map(\.element)
        where out.count < limit && out.count(where: { $0.tracks.first == fact.tracks.first }) < perTrack {
            out.append(fact)
        }
        return out
    }
}

/// The model's part in a plan: only what the wish feels like. The app picks the moves.
@Generable struct ModelChatTheme {
    @Guide(.anyOf(ChatTheme.allCases.map(\.rawValue))) var theme: String

    static let instructions = """
        Say where a wish for an instrumental song points.
        calm: softer, sleepy, restful. lively: more energy, less boring. dark: night, sad, moody. \
        bright: sunny, hopeful, the sea. dreamy: floating, far away. dusty: old, nostalgic, worn. \
        fuller: something is missing, empty, bigger. simpler: too much, messy, crowded.
        """
}
