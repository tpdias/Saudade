import Foundation

/// A message that only makes sense after the last one: "a bit more", "too much", "the bass too".
enum ChatFollowUp: Equatable, Sendable {
    case more(little: Bool), tooMuch, putBack
    /// The last change, on other instruments.
    case same([TrackID])
    /// Steps of the offered plan, by position: only these, or all but these.
    case pick([Int], keep: Bool)
    case yes, no
    case whatChanged, why
    /// "Hmm": neither yes nor no.
    case unsure

    /// What the message can point back to.
    struct Context {
        /// Tracks the last change was made on.
        var tracks: Set<TrackID> = []
        var hasChange = false
        /// The moves of a plan that waits for an answer.
        var plan: [ChatMove] = []
        /// They are three ways to one wish, not moves to tick.
        var hasWays = false
        /// A question that waits for a tap ("Add the lead?").
        var isAsked = false
    }

    // MARK: Reading the words

    static func byWords(_ message: String, after context: Context) -> ChatFollowUp? {
        let text = Text(message)
        guard !text.words.isEmpty, text.words.count <= 12 else { return nil }
        if text.isOnly(Words.unsure) { return .unsure }
        if text.has(Words.whatChanged) { return .whatChanged }
        guard context.hasChange || !context.plan.isEmpty || context.isAsked else { return nil }
        if text.has(Words.why) || text.isOnly(Words.whyAlone) { return .why }

        if !context.plan.isEmpty || context.isAsked {
            if text.isOnly(Words.yes) { return .yes }
            if text.isOnly(Words.no) { return .no }
        }
        if context.hasWays {
            // "Bold", "the second one": one of the three ways.
            if let way = ChatWay.allCases.first(where: { text.isOnly([$0.title], besides: Words.choose + Words.only) }) { return .pick([way.rawValue], keep: true) }
            let three = ChatWay.allCases.map { ChatMove(id: $0.title, title: $0.title, changes: [], themes: []) }
            if case .pick(let steps, keep: true)? = pick(text, from: three), steps.count == 1 { return .pick(steps, keep: true) }
        } else if !context.plan.isEmpty, let pick = pick(text, from: context.plan) { return pick }

        let named = TrackID.allCases.filter { OfflineChat.has(OfflineChat.Words.track[$0] ?? [], in: text.folded) }
        // What names a change of its own is that change ("a bit more reverb", "undo and add rain").
        guard OfflineChat.changes(from: message)?.allSatisfy({ $0.action == .undo || $0.action.needsTrack && $0.track == nil }) != false else { return nil }
        if Set(named).isSubset(of: context.tracks), !(ChatSort.isQuestion(message) && ChatHelp.asked(in: message) == .undo), text.has(Words.putBack) { return .putBack }
        guard context.hasChange, !text.has(Words.stop) else { return nil }

        let own = named.filter(context.tracks.contains).flatMap { OfflineChat.Words.track[$0] ?? [] }
        let others = named.filter { !context.tracks.contains($0) }
        if others.isEmpty {
            // "Less drums" is about the drums, not about the last step.
            if text.isOnly(named.isEmpty ? Words.tooMuch + Words.less : Words.tooMuch, besides: own) { return .tooMuch }
            if named.isEmpty, text.isOnly(Words.more) { return .more(little: text.has(Words.little)) }
        } else if !ChatSort.isQuestion(message) {
            let names = others.flatMap { OfflineChat.Words.track[$0] ?? [] }
            if text.has(Words.same) || text.isOnly(Words.also, besides: names) { return .same(others) }
        }
        return nil
    }

    private static func pick(_ text: Text, from moves: [ChatMove]) -> ChatFollowUp? {
        guard !text.has(Words.sections), !ChatSort.isQuestion(text.folded) else { return nil }
        var found = Set<Int>()
        for (i, stems) in Words.ordinals.enumerated() where i < moves.count && text.hasStem(stems) { found.insert(i) }
        if text.hasStem(Words.last) { found.insert(moves.count - 1) }
        let refuses = text.has(Words.refuse)
        if !found.isEmpty {
            if refuses { return .pick(found.sorted(), keep: false) }
            return text.isOnly(Words.choose + Words.only, besides: Words.ordinals.flatMap { $0 } + Words.last) ? .pick(found.sorted(), keep: true) : nil
        }
        // By what it does: "not the rain".
        guard refuses else { return nil }
        for (i, move) in moves.enumerated() {
            let title = Text(move.title).words.filter { $0.count >= 4 || Text.isHan($0) }
            let names = move.changes.compactMap(\.track).flatMap { OfflineChat.Words.track[$0] ?? [] }
            if text.hasStem(title + names.map(OfflineIdeas.fold)) { found.insert(i) }
        }
        return found.isEmpty || found.count == moves.count ? nil : .pick(found.sorted(), keep: false)
    }

