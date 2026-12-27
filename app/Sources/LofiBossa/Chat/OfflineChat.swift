import Foundation

/// Reads a chat message with keywords alone, for when Apple Intelligence is off, not on this
/// device or still getting ready. It covers the requests people make most: faster and slower,
/// louder and softer, busier and calmer, a background sound, warmer and brighter, vinyl and
/// tape, rewriting a track, making it longer, a new take and undo. Same languages as
/// `OfflineIdeas`; matching ignores case and accents.
enum OfflineChat {
    /// The changes the message asks for, or nil when nothing in it is recognized.
    /// `last` is the instrument the chat was about: "even softer" is about it too.
    static func changes(from text: String, about last: TrackID? = nil) -> [ChatChange]? {
        var all: [ChatChange] = []
        let last = TrackID.allCases.contains { has(Words.track[$0] ?? [], in: OfflineIdeas.fold(text)) } ? nil : last
        for found in changes(in: clauses(of: OfflineIdeas.fold(text))) {
            for var change in found {
                if change.track == nil, change.action.needsTrack { change.track = last }
                if !all.contains(change) { all.append(change) }
            }
        }
        return all.isEmpty ? nil : Array(all.prefix(4))
    }

    /// What each clause asks for. One that only names instruments ("softer drums and bass", "the
    /// drums and the bass softer") shares the request beside it.
    static func changes(in clauses: [String]) -> [[ChatChange]] {
        var out = clauses.map { changes(inClause: $0) }
        let names = clauses.indices.map { i -> [TrackID] in
            guard out[i].isEmpty else { return [] }
            let named = TrackID.allCases.filter { has(Words.track[$0] ?? [], in: clauses[i]) }
            return !named.isEmpty && ChatFollowUp.Text(clauses[i]).isMadeOf([], stems: named.flatMap { Words.track[$0] ?? [] }) ? named : []
        }
        for i in clauses.indices where !names[i].isEmpty {
            func shared(_ j: Int) -> [ChatChange] { out.indices.contains(j) && names[j].isEmpty ? out[j].filter { $0.track != nil } : [] }
            // The one before it, or the first after it: "drums, bass and piano softer".
            let before = (0..<i).last { names[$0].isEmpty }.map(shared) ?? [], after = (i..<clauses.count).first { names[$0].isEmpty }.map(shared) ?? []
            out[i] = (before.isEmpty ? after : before).flatMap { change in names[i].map { var c = change; c.track = $0; return c } }
        }
        return out
    }

    /// The instrument, when the message is just its name ("the bass?").
    static func onlyTrack(in text: String) -> TrackID? {
        let words = ChatFollowUp.Text(text).words, small: Set<String> = ["the", "der", "die", "das", "el", "la", "los", "las", "le", "les", "il", "lo", "o", "a", "os", "as", "and", "please", "e", "y", "et"]
        let left = words.filter { !small.contains($0) }
        let named = TrackID.allCases.filter { has(Words.track[$0] ?? [], in: OfflineIdeas.fold(text)) }
        guard named.count == 1, let track = named.first else { return nil }
        let names = (Words.track[track] ?? []).map(OfflineIdeas.fold)
        // "Electric piano" and "Keys & Pads" are names too: two words at most.
        guard left.count <= 2, left.allSatisfy({ word in names.contains { isHan($0) ? word == $0 : word.hasPrefix($0) } }) else { return nil }
        return track
    }

    /// The instrument a message names; nil for none, or several.
    static func track(in text: String) -> TrackID? {
        let named = TrackID.allCases.filter { has(Words.track[$0] ?? [], in: OfflineIdeas.fold(text)) }
        return named.count == 1 ? named[0] : nil
    }

    /// Whether the message gives this sound change to another instrument and asks something else of
    /// this one: in "softer start on the guitar and more punch on the drums", the drums' start.
    /// Not in "softer start on the guitar and the piano", where the piano's part asks nothing else.
    static func isMeantForAnother(_ change: ChatChange, in text: String) -> Bool {
        guard change.action.isKindOfSound || change.action.soundControl != nil, let track = change.track else { return false }
        let parts = clauses(of: OfflineIdeas.fold(text)).map { (text: $0, changes: changes(inClause: $0)) }
        guard parts.contains(where: { $0.changes.contains { $0.action == change.action && $0.track != nil && $0.track != track } }) else { return false }
        let own = parts.filter { has(Words.track[track] ?? [], in: $0.text) }
        return !own.isEmpty && own.allSatisfy { part in
            !part.changes.isEmpty && !part.changes.contains { $0.action == change.action }
        }
    }

