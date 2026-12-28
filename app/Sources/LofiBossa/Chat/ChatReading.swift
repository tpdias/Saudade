import Foundation

/// A message read clause by clause from its words. What they say completely can be done at once;
/// only the rest needs the language model.
struct ChatReading: Equatable {
    var changes: [ChatChange] = []
    /// The clauses the words don't cover, as they were written; empty when nothing is left.
    var rest: [String] = []
    var isComplete: Bool { rest.isEmpty && !changes.isEmpty }

    /// Nothing for a question, or for a message nothing in which is plain.
    /// `inPart`: about one part of the song, where "softer" can be the whole band.
    init(_ message: String, inPart: Bool = false) {
        guard !ChatSort.isQuestion(message) else { rest = [message]; return }
        let clauses = OfflineChat.clauses(of: message)
        // Read together, so "softer drums and bass" is about both.
        let read = OfflineChat.changes(in: clauses.map(OfflineIdeas.fold))
        for (clause, found) in zip(clauses, read) {
            if !found.isEmpty, found.allSatisfy({ !$0.lacksTrack || inPart && $0.action == .volume }), Self.covers(clause, found) {
                changes += found.filter { !changes.contains($0) }
            } else { rest.append(clause) }
        }
        // More than a card holds: the whole of it is for the model to weigh.
        if changes.count > 4 { changes = []; rest = [message] }
    }

    /// Whether the clause says these changes and nothing else.
    private static func covers(_ clause: String, _ changes: [ChatChange]) -> Bool {
        typealias W = OfflineChat.Words
        var known = W.more + W.less + W.little + W.lot + W.tooMuch + W.no + W.add + W.remove
        // "The melody" can be anyone's.
        known += W.track.values.flatMap { $0 }.filter { !OfflineIdeas.fold($0).hasPrefix("melod") && $0 != "旋律" }
        for change in changes {
            if let band = change.bandSound {
                known += W.band + W.synth + W.natural + [band.name, band.title].flatMap { OfflineIdeas.fold($0).split(separator: " ").map(String.init) }
                continue
            }
            guard let own = words(of: change.action) else { return false }
            known += own
        }
        // Short words only whole: "no" isn't "not".
        return ChatFollowUp.Text(clause).isMadeOf(known + fillers, stems: known.filter { !$0.contains(" ") && ($0.count >= 4 || $0 == "pad" || ChatFollowUp.Text.isHan($0)) })
    }

    /// The words a change is asked for with; nil when they can't say it exactly (a sound by its name, a key).
    private static func words(of action: ChatAction) -> [String]? {
        typealias W = OfflineChat.Words
        return switch action {
        case .volume: W.louder + W.softer + W.tooLoud + W.tooQuiet
        case .mute: W.mute
        case .unmute: W.unmute
        case .tempo: W.faster + W.slower
        case .busyness: W.busier + W.calmer
        case .warmth: W.warmer + W.brighter
        case .vinyl: W.vinyl
        case .tape: W.tape
        case .wobble: W.wobble
        case .reverb: W.reverb
        case .echo: W.echo
        case .background: W.ambience.flatMap(\.words) + W.silence
        case .start: W.softerStart + W.sharperStart
        case .fade: W.longerFade + W.shorterFade
        case .punch: W.punch
        case .shimmer: W.shimmer
        case .tremble: W.tremble
        case .width: W.wider + W.narrower
        case .low: W.lows
        case .high: W.highs
        case .rewrite: W.rewrite
        case .extend: W.longer
        case .newTake: W.newTake
        case .addTrack, .removeTrack: []
        default: nil
        }
    }

    /// Words that carry a request and say nothing about it. Folded.
    private static let fillers = [
        "turn", "up", "down", "put", "some", "give", "get", "sound", "song", "music", "track", "everything", "whole", "again", "from", "id", "would", "like", "want", "lets", "us", "my", "me", "by", "at",
        "schalt", "dreh", "leg", "gib", "etwas", "den", "ganze", "stuck", "musik", "spiel", "will", "mochte", "wieder", "mir",
        "pon", "sube", "baja", "haz", "toda", "todo", "cancion", "musica", "quiero", "dale", "del", "algo", "sonido",
        "mets", "met", "rends", "fais", "morceau", "musique", "chanson", "toute", "tout", "veux", "voudrais", "des", "bruit", "la", "un",
        "metti", "rendi", "fai", "brano", "canzone", "tutto", "tutta", "voglio", "vorrei", "dei", "del", "suono", "un",
        "poe", "bota", "deixa", "faz", "musica", "toda", "todo", "quero", "som", "da", "do", "das", "dos",
        "让", "一下", "些", "声音", "声", "歌", "音乐", "要", "想", "来", "整首", "更", "变",
    ]
}

extension ChatChange {
    /// What it would do, for the line above the field: "Drums, softer", "Bass 0:50–1:00, softer".
    @MainActor
    func words(in model: ProjectViewModel) -> String {
        let isLess = direction == .less || direction == .off
        func way(_ more: String, _ less: String) -> String {
            // Adjectives after a comma: small letters, in German too.
            let word = isLess ? less : more
            return word.lowercased(with: .current)
        }
        if let bandSound { return L("\(L("Whole band")), \(bandSound.title)") }
        var name = track?.title ?? ""
        let how: String
        switch action {
        case .volume:
            how = switch (isLess, amount) {
            case (true, .little): way("", L("A little softer"))
            case (true, .some): way("", L("Softer"))
            case (true, .lot): way("", L("Much softer"))
            case (false, .little): way(L("A little louder"), "")
            case (false, .some): way(L("Louder"), "")
            case (false, .lot): way(L("Much louder"), "")
            }
        case .mute: how = L("Silent").lowercased(with: .current)
        case .unmute: how = L("On").lowercased(with: .current)
        case .removeTrack: how = L("Removed").lowercased(with: .current)
        case .rewrite: how = L("New notes")
        case .addTrack: return L("Adding \(track?.inlineTitle ?? "")")
        case .tempo: name = L("Tempo"); how = way(L("Faster"), L("Slower"))
        case .background: name = L("Background"); how = direction == .off ? Ambience.none.title : value.flatMap(Ambience.init(rawValue:))?.title ?? way(L("More (change)"), L("Less (change)"))
        case .extend: return L("Make it longer")
        case .newTake: return L("New take")
        default:
            name = track.map { action.isTrackEffect ? ChatApplier.trackEffectTitle(action, $0) : action == .busyness ? L("\($0.title) busyness") : ChatApplier.soundTitle(action, $0) }
                ?? (action == .busyness ? L("Busyness") : ChatApplier.effectTitle(action))
            how = direction == .off ? L("Off").lowercased(with: .current) : way(L("More (change)"), L("Less (change)"))
        }
        if let part { name = (track?.title ?? L("Whole band")) + " " + model.label(part) }
        return L("\(name), \(how)")
    }
}

private extension ChatAction {
    var isTrackEffect: Bool { [.warmth, .reverb, .echo, .grit].contains(self) }
}