    /// A message as plain words: lower case, no accents, apostrophes or punctuation.
    struct Text {
        let folded: String
        let words: [String]
        private let spaced: String

        init(_ message: String) {
            folded = OfflineIdeas.fold(message)
            words = Self.plain(folded).split(separator: " ").map(String.init)
            spaced = " " + words.joined(separator: " ") + " "
        }

        private static func plain(_ text: String) -> String {
            String(text.filter { !"'’‘".contains($0) }.map { $0.isLetter || $0.isNumber ? $0 : " " })
        }
        static func isHan(_ text: String) -> Bool { text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } }
        private static func find(_ phrase: String) -> String {
            let phrase = plain(OfflineIdeas.fold(phrase))
            return isHan(phrase) ? phrase : " \(phrase) "
        }

        /// Whole words, wherever they stand.
        func has(_ phrases: [String]) -> Bool { phrases.contains { spaced.contains(Self.find($0)) } }
        func hasStem(_ stems: [String]) -> Bool {
            stems.contains { stem in Self.isHan(stem) ? folded.contains(stem) : words.contains { stem.count == 1 ? $0 == stem : $0.hasPrefix(stem) } }
        }
        /// One of these and nothing else but small words, and `besides` (which match by their start).
        func isOnly(_ phrases: [String], besides stems: [String] = []) -> Bool {
            has(phrases) && isMadeOf(phrases, stems: stems)
        }
        /// Nothing but these phrases, words that start like `stems`, and small words.
        func isMadeOf(_ phrases: [String], stems: [String]) -> Bool {
            var left = spaced
            for phrase in phrases.sorted(by: { $0.count > $1.count }) { left = left.replacingOccurrences(of: Self.find(phrase), with: " ") }
            let stems = stems.map(OfflineIdeas.fold)
            for stem in stems + Words.smallHan where Self.isHan(stem) { left = left.replacingOccurrences(of: stem, with: " ") }
            return left.split(separator: " ").allSatisfy { word in
                Words.small.contains(String(word)) || stems.contains { word.hasPrefix($0) }
            }
        }
    }

    // Folded: lower case, no accents.
    private enum Words {
        static let more = ["more", "bit more", "even more", "some more", "not enough", "further", "keep going", "keep pushing", "again", "barely hear a difference", "barely hear it", "cant hear a difference", "cant hear it", "no difference",
                           "mehr", "noch mehr", "nicht genug", "weiter", "nochmal", "mas", "no es suficiente", "no basta", "otra vez", "sigue",
                           "plus", "encore", "pas assez", "davantage", "piu", "ancora", "di piu", "non basta", "mais", "nao e suficiente", "de novo",
                           "更多", "多一点", "多一些", "再多", "再来", "还不够", "不够", "继续"]
        static let tooMuch = ["too much", "too far", "not that much", "not so much", "halfway", "half way", "tone it down", "overdone", "extreme", "too extreme", "too strong",
                              "zu viel", "zu stark", "zu weit", "nicht so viel", "demasiado", "no tanto", "te pasaste",
                              "trop", "pas autant", "troppo", "non cosi tanto", "demais", "nem tanto", "exagerado", "exagerou",
                              "太多", "太过", "过头", "没那么多"]
        static let less = ["less", "bit less", "weniger", "menos", "moins", "meno", "少一点"]
        static let putBack = ["put it back", "put that back", "put them back", "put this back", "undo", "undo that", "take that back", "take it back", "go back", "revert",
                              "as it was", "how it was", "like before", "like it was", "back to before", "better before", "liked it before", "preferred it", "never mind", "nevermind", "lieber nicht", "esquece isso", "deixa pra la", "olvidalo", "laisse tomber", "lascia stare",
                              "ruckgangig", "wie vorher", "wie es war", "war besser", "zuruck", "como estaba", "como antes", "deshazlo", "deshacer", "vuelve atras", "mejor antes",
                              "comme avant", "comme cetait", "remets", "annule", "reviens en arriere", "mieux avant", "come prima", "comera", "annulla", "torna indietro",
                              "meglio prima", "como estava", "desfaz", "desfaz isso", "desfazer", "volta atras", "volta", "melhor antes",
                              "改回", "恢复", "撤销", "还原", "回到之前", "之前的好", "原来的好"]
        static let same = ["the same", "same thing", "same for", "same with", "same on", "dasselbe", "das gleiche", "das selbe", "lo mismo", "la meme chose", "pareil",
                           "de meme", "la stessa cosa", "lo stesso", "o mesmo", "a mesma coisa", "igual", "同样", "一样"]
        static let also = ["and", "also", "too", "now", "as well", "und", "auch", "jetzt", "y", "tambien", "ahora", "et", "aussi", "maintenant",
                           "e", "anche", "adesso", "ora", "tambem", "agora", "也", "还有", "现在"]
        static let whatChanged = ["what did you change", "what did we change", "what have you changed", "what have we changed", "what changed", "what has changed", "whats changed",
                                  "whats different", "what is different", "which one did you change", "which did you change", "what did you do",
                                  "was hast du geandert", "was haben wir geandert", "was hat sich geandert", "was wurde geandert", "was ist anders",
                                  "que cambiaste", "que has cambiado", "que hemos cambiado", "que cambiamos", "que cambio", "que ha cambiado", "cual cambiaste",
                                  "quas tu change", "tu as change quoi", "quest ce qui a change", "questce qui a change", "quavons nous change", "quest ce que tu as change", "quoi de different",
                                  "cosa hai cambiato", "cosa abbiamo cambiato", "cosa e cambiato", "che cosa hai cambiato", "quale hai cambiato",
                                  "o que voce mudou", "o que mudou", "o que mudamos", "o que a gente mudou", "qual voce mudou",
                                  "改了什么", "改了哪", "变了什么", "有什么变化", "哪里变了"]
        static let why = ["why did you", "why that one", "why this one", "why these", "why those", "how come", "why do you suggest", "why would you",
                          "warum hast du", "wieso hast du", "warum das", "wieso das", "warum schlagst du", "por que hiciste", "por que sugeriste", "por que cambiaste", "por que eso", "por que sugieres",
                          "pourquoi as tu", "pourquoi tu", "pourquoi ca", "pourquoi ce choix", "perche hai", "perche questo", "perche proprio",
                          "por que voce", "por que isso", "por que sugeriu", "你为什么", "为什么这样", "为什么改", "为什么建议"]
        static let whyAlone = ["why", "warum", "wieso", "por que", "pourquoi", "perche", "为什么"]
        static let yes = ["yes", "yeah", "yep", "yup", "sure", "ok", "okay", "do it", "do that", "go ahead", "go for it", "sounds good", "lets do it", "perfect",
                          "ja", "gerne", "mach das", "mach es", "machs", "klingt gut", "si", "hazlo", "dale", "vale", "adelante", "suena bien", "oui", "vas y", "fais le", "daccord",
                          "va bene", "fallo", "certo", "daje", "sim", "faz isso", "pode ser", "manda ver", "beleza", "pode fazer", "claro", "好", "好的", "可以", "行", "就这样", "做吧"]
        static let no = ["no", "nope", "nah", "no thanks", "not now", "nein", "nein danke", "no gracias", "ahora no", "non", "non merci", "pas maintenant", "no grazie", "non ora",
                         "nao", "nao obrigado", "nao obrigada", "agora nao", "不", "不用", "不要", "算了"]
        /// Enough of it, not more.
        static let stop = ["no more", "no mas", "not more"]
        static let unsure = ["hmm", "hm", "hmmm", "mmm", "mm", "uh", "umm", "eh", "meh", "not sure", "i dont know", "dunno", "weiss nicht", "ich weiss nicht", "tja", "no se", "no lo se", "pues",
                             "bof", "je sais pas", "je ne sais pas", "boh", "non so", "non lo so", "nao sei", "sei la", "嗯", "呃", "不知道", "不确定"]
        static let little = ["bit", "little", "slightly", "touch", "bisschen", "etwas", "poco", "peu", "po", "pouco", "pouquinho", "一点", "一些", "稍微"]

        static let ordinals = [["first", "1", "erst", "primer", "primeir", "premier", "primo", "prima", "第一"],
                               ["second", "2", "zweit", "segund", "deuxiem", "第二"],
                               ["third", "3", "dritt", "tercer", "troisiem", "terz", "terceir", "第三"]]
        static let last = ["last", "letzt", "ultim", "dernier", "最后"]
        static let refuse = ["dont like", "do not like", "not", "skip", "without", "no", "leave out", "drop", "except", "hate", "lose the", "nicht", "ohne", "kein", "keine", "ausser",
                             "no me gusta", "sin", "quita", "menos", "salvo", "pas", "sans", "sauf", "non", "senza", "tranne", "togli",
                             "nao", "nao gostei", "sem", "tira", "不要", "不喜欢", "去掉", "除了"]
        static let only = ["only", "just", "nur", "solo", "solamente", "seulement", "juste", "soltanto", "so", "somente", "apenas", "只要", "只"]
        static let choose = ["do", "i like", "like", "lets do", "take", "try", "one", "idea", "step", "mach", "nimm", "idee", "haz", "me gusta", "fais", "prends", "jaime", "fai", "mi piace",
                             "faz", "gostei", "ideia", "passo", "paso", "做", "要", "我喜欢", "个"]
        /// "The second half" is a place in the song, not a step.
        static let sections = ["half", "part", "bar", "bars", "minute", "verse", "chorus", "halfte", "teil", "takt", "mitad", "parte", "compas", "moitie", "partie", "mesure",
                               "meta", "battuta", "metade", "compasso", "半", "段", "小节"]

        /// Words that say nothing on their own here.
        static let small: Set<String> = [
            "a", "and", "now", "please", "just", "actually", "hear", "no", "but", "then", "ok", "okay", "it", "its", "that", "thats", "the", "this", "still", "oh", "lol", "haha", "well", "so",
            "make", "do", "is", "was", "are", "maybe", "i", "think", "of", "bit", "little", "tiny", "way", "far", "on", "to", "for", "with", "even", "one", "idea", "step", "can", "you", "be", "yes", "hey",
            "das", "ist", "war", "es", "bitte", "jetzt", "aber", "doch", "nur", "ein", "bisschen", "etwas", "noch", "der", "die", "den", "dem", "beim", "bei", "fur", "mach", "nein", "ja", "idee",
            "eso", "fue", "por", "favor", "ahora", "pero", "un", "poco", "ya", "todavia", "aun", "el", "la", "los", "las", "al", "con", "en", "lo", "que", "si",
            "cest", "etait", "cetait", "stp", "svp", "maintenant", "mais", "peu", "encore", "le", "les", "au", "sur", "pour", "non", "oui", "et", "ca", "est", "l", "de", "du", "avec", "une",
            "e", "era", "po", "ora", "ma", "per", "favore", "adesso", "ancora", "il", "i", "gli", "al", "alla", "sul", "sulla", "anche", "di",
            "isso", "foi", "um", "pouco", "agora", "mas", "ainda", "ta", "esta", "o", "os", "as", "ao", "no", "na", "nao", "sim", "ficou", "pouquinho", "com", "tambem",
        ]
        static let smallHan = ["了", "的", "吧", "还", "是", "有点", "一点", "点", "再", "请", "现在", "但", "把", "给", "它", "这", "那", "也", "啊", "呢", "个"]
    }
}