    /// "softer drums and add rain" → ["softer drums", "add rain"], so each track goes with its verb.
    static func clauses(of message: String) -> [String] {
        var text = " " + message.replacingOccurrences(of: "柔和", with: "柔") + " "   // "soft", with an "and" in it
        for joiner in [",", ";", "，", "、", "。", " and ", " then ", " und ", " dann ", " y ", " luego ", " et ", " puis ",
                       " e ", " poi ", " depois ", "和", "然后", "再"] {
            text = text.replacingOccurrences(of: joiner, with: "|", options: .caseInsensitive)
        }
        return text.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func changes(inClause c: String) -> [ChatChange] {
        // "mais baixo" (quieter) holds "baixo" (bass): names are looked for without the volume words.
        var named = " " + c + " "
        for phrase in (Words.softer + Words.louder).filter({ $0.contains(" ") }) {
            named = named.replacingOccurrences(of: " " + OfflineIdeas.fold(phrase) + " ", with: " ")
        }
        // "Synth" is a name for the keys, unless another instrument is to sound like one.
        let tracks = TrackID.allCases.filter { has(Words.track[$0] ?? [], in: named) || $0 == .keys && has(Words.synth, in: named) }
        let isSynthOther = has(Words.synth, in: named) && !has(Words.track[.keys] ?? [], in: named) && tracks.count > 1
        let track = tracks.first { !isSynthOther || $0 != .keys }
        // "Too much reverb" wants less of it, not a lot.
        let tooMuch = has(Words.tooMuch, in: c)
        let amount: ChatAmount = has(Words.little, in: c) ? .little : has(Words.lot, in: c) && !tooMuch ? .lot : .some
        // "Turn the vinyl down", "turn it up".
        let turned = isWhole("turn", in: c), down = turned && isWhole("down", in: c), up = turned && isWhole("up", in: c)
        let less = tooMuch || down || has(Words.less, in: c)
        // Short ones whole: "sin" isn't in "sintetizador", nor "no" in "notes". In Portuguese "no piano"
        // is "on the piano", unless the clause starts with it.
        var refused = " " + c + " "
        for name in tracks.flatMap({ Words.track[$0] ?? [] }) { refused = refused.replacingOccurrences(of: " no " + OfflineIdeas.fold(name), with: " ") }
        if c.hasPrefix("no ") { refused = c }
        let no = (Words.no + Words.remove).contains { ["no", "sin", "sem"].contains($0) ? isWhole($0, in: refused) : has([$0], in: refused) }
        func change(_ action: ChatAction, _ direction: ChatDirection, value: String? = nil, track t: TrackID? = track) -> ChatChange {
            ChatChange(action: action, track: t, direction: direction, amount: amount, value: value)
        }
        var out: [ChatChange] = []

        if has(Words.undo, in: c) { return [change(.undo, .set, track: nil)] }
        if has(Words.newTake, in: c) { return [change(.newTake, .set, track: nil)] }

        // The whole band's sound: "make the band sound like an old tape". "Synth" names the keys only
        // when they are meant.
        if !no, !less, Words.band.contains(where: { isWhole(OfflineIdeas.fold($0), in: c) }),
           tracks.allSatisfy({ $0 == .keys && !has(Words.track[.keys] ?? [], in: named) }), let band = bandSound(in: c) {
            return [change(.sound, .set, value: band.name, track: nil)]
        }

        // An instrument's own sound first: "a softer start" isn't softer, "rings longer" isn't longer.
        // What was read is taken out of the clause.
        var c = c
        if let track, !has(Words.rewrite, in: c) {
            let way: ChatDirection = no ? .off : less ? .less : .more
            func take(_ words: [String]) -> Bool {
                guard has(words, in: c) else { return false }
                for word in words { c = without(word, in: c) }
                return true
            }
            let spoken = " " + c + " "
            // Two of the names are also everyday words for playing quietly or not at all, and "más
            // brillante" is brighter, not the sound called Brillante.
            let name = ReadyMadeSound.all(for: track).first { sound in
                !["Muted", "Soft"].contains(sound.name) && !(sound.name == "Bright" && has(Words.more, in: c)) && [sound.name, sound.title].contains { isWhole(OfflineIdeas.fold($0), in: spoken) }
            }
            if let name {
                out.append(change(.sound, .set, value: name.name))
                c = without(name.name, in: without(name.title, in: c))
                _ = take(Words.synth)
            } else if take(Words.natural) {
                out.append(change(.sound, .set, value: "Natural"))
            } else if isSynthOther || track != .keys, has(Words.synth, in: c) {
                out.append(no || less || has(Words.more, in: c) ? change(.synth, way) : change(.sound, .set, value: "synth"))
                _ = take(Words.synth)
            }
            if take(Words.softerStart) { out.append(change(.start, less || no ? .less : .more)) }
            if take(Words.sharperStart) { out.append(change(.start, .less)) }
            if take(Words.longerFade) { out.append(change(.fade, less || no ? .less : .more)) }
            if take(Words.shorterFade) { out.append(change(.fade, .less)) }
            if take(Words.punch) { out.append(change(.punch, way)) }
            if take(Words.shimmer) { out.append(change(.shimmer, way)) }
            if take(Words.tremble) { out.append(change(.tremble, way)) }
            if take(Words.wider) { out.append(change(.width, .more)) }
            if take(Words.narrower) { out.append(change(.width, .less)) }
            if take(Words.lows) { out.append(change(.low, way)) }
            if take(Words.highs) { out.append(change(.high, way)) }
        }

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
        if track != nil, has(Words.tooLoud, in: c) { out.append(change(.volume, .less)) }
        else if track != nil, has(Words.tooQuiet, in: c) { out.append(change(.volume, .more)) }
        if has(Words.louder, in: c) { out.append(change(.volume, .more)) }
        if has(Words.softer, in: c) { out.append(change(.volume, .less)) }
        if out.isEmpty, track != nil, up || down, !has(Words.vinyl + Words.tape + Words.wobble + Words.reverb + Words.warmer, in: c) { out.append(change(.volume, up ? .more : .less)) }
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
        // A part that comes or goes, when nothing else was asked of it. The core four never leave: they fall silent.
        if out.isEmpty, let track {
            if has(Words.remove, in: c) { out.append(track.isCore ? change(.mute, .off) : change(.removeTrack, .set)) }
            else if !track.isCore, has(Words.add, in: c) { out.append(change(.addTrack, .set)) }
        }
        return out
    }

    /// The band sound a clause names, in English or the app's language.
    private static func bandSound(in c: String) -> BandSound? {
        BandSound.all.first { [$0.name, $0.title].contains { isWhole(OfflineIdeas.fold($0), in: c) } }
            ?? (has(Words.synth, in: c) ? BandSound.all.first { $0.name == "Synth" } : has(Words.natural, in: c) ? BandSound.all[0] : nil)
    }

    static func has(_ words: [String], in folded: String) -> Bool {
        words.contains { word in
            let w = OfflineIdeas.fold(word)
            // Most words aren't there at all: a plain look first, it is many times quicker.
            guard folded.contains(w) else { return false }
            return isHan(w) || folded.range(of: "\\b\(NSRegularExpression.escapedPattern(for: w))", options: .regularExpression) != nil
        }
    }

    private static func isHan(_ w: String) -> Bool { w.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF } }

