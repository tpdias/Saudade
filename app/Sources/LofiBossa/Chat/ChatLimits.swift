import Foundation

/// What Talk is asked for that the app doesn't have, and the nearest thing it does: "add a saxophone".
/// Said plainly, before the language model can make something up.
enum ChatLimit: Equatable, Sendable {
    /// An instrument that isn't in the band, and the closest one that is.
    case instrument(closest: TrackID)
    case voice
    /// A fill, a chorus or a drop: the app doesn't place them.
    case arrangement
    /// Rock, techno: the band plays two styles.
    case genre

    /// nil when the message asks for nothing of the kind, or asks a question about it.
    static func asked(in message: String) -> ChatLimit? {
        guard !ChatSort.isQuestion(message) else { return nil }
        let text = ChatFollowUp.Text(message)
        // "The guitar like a violin" is about the guitar.
        let namesBand = TrackID.allCases.contains { OfflineChat.has(OfflineChat.Words.track[$0] ?? [], in: text.folded) }
        if namesBand, text.has(["like", "wie", "como", "comme", "come"]) || text.folded.contains("像") { return nil }
        if text.has(Words.voice) { return .voice }
        if let closest = Words.instruments.first(where: { text.has($0.words) })?.closest { return .instrument(closest: closest) }
        if text.has(Words.arrangement) { return .arrangement }
        if text.has(Words.genres) { return .genre }
        return nil
    }

    /// What Talk answers, with a request to tap that does the nearest thing.
    @MainActor
    func answer(in model: ProjectViewModel) -> ChatAnswers.Answer {
        let song = model.project.currentSnapshot
        func has(_ track: TrackID) -> Bool { track.isCore || song?.hasTrack(track) == true }
        func add(_ track: TrackID) -> [String] {
            guard song != nil, !has(track) else { return [] }
            return switch track {
            case .lead: [L("Add a lead")]
            case .vibes: [L("Add vibes")]
            case .keys: [L("Add keys")]
            default: []
            }
        }
        func says(_ text: String, _ chips: [String]) -> ChatAnswers.Answer { .init(blocks: [.says(.producer, text)], suggestions: chips) }
        switch self {
        case .instrument(let closest):
            let text = L("That instrument isn’t in the band. The closest is: \(closest.inlineTitle).")
            return has(closest) ? says(text + " " + L("It is already playing."), [L("Louder: \(closest.inlineTitle)"), L("New notes: \(closest.inlineTitle)")])
                : says(text, add(closest))
        case .voice:
            return has(.lead) ? says(L("The band plays without a singer. The lead carries the melody."), [L("Louder: \(TrackID.lead.inlineTitle)")])
                : says(L("The band plays without a singer. A lead can carry the melody."), add(.lead))
        case .arrangement:
            return says(L("A fill, a drop or a chorus can’t be placed by hand. New notes can bring a change."), [L("New notes: \(TrackID.drums.inlineTitle)")])
        case .genre:
            return says(L("The band plays lo-fi and bossa nova. A mood can still take it somewhere."), [L("Faster"), L("Calmer"), L("What does the band think?")])
        }
    }