// MARK: - What it means for the song

@MainActor
extension ChatFollowUp {
    /// The changes it asks for, worked out from what the last change really did; nil when there is
    /// nothing in it to move. Every knob gets an exact value, so nothing is guessed twice.
    static func moves(_ followUp: ChatFollowUp, after last: [AppliedChange], in model: ProjectViewModel) -> [ChatChange]? {
        var out: [ChatChange] = []
        for change in last {
            let knob = change.steps.map { ($0, ChatApplier.value(of: change.action, on: change.track, in: model) ?? $0.to) }
            switch followUp {
            case .more(let little):
                if let (steps, now) = knob {
                    let way: Double = steps.to - steps.origin == 0 ? (steps.to > steps.from ? 1 : -1) : steps.to > steps.origin ? 1 : -1
                    let size = max(abs(steps.to - steps.from) * (little ? 0.5 : 1), change.action.smallestStep)
                    out.append(change.action.set(change.track, to: now + way * size))
                } else if change.action == .rewrite {
                    out.append(ChatChange(action: .rewrite, track: change.track, direction: .set))
                } else if change.action == .background, model.currentEffects.background.isOn {
                    out.append(ChatChange(action: .background, direction: .more, amount: little ? .little : .some))
                }
            case .tooMuch:
                guard let (steps, now) = knob else { continue }
                let half = (steps.origin + now) / 2
                out.append(change.action.set(change.track, to: abs(now - steps.origin) <= change.action.smallestStep ? steps.origin : half))
            case .same(let tracks):
                guard change.track != nil || [.warmth, .reverb, .busyness, .noteLength].contains(change.action) else { continue }
                for track in tracks where track != change.track {
                    if let (steps, now) = knob {
                        let old = ChatApplier.value(of: change.action, on: track, in: model) ?? 0
                        out.append(change.action.set(track, to: old + now - steps.origin))
                    } else if [.mute, .unmute, .rewrite].contains(change.action) {
                        out.append(ChatChange(action: change.action, track: track, direction: .set))
                    } else if change.action == .sound {
                        out.append(ChatChange(action: .sound, track: track, direction: .set, value: change.after))
                    }
                }
            default: break
            }
        }
        return out.isEmpty ? nil : out
    }
}