    /// The clause with every word that starts like this one taken out.
    private static func without(_ word: String, in folded: String) -> String {
        let w = OfflineIdeas.fold(word)
        if isHan(w) { return folded.replacingOccurrences(of: w, with: " ") }
        return folded.replacingOccurrences(of: "\\b\(NSRegularExpression.escapedPattern(for: w))\\w*", with: " ", options: .regularExpression)
    }

    /// The word itself, not one that starts like it ("bright", not "brighter").
    static func isWhole(_ w: String, in folded: String) -> Bool {
        folded.contains(w) && (isHan(w) || folded.range(of: "\\b\(NSRegularExpression.escapedPattern(for: w))\\b", options: .regularExpression) != nil)
    }

    /// Word starts match, so "slow" also finds "slower".
    enum Words {
        static let track: [TrackID: [String]] = [
            .piano: ["piano", "rhodes", "klavier", "钢琴"],
            .guitar: ["guitar", "gitarre", "guitarra", "guitare", "chitarra", "violão", "violao", "吉他"],
            .bass: ["bass", "bajo", "basse", "basso", "baixo", "贝斯", "低音"],
            .drums: ["drum", "beat", "percussion", "schlagzeug", "trommel", "bateria", "batería", "batterie", "batteria", "tambor", "鼓"],
            .keys: ["keys", "pad", "teclado", "clavier", "tastiera", "tastiere", "键盘"],
            .lead: ["lead", "主奏", "melody", "melodie", "melodía", "melodia", "mélodie", "旋律", "主音"],
            .vibes: ["vibes", "vibraphone", "vibrafon", "vibráfono", "vibrafono", "vibrafone", "颤音琴"],
        ]
        /// Whole words: "bande" is French for tape.
        static let band = ["band", "everyone", "everybody", "everything", "banda", "groupe", "乐队"]
        static let synth = ["synth", "sintetizador", "sintetizzatore", "合成器"]
        static let more = ["more", "mehr", "mas", "plus", "piu", "mais", "更多", "多一点", "加"]
        static let natural = ["natural", "as recorded", "original sound", "naturlich", "naturel", "naturale", "原声", "自然"]
        static let softerStart = ["softer start", "soft start", "gentler start", "slower start", "softer attack", "slower attack",
                                  "softer beginning", "start softer", "start softly", "start more softly", "start gently", "swell",
                                  "fade in", "weicherer anfang", "weicheren anfang", "weicher anfang", "sanfterer anfang",
                                  "sanfteren anfang", "weicher beginnen", "sanfter beginnen", "weicher einsetzen", "inicio mas suave",
                                  "comienzo mas suave", "ataque mas suave", "debut plus doux", "attaque plus douce",
                                  "commence plus doucement", "inizio piu morbido", "inizio piu dolce", "attacco piu morbido",
                                  "attacco piu dolce", "inicio mais suave", "comeco mais suave", "ataque mais suave",
                                  "开头更柔", "开头柔", "起音更柔", "起音柔", "柔的开头"]
        static let sharperStart = ["sharper start", "harder start", "faster start", "sharper attack", "harder attack", "faster attack",
                                   "scharferer anfang", "scharferen anfang", "harterer anfang", "harteren anfang", "inicio mas marcado",
                                   "ataque mas fuerte", "ataque mas marcado", "debut plus net", "attaque plus nette", "attaque plus forte",
                                   "inizio piu deciso", "attacco piu deciso", "attacco piu forte", "inicio mais marcado",
                                   "ataque mais forte", "ataque mais marcado", "起音更硬", "起音更快", "开头更硬"]
        static let longerFade = ["ring longer", "rings longer", "ring out", "longer fade", "longer tail", "sustain", "langer ausklingen",
                                 "langer klingen", "langerer ausklang", "langeren ausklang", "suene mas tiempo", "suenen mas tiempo",
                                 "resonner plus", "resonne plus", "sonner plus longtemps", "risuonare piu a lungo", "risuoni piu a lungo",
                                 "suonare piu a lungo", "soar mais tempo", "soe mais tempo", "余音更长", "延音"]
        static let shorterFade = ["shorter fade", "shorter tail", "cut short", "ring shorter", "kurzer ausklingen", "kurzer klingen",
                                  "kurzerer ausklang", "kurzeren ausklang", "suene menos tiempo", "sonner moins longtemps",
                                  "risuonare meno", "soar menos tempo", "余音更短"]
        static let punch = ["punch", "knackig", "wucht", "pegada", "percutant", "incisiv", "冲击力"]
        static let shimmer = ["shimmer", "chorus", "schimmer", "scintill", "luccic", "cintil", "destello", "闪烁"]
        static let tremble = ["tremble", "trembling", "tremolo", "zitter", "temblor", "tremblement", "tremolio", "tremor", "震音"]
        static let wider = ["wider", "breiter", "mas ancho", "mas ancha", "mas amplio", "mas amplia", "plus large", "piu ampio",
                            "piu ampia", "piu largo", "piu larga", "mais largo", "mais larga", "mais amplo", "mais ampla", "更宽"]
        static let narrower = ["narrower", "schmaler", "mas estrecho", "mas estrecha", "plus etroit", "piu stretto", "piu stretta",
                               "mais estreito", "mais estreita", "更窄"]
        static let lows = ["low end", "lows", "bottom end", "tiefen", "graves", "toni bassi", "低频"]
        static let highs = ["treble", "highs", "high end", "top end", "hohen", "agudos", "aigus", "acuti", "高频"]
        static let little = ["a bit", "a little", "slightly", "bit", "ein bisschen", "etwas", "un poco", "un peu", "un po", "um pouco",
                             "pouco", "一点", "稍微"]
        static let lot = ["a lot", "much", "very", "viel", "sehr", "mucho", "muy", "beaucoup", "tres", "très", "molto",
                          "muito", "很", "非常", "多一些"]
        static let less = ["less", "weniger", "menos", "moins", "meno", "少"]
        static let tooMuch = ["too much", "too many", "zu viel", "demasiad", "trop de", "troppo", "troppa", "demais", "太多"]
        static let tooLoud = ["too loud", "zu laut", "demasiado fuerte", "muy fuerte", "demasiado alto", "muy alto", "trop fort", "troppo forte", "troppo alto",
                              "alto demais", "alta demais", "muito alto", "muito alta", "太大声", "太响"]
        static let tooQuiet = ["too quiet", "too soft", "zu leise", "demasiado bajo", "muy bajo", "trop faible", "troppo piano", "troppo basso", "baixo demais",
                               "baixa demais", "muito baixo", "muito baixa", "太小声", "太轻"]
        static let no = ["no", "without", "remove", "turn off", "kein", "ohne", "sin", "quita", "quitar", "sans", "enleve", "enlever", "senza",
                         "togli", "togliere", "sem", "tira", "tirar", "去掉", "关掉", "不要"]
        static let undo = ["undo", "take that back", "go back", "revert", "ruckgangig", "rückgängig", "zuruck", "zurück", "deshacer",
                           "deshaz", "annuler", "annule", "annulla", "desfazer", "desfaz", "撤销", "还原"]
        static let newTake = ["new take", "start over", "from scratch", "neuer take", "neue version", "nueva toma", "nouvelle prise",
                              "nuova take", "nova tomada", "nova versão", "nova versao", "重新生成", "新的一版"]
        static let add = ["add", "bring in", "hinzu", "fug", "anad", "agreg", "ajout", "aggiung", "adicion", "acrescent", "coloca", "加", "添"]
        static let remove = ["remove", "take out", "get rid of", "entfern", "ohne", "quita", "elimin", "enlev", "retir", "togli", "rimuov", "tira", "remov", "去掉", "删"]
        static let rewrite = ["new notes", "neue noten", "notas nuevas", "nouvelles notes", "nuove note", "notas novas", "新音符",
                              "rewrite", "redo", "rework", "neu schreiben", "umschreiben", "reescribe", "reescribir", "rehaz",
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
                             "piu forte", "più forte", "piu alta", "mas alta", "mais alto", "mais alta", "mais forte", "大声", "响一点"]
        static let softer = ["softer", "quieter", "turn down", "lower", "leiser", "mas suave", "más suave", "mas bajo", "más bajo",
                             "plus doux", "plus douce", "moins fort", "piu piano", "più piano", "piu basso", "più basso", "piu bassa", "mas baja", "mais baixo", "mais baixa",
                             "mais suave", "小声", "轻一点", "安静一点", "安静些", "柔"]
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
            (.fire, ["fireplace", "campfire", "crackling", "kamin", "kaminfeuer", "lagerfeuer", "chimenea", "hoguera", "cheminee", "cheminée",
                     "caminetto", "falo", "falò", "lareira", "fogueira", "壁炉", "篝火"]),
            (.road, ["road", "driving", "straße", "strasse", "autofahrt", "carretera", "coche", "route", "voiture", "strada", "macchina",
                     "estrada", "carro", "公路", "开车"]),
            (.kitchen, ["kitchen", "küche", "kuche", "cocina", "cuisine", "cucina", "cozinha", "厨房"]),
            (.white, ["white noise", "weißes rauschen", "weisses rauschen", "ruido blanco", "bruit blanc", "rumore bianco",
                      "ruido branco", "白噪音"]),
            (.brown, ["brown noise", "braunes rauschen", "ruido marron", "ruido marrón", "bruit brun", "rumore marrone",
                      "ruido marrom", "褐噪音", "棕噪音"]),
            (.grey, ["grey noise", "gray noise", "graues rauschen", "ruido gris", "bruit gris", "rumore grigio", "ruido cinza",
                     "灰噪音"]),
        ]
    }
}
