import Foundation

/// Reads a chat message with keywords alone, for when Apple Intelligence is off, not on this
/// device or still getting ready. It covers the requests people make most: faster and slower,
/// louder and softer, busier and calmer, a background sound, warmer and brighter, vinyl and
/// tape, rewriting a track, making it longer, a new take and undo. Same languages as
/// `OfflineIdeas`; matching ignores case and accents.
enum OfflineChat {
    /// The changes the message asks for, or nil when nothing in it is recognized.
    static func changes(from text: String) -> [ChatChange]? {
        var all: [ChatChange] = []
        for clause in clauses(of: OfflineIdeas.fold(text)) {
            for change in changes(inClause: clause) where !all.contains(change) { all.append(change) }
        }
        return all.isEmpty ? nil : Array(all.prefix(4))
    }

    /// "softer drums and add rain" → ["softer drums", "add rain"], so each track goes with its verb.
    static func clauses(of folded: String) -> [String] {
        var text = " " + folded + " "
        for joiner in [",", ";", "，", "、", "。", " and ", " then ", " und ", " dann ", " y ", " luego ", " et ", " puis ",
                       " e ", " poi ", " depois ", "和", "然后", "再"] {
            text = text.replacingOccurrences(of: joiner, with: "|")
        }
        return text.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func changes(inClause c: String) -> [ChatChange] {
        // "mais baixo" (quieter) holds "baixo" (bass): names are looked for without the volume words.
        var named = " " + c + " "
        for phrase in (Words.softer + Words.louder).filter({ $0.contains(" ") }) {
            named = named.replacingOccurrences(of: " " + OfflineIdeas.fold(phrase) + " ", with: " ")
        }
        let track = TrackID.allCases.first { has(Words.track[$0] ?? [], in: named) }
        let amount: ChatAmount = has(Words.little, in: c) ? .little : has(Words.lot, in: c) ? .lot : .some
        let less = has(Words.less, in: c)
        let no = has(Words.no, in: c)
        func change(_ action: ChatAction, _ direction: ChatDirection, value: String? = nil, track t: TrackID? = track) -> ChatChange {
            ChatChange(action: action, track: t, direction: direction, amount: amount, value: value)
        }
        var out: [ChatChange] = []

        if has(Words.undo, in: c) { return [change(.undo, .set, track: nil)] }
        if has(Words.newTake, in: c) { return [change(.newTake, .set, track: nil)] }

        // Background sounds: "add rain", "no rain", "less rain".
        if let ambience = Words.ambience.first(where: { has($0.words, in: c) })?.ambience {
            if no { out.append(change(.background, .off, track: nil)) }
            else if less { out.append(change(.background, .less, value: ambience.rawValue, track: nil)) }
            else { out.append(change(.background, .set, value: ambience.rawValue, track: nil)) }
        } else if has(Words.silence, in: c) {
            out.append(change(.background, .off, track: nil))
        }
        if has(Words.rewrite, in: c) {
            out.append(change(.rewrite, .set))
            if has(Words.busier, in: c) { out.append(change(.busyness, .more)) }
            if has(Words.calmer, in: c) { out.append(change(.busyness, .less)) }
            return out
        }
        if has(Words.longer, in: c) { out.append(change(.extend, .set, track: nil)) }
        if has(Words.faster, in: c) { out.append(change(.tempo, .more, track: nil)) }
        if has(Words.slower, in: c) { out.append(change(.tempo, .less, track: nil)) }
        if has(Words.unmute, in: c) { out.append(change(.unmute, .on)) }
        else if has(Words.mute, in: c) { out.append(change(.mute, .off)) }
        if has(Words.louder, in: c) { out.append(change(.volume, .more)) }
        if has(Words.softer, in: c) { out.append(change(.volume, .less)) }
        if has(Words.busier, in: c) { out.append(change(.busyness, .more)) }
        if has(Words.calmer, in: c) { out.append(change(.busyness, .less)) }
        if has(Words.warmer, in: c) { out.append(change(.warmth, .more)) }
        if has(Words.brighter, in: c) { out.append(change(.warmth, .less)) }
        if has(Words.vinyl, in: c) { out.append(change(.vinyl, no ? .off : less ? .less : .more, track: nil)) }
        if has(Words.tape, in: c) { out.append(change(.tape, no ? .off : less ? .less : .more, track: nil)) }
        if has(Words.wobble, in: c) { out.append(change(.wobble, no ? .off : less ? .less : .more, track: nil)) }
        if has(Words.reverb, in: c) { out.append(change(.reverb, no ? .off : less ? .less : .more)) }
        if has(Words.echo, in: c) { out.append(change(.echo, no ? .off : less ? .less : .more)) }
        if has(OfflineIdeas.Lexicon.bossa, in: c) { out.append(change(.style, .set, value: "bossa", track: nil)) }
        else if has(OfflineIdeas.Lexicon.lofi, in: c) { out.append(change(.style, .set, value: "lofi", track: nil)) }
        if has(Words.minor, in: c) { out.append(change(.mode, .set, value: "minor", track: nil)) }
        else if has(Words.major, in: c) { out.append(change(.mode, .set, value: "major", track: nil)) }
        return out
    }

    static func has(_ words: [String], in folded: String) -> Bool {
        words.contains { word in
            let w = OfflineIdeas.fold(word)
            if w.unicodeScalars.contains(where: { $0.value >= 0x4E00 && $0.value <= 0x9FFF }) { return folded.contains(w) }
            return folded.range(of: "\\b\(NSRegularExpression.escapedPattern(for: w))", options: .regularExpression) != nil
        }
    }

    /// Word starts match, so "slow" also finds "slower".
    enum Words {
        static let track: [TrackID: [String]] = [
            .piano: ["piano", "rhodes", "klavier", "钢琴"],
            .guitar: ["guitar", "gitarre", "guitarra", "guitare", "chitarra", "violão", "violao", "吉他"],
            .bass: ["bass", "bajo", "basse", "basso", "baixo", "贝斯", "低音"],
            .drums: ["drum", "beat", "percussion", "schlagzeug", "trommel", "bateria", "batería", "batterie", "tambor", "鼓"],
            .keys: ["keys", "pad", "synth", "teclado", "clavier", "tastiera", "键盘", "合成器"],
            .lead: ["lead", "melody", "melodie", "melodía", "melodia", "mélodie", "旋律", "主音"],
            .vibes: ["vibes", "vibraphone", "vibrafon", "vibráfono", "vibrafono", "vibrafone", "颤音琴"],
        ]
        static let little = ["a bit", "a little", "slightly", "bit", "ein bisschen", "etwas", "un poco", "un peu", "un po", "um pouco",
                             "pouco", "一点", "稍微"]
        static let lot = ["a lot", "much", "very", "viel", "sehr", "mucho", "muy", "beaucoup", "tres", "très", "molto",
                          "muito", "很", "非常", "多一些"]
        static let less = ["less", "weniger", "menos", "moins", "meno", "少"]
        static let no = ["no", "without", "remove", "turn off", "kein", "ohne", "sin", "quita", "sans", "enleve", "enlève", "senza",
                         "togli", "sem", "tira", "去掉", "关掉", "不要"]
        static let undo = ["undo", "take that back", "go back", "revert", "ruckgangig", "rückgängig", "zuruck", "zurück", "deshacer",
                           "deshaz", "annuler", "annule", "annulla", "desfazer", "desfaz", "撤销", "还原"]
        static let newTake = ["new take", "start over", "from scratch", "neuer take", "neue version", "nueva toma", "nouvelle prise",
                              "nuova take", "nova tomada", "nova versão", "nova versao", "重新生成", "新的一版"]
        static let rewrite = ["rewrite", "redo", "rework", "neu schreiben", "umschreiben", "reescribe", "reescribir", "rehaz",
                              "reecris", "réécris", "reecrire", "réécrire", "riscrivi", "riscrivere", "reescreve", "reescrever",
                              "refaz", "重写", "重新写"]
        static let longer = ["longer", "extend", "lengthen", "länger", "langer", "verlangern", "verlängern", "mas larga", "más larga",
                             "alarga", "plus long", "allonge", "piu lunga", "più lunga", "allunga", "mais longa", "estende", "更长", "延长"]
        static let faster = ["faster", "quicker", "speed up", "more tempo", "schneller", "mas rapido", "más rápido", "mas rapida",
                             "acelera", "plus vite", "plus rapide", "accelere", "accélère", "piu veloce", "più veloce", "accelera",
                             "mais rapido", "mais rápido", "更快", "加快"]
        static let slower = ["slower", "slow down", "slow it", "langsamer", "mas lento", "más lento", "mas lenta", "más lenta",
                             "plus lent", "plus lente", "ralentis", "piu lento", "più lento", "piu lenta", "rallenta", "mais lento",
                             "mais devagar", "更慢", "放慢", "慢一点"]
        static let louder = ["louder", "turn up", "boost", "lauter", "mas fuerte", "más fuerte", "mas alto", "más alto", "plus fort",
                             "piu forte", "più forte", "mais alto", "mais forte", "大声", "响一点"]
        static let softer = ["softer", "quieter", "turn down", "lower", "leiser", "mas suave", "más suave", "mas bajo", "más bajo",
                             "plus doux", "moins fort", "piu piano", "più piano", "piu basso", "più basso", "mais baixo",
                             "mais suave", "小声", "轻一点", "柔和"]
        static let mute = ["mute", "silence the", "stumm", "silencia", "muet", "coupe", "muto", "silenzia", "mudo", "静音"]
        static let unmute = ["unmute", "bring back", "laut schalten", "reactiva", "remets", "riattiva", "reativa", "取消静音"]
        static let busier = ["busier", "more notes", "fuller", "more going on", "mehr noten", "voller", "mas notas", "más notas",
                             "plus de notes", "plus rempli", "piu note", "più note", "mais notas", "更多音符", "更丰富"]
        static let calmer = ["calmer", "simpler", "fewer notes", "sparser", "less busy", "ruhiger", "einfacher", "weniger noten",
                             "mas tranquilo", "más tranquilo", "mas simple", "más simple", "menos notas", "plus calme", "plus simple",
                             "moins de notes", "piu calmo", "più calmo", "piu semplice", "più semplice", "meno note", "mais calmo",
                             "mais simples", "更简单", "更安静", "少一点音符"]
        static let warmer = ["warmer", "darker", "muffled", "mellow", "warmer klang", "wärmer", "warmer", "dunkler", "mas calido",
                             "más cálido", "plus chaud", "piu caldo", "più caldo", "mais quente", "更温暖", "暖一点"]
        static let brighter = ["brighter", "crisper", "clearer", "heller", "klarer", "mas brillante", "más brillante",
                               "plus brillant", "plus clair", "piu brillante", "più brillante", "mais brilhante", "更明亮", "更清晰"]
        static let vinyl = ["vinyl", "crackle", "hiss", "knistern", "vinilo", "vinyle", "craquement", "vinile", "vinil", "黑胶", "噼啪"]
        static let tape = ["tape", "cassette", "kassette", "cinta", "casete", "bande", "nastro", "fita", "磁带"]
        static let wobble = ["wobble", "wow", "flutter", "warble", "leiern", "ondulacion", "ondulación", "pleurage", "oscillazione",
                             "oscilação", "oscilacao", "颤动"]
        static let reverb = ["reverb", "space", "roomier", "hall", "nachhall", "raum", "reverberacion", "reverberación",
                             "espacio", "reverbération", "reverberation", "espace", "riverbero", "spazio", "reverberação",
                             "espaço", "混响", "空间"]
        static let echo = ["echo", "delay", "eco", "écho", "回声", "延迟"]
        static let minor = ["minor", "moll", "menor", "mineur", "minore", "小调"]
        static let major = ["major", "in dur", "mayor", "majeur", "maggiore", "maior", "大调"]
        static let silence = ["no background", "no sound", "nothing under", "kein hintergrund", "sin fondo", "sans fond",
                              "senza sottofondo", "sem fundo", "没有背景"]
        static let ambience: [(ambience: Ambience, words: [String])] = [
            (.rain, OfflineIdeas.Lexicon.rain),
            (.ocean, ["ocean", "sea", "waves", "meer", "wellen", "mar", "olas", "mer", "vagues", "mare", "onde", "ondas", "海", "浪"]),
            (.forest, ["forest", "birds", "woods", "wald", "vogel", "vögel", "bosque", "pajaros", "pájaros", "foret", "forêt",
                       "oiseaux", "bosco", "uccelli", "floresta", "passaros", "pássaros", "森林", "鸟"]),
            (.wind, OfflineIdeas.Lexicon.wind),
            (.white, ["white noise", "weißes rauschen", "weisses rauschen", "ruido blanco", "bruit blanc", "rumore bianco",
                      "ruido branco", "白噪音"]),
            (.brown, ["brown noise", "braunes rauschen", "ruido marron", "ruido marrón", "bruit brun", "rumore marrone",
                      "ruido marrom", "褐噪音", "棕噪音"]),
            (.grey, ["grey noise", "gray noise", "graues rauschen", "ruido gris", "bruit gris", "rumore grigio", "ruido cinza",
                     "灰噪音"]),
        ]
    }
}