    // Folded: lower case, no accents.
    private enum Words {
        static let voice = ["vocals", "vocal", "singer", "singing", "sing", "voice", "voices", "lyrics", "rap", "choir", "gesang", "sanger", "sangerin", "stimme", "stimmen", "songtext", "chor",
                            "voz", "voces", "cantante", "cantar", "letra", "coro", "la voix", "chanteur", "chanteuse", "chanter", "paroles", "choeur", "una voce", "la voce", "voci", "cantare", "testo",
                            "vozes", "vocais", "cantor", "cantora", "coral", "人声", "唱", "歌词", "歌手", "合唱"]
        static let instruments: [(closest: TrackID, words: [String])] = [
            (.lead, ["sax", "saxophone", "saxophon", "saxofon", "saxofono", "saxofone", "sassofono", "trumpet", "trompete", "trompeta", "trompette", "tromba", "trombone", "horn", "horns", "brass",
                     "flute", "flote", "flauta", "flauto", "clarinet", "klarinette", "clarinete", "clarinette", "clarinetto", "violin", "geige", "violine", "violon", "violino", "cello",
                     "strings", "streicher", "cuerdas", "cordes", "archi", "cordas", "harmonica", "mundharmonika", "armonica", "gaita", "whistle", "萨克斯", "小号", "长笛", "单簧管", "小提琴", "大提琴", "弦乐", "口琴"]),
            (.keys, ["organ", "orgel", "organo", "orgue", "orgao", "accordion", "akkordeon", "acordeon", "accordeon", "fisarmonica", "sanfona", "管风琴", "风琴", "手风琴"]),
            (.vibes, ["marimba", "xylophone", "xylophon", "xilofono", "xilofone", "glockenspiel", "bells", "glocken", "campanas", "cloches", "campane", "sinos", "harp", "harfe", "arpa", "harpe", "harpa",
                      "kalimba", "music box", "木琴", "钟琴", "竖琴", "八音盒"]),
            (.guitar, ["ukulele", "banjo", "mandolin", "mandoline", "mandolina", "bandolim", "cavaquinho", "sitar", "尤克里里", "班卓琴"]),
            (.drums, ["shaker", "tambourine", "tamburin", "pandereta", "pandeiro", "conga", "congas", "bongos", "bongo", "cowbell", "沙锤", "铃鼓", "康加鼓"]),
        ]
        static let arrangement = ["a fill", "drum fill", "drum fills", "fills", "beat drop", "the drop", "breakdown", "a chorus", "the chorus", "a bridge", "the bridge", "a verse", "the verse", "refrain", "estribillo", "ritornello", "refrao", "副歌", "过门"]
        static let genres = ["rock", "techno", "metal", "trap", "reggae", "edm", "country", "funk", "disco", "dubstep", "punk", "reggaeton", "salsa", "摇滚", "电子舞曲", "金属乐"]
    }
}

/// A question about the app itself, answered in one line.
enum ChatHelp: CaseIterable, Sendable {
    case export, takes, mixer, radio, undo, notes

    static func asked(in message: String) -> ChatHelp? {
        let text = ChatFollowUp.Text(message)
        return allCases.first { text.has($0.words) }
    }

    /// Sent by its chip: opens the export sheet.
    static func opensExport(_ message: String) -> Bool {
        let text = OfflineIdeas.fold(message)
        return text == OfflineIdeas.fold(L("Open Export")) || ["open export", "export", "export it", "export the song"].contains(text)
    }

    @MainActor var answer: ChatAnswers.Answer {
        let (text, chips): (String, [String]) = switch self {
        case .export: (L("Export saves the song as audio, as separate tracks or as MIDI notes."), [L("Open Export")])
        case .takes: (L("Every take stays in Versions. Open one to hear it, or to go back to it."), [])
        case .mixer: (L("The Mixer shapes each instrument and the whole song. It is beside the play controls."), [])
        case .radio: (L("The Radio writes one new song after another. It is with your projects."), [])
        case .undo: (L("Each change in Talk has its own Undo. Writing “Undo” works too."), [])
        case .notes: (L("Open an instrument’s notes to add, move or delete them."), [])
        }
        return .init(blocks: [.says(.producer, text)], suggestions: chips)
    }

    private var words: [String] {
        switch self {
        case .export: ["export", "save", "download", "share", "send it", "mp3", "wav", "midi", "exportieren", "speichern", "teilen", "exportar", "exporto", "guardar", "guardo", "compartir", "comparto", "descargar",
                       "exporter", "jexporte", "enregistrer", "partager", "telecharger", "esportare", "esporto", "salvare", "salvo", "condividere", "condivido", "scaricare",
                       "salvar", "compartilhar", "compartilho", "baixar", "导出", "保存", "分享", "下载"]
        case .takes: ["versions", "older take", "old take", "previous take", "last take", "go back to a take", "versionen", "versiones", "versioni", "versoes", "toma anterior", "prise precedente",
                      "take precedente", "take anterior", "之前的版本", "旧版本", "历史版本"]
        case .mixer: ["mixer", "mezclador", "mixeur", "混音台"]
        case .radio: ["radio", "电台"]
        case .undo: ["undo", "ruckgangig", "deshacer", "deshago", "annuler", "jannule", "annullare", "annullo", "desfazer", "desfaco", "撤销"]
        case .notes: ["edit notes", "edit the notes", "change the notes", "move a note", "delete a note", "piano roll", "noten bearbeiten", "editar las notas", "modifier les notes",
                      "modificare le note", "editar as notas", "编辑音符"]
        }
    }
}
