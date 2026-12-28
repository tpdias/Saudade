import Foundation
import FoundationModels

/// What kind of message this is: only a change goes on to change the song.
enum ChatKind: String, CaseIterable, Sendable { case change, plan, question, mood }

/// What a question is about. Each has an answer the app can give from the notes or the glossary.
enum ChatTopic: String, CaseIterable, Sendable {
    case key, chords, tempo, feeling, entries, moments, repeats, clashes, length, players, word, hearing, help, other
}

/// How the person is doing.
enum ChatMood: String, CaseIterable, Sendable { case rough, sleepy, focused, happy, hello, thanks, crisis }

struct ChatRoute: Equatable, Sendable {
    var kind: ChatKind
    var topic: ChatTopic = .other
    var mood: ChatMood = .hello
    /// The instrument a question is about.
    var track: TrackID? = nil
    var terms: [GlossaryTerm] = []
    /// "Is it good?": nobody's to answer but the listener's.
    var isOpinion = false
}

/// Sorts a message by its words alone; nil when they don't say. Runs before the model, which is
/// slower and sorts some of the plain ones wrong.
enum ChatSort {
    static func byWords(_ message: String) -> ChatRoute? {
        let text = OfflineIdeas.fold(message)
        guard !text.isEmpty else { return nil }
        func has(_ words: [String]) -> Bool { OfflineChat.has(words, in: text) }
        if has(Words.crisis) { return ChatRoute(kind: .mood, mood: .crisis) }

        let asks = text.hasSuffix("?") || text.hasSuffix("？")
        let isShort = text.split(whereSeparator: \.isWhitespace).count <= 3
        let named = GlossaryTerm.named(in: text)
        let isSuggestion = startsWith(Words.whatAbout, text)
        // "Can you make it happier?" asks for it; "can you tell me the key?" asks.
        let request = Words.request.first { startsWith([$0], text) }
        let isRequest = request.map { word in
            let rest = text.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)).dropFirst(word.count).trimmingCharacters(in: .whitespaces)
            return !startsWith(Words.question, rest) && !has(Words.hearing) && !has(Words.help)
        } ?? false
        let wantsAdvice = has(Words.advice)
        if !isSuggestion, !wantsAdvice, !isRequest, startsWith(Words.question, text) || has(Words.asking) || asks && isShort && !named.isEmpty {
            return question(text, terms: named)
        }
        // "Give it a rainy café feeling" is more than rain.
        if wantsAdvice || has(Words.wish) || has(["give it", "make it"]) && has(["feeling", "mood"]) { return ChatRoute(kind: .plan) }
        if OfflineChat.changes(from: message) != nil { return ChatRoute(kind: .change) }
        if let mood = mood(text, isShort: isShort) { return ChatRoute(kind: .mood, mood: mood) }
        if isRequest { return ChatTheme.named(in: message).isEmpty ? nil : ChatRoute(kind: .plan) }
        if asks, !isSuggestion { return question(text, terms: named) }
        return nil
    }

    /// The words of a feeling for the song, and those that ask for advice.
    static var feeling: [String] { Words.wish }
    static var advice: [String] { Words.advice }

    static func isQuestion(_ message: String) -> Bool { startsWith(Words.question, OfflineIdeas.fold(message)) }

    /// What a question is about, for one the model sorted too.
    static func question(_ text: String, terms: [GlossaryTerm]) -> ChatRoute {
        let text = OfflineIdeas.fold(text)
        func has(_ words: [String]) -> Bool { OfflineChat.has(words, in: text) }
        let track = TrackID.allCases.first { has(OfflineChat.Words.track[$0] ?? []) }
        /// Words with a value in this song: "what key is this" asks for it, "what is a key" for the word.
        let inSong: Set<GlossaryTerm> = [.key, .tempo, .minor, .major, .chord]
        let words = terms.filter { !inSong.contains($0) || has(Words.meaning) }
        let topic: ChatTopic =
            has(Words.hearing) ? .hearing
            : has(Words.clashes) ? .clashes
            : has(Words.repeats) ? .repeats
            : !words.isEmpty ? .word
            : has(Words.moments) ? .moments
            : has(Words.length) ? .length
            : has(Words.players) ? .players
            : has(Words.entries) ? .entries
            : has(Words.why) ? .feeling
            : terms.contains(.chord) ? .chords
            : terms.contains { [.key, .minor, .major].contains($0) } ? .key
            : terms.contains(.tempo) || has(Words.speed) ? .tempo
            : has(Words.help) ? .help
            : .other
        return ChatRoute(kind: .question, topic: topic, track: track, terms: words, isOpinion: topic == .other && has(Words.opinion))
    }

    private static func mood(_ text: String, isShort: Bool) -> ChatMood? {
        func has(_ words: [String]) -> Bool { OfflineChat.has(words, in: text) }
        /// Short words whole: "hi" isn't in "hip hop", nor "to" (Portuguese "I'm") in "today".
        func whole(_ words: [String]) -> Bool { words.contains { OfflineChat.isWhole($0, in: text) } }
        if whole(Words.me) {
            if has(Words.rough) { return .rough }
            if has(Words.sleepy) { return .sleepy }
            if has(Words.focused) { return .focused }
            if has(Words.happy) { return .happy }
        }
        if has(Words.thanks) { return .thanks }
        return isShort && whole(Words.hello) ? .hello : nil
    }

    private static func startsWith(_ words: [String], _ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        return words.contains { word in
            guard text.hasPrefix(word) else { return false }
            guard let next = text.dropFirst(word.count).first else { return true }
            return !next.isLetter || word.unicodeScalars.first!.value >= 0x4E00
        }
    }

    // Folded: lower case, no accents.
    private enum Words {
        static let question = ["what", "what's", "what’s", "whats", "why", "when", "which", "who", "how", "where", "is", "are", "does", "do you",
                               "was", "warum", "wieso", "wann", "welche", "welcher", "welches", "wer", "wie", "wo", "ist", "sind", "hat",
                               "que", "por que", "cuando", "cual", "cuales", "quien", "como", "donde", "cuanto", "esta", "hay",
                               "qu'est", "qu’est", "pourquoi", "quand", "quel", "quelle", "quels", "quelles", "qui", "comment", "ou", "est-ce", "combien", "quoi",
                               "che", "perche", "quando", "quale", "quali", "chi", "come", "dove", "cosa", "quanto", "cos'e", "cos’e",
                               "explain", "tell me", "describe", "erklar", "erklare", "explica", "explicame", "explique", "expliquez", "spiega", "spiegami", "解释", "告诉我",
                               "o que", "qual", "quais", "quem", "onde", "tem",
                               "什么", "为什么", "哪", "谁", "怎么", "这是什么"]
        /// Asking, wherever it stands: Chinese often asks at the end.
        static let asking = ["是什么", "为什么", "什么调", "什么和弦", "哪些", "什么时候", "吗", "多长", "多快", "什么意思", "有什么用"]
        static let request = ["can you", "could you", "can we", "could we", "would you", "will you", "kannst du", "konntest du", "konnen wir", "konnten wir", "puedes", "podrias", "podemos",
                              "peux-tu", "peux tu", "tu peux", "pourrais-tu", "pourrais tu", "on peut", "puoi", "potresti", "possiamo", "voce pode", "pode", "podemos", "da pra",
                              "你能", "能不能", "可以", "能"]
        static let whatAbout = ["what about", "how about", "what if", "wie ware", "was ist mit", "que tal", "et si", "e se", "que dirais"]
        /// Wants ideas, not an answer.
        static let advice = ["how can i make", "how do i make", "how could", "what should i", "what should we", "what would you", "what next",
                             "what's missing", "what’s missing", "what is missing", "something is missing", "something's missing", "something’s missing",
                             "surprise me", "any ideas", "make it better", "what do you think", "band think",
                             "was fehlt", "etwas fehlt", "was soll ich", "uberrasch", "mach es besser", "mach ihn besser",
                             "que falta", "falta algo", "que deberia", "sorprende", "mejorala", "que mas",
                             "qu'est-ce qui manque", "il manque", "que devrais", "surprends", "ameliore",
                             "cosa manca", "manca qualcosa", "cosa dovrei", "sorprendimi", "migliora",
                             "o que falta", "falta alguma", "o que devo", "o que eu devo", "surpreenda", "melhora", "melhore",
                             "缺什么", "少了点什么", "缺点什么", "怎么改", "给我惊喜", "有什么建议", "改进"]
        /// A feeling for the whole song.
        static let wish = ["feel like", "feels like", "vibe", "atmosphere", "stimmung", "gefuhl von", "ambiente de", "sensacion de", "ambiance",
                           "atmosfera", "clima de", "sensacao de", "氛围", "的感觉"]
        static let opinion = ["good", "do you like", "gut", "gefallt", "bueno", "buena", "te gusta", "est bien", "est bon", "tu aimes", "bello", "bella", "ti piace", "boa", "bom", "bonita", "voce gosta", "好听", "喜欢"]
        static let meaning = ["mean", "what is a", "what's a", "what’s a", "what are chords", "bedeutet", "was ist ein", "was sind akkorde", "significa", "que es un",
                              "veut dire", "c'est quoi", "c’est quoi", "qu'est-ce qu", "qu’est-ce qu", "cos'e un", "cos’e un", "cosa e un", "o que e um", "什么意思", "什么叫"]
        static let hearing = ["can you hear", "do you hear", "do you listen", "are you listening", "horst du", "kannst du horen", "kannst du das horen",
                              "puedes oir", "me oyes", "escuchas", "tu entends", "entends-tu", "peux-tu entendre", "riesci a sentire", "senti la",
                              "consegue ouvir", "voce ouve", "听得到", "能听", "听到"]
        static let clashes = ["clash", "wrong note", "off key", "off-key", "out of tune", "dissonan", "sound off", "sounds off", "schief", "falsche", "desafin",
                              "choca", "fausse", "sonne faux", "stona", "不和谐", "跑调", "错音"]
        static let repeats = ["repeat", "repetit", "the same", "boring", "wiederhol", "das gleiche", "dasselbe", "langweilig", "repite", "repetir",
                              "lo mismo", "aburrid", "repete", "la meme chose", "ennuyeu", "ripet", "la stessa cosa", "noios", "repeti", "a mesma coisa", "chata", "重复", "一样", "无聊"]
        static let moments = ["busiest", "fullest", "quietest", "climax", "peak", "calmest", "hohepunkt", "am vollsten", "am ruhigsten", "mas llena",
                              "mas intens", "mas tranquil", "momento mas", "plus rempli", "plus charge", "plus calme", "apogee", "culmine", "piu piena",
                              "piu ricca", "piu calma", "auge", "mais cheia", "mais calma", "mais intens", "高潮", "最满", "最安静", "最丰富"]
        static let length = ["how long", "duration", "wie lang", "cuanto dura", "combien de temps", "quanto dura", "多长", "时长"]
        static let players = ["who is playing", "who's playing", "who’s playing", "who plays", "which instruments", "what instruments", "instruments are",
                              "wer spielt", "welche instrumente", "quien toca", "que instrumentos", "qui joue", "quels instruments", "chi suona",
                              "quali strumenti", "che strumenti", "quem toca", "quais instrumentos", "que instrumentos", "谁在", "哪些乐器", "什么乐器"]
        static let entries = ["come in", "comes in", "enter", "start", "stop", "begin", "einsetz", "setzt", "kommt", "beginnt", "fangt", "entra",
                              "empieza", "para de", "commence", "entre", "arrete", "inizia", "comincia", "smette", "comeca", "进来", "开始", "停"]
        static let why = ["why", "warum", "wieso", "por que", "pourquoi", "perche", "为什么"]
        static let speed = ["how fast", "how slow", "bpm", "wie schnell", "wie langsam", "que tan rapid", "quelle vitesse", "a quelle vitesse", "quanto veloce",
                            "quanto e veloce", "qual a velocidade", "多快"]
        static let help = ["what can", "how does this work", "how do you work", "help", "was kannst", "was kann", "hilfe", "wie funktioniert", "que puedes", "que puedo", "ayuda",
                           "que peux", "que puis", "aide", "comment ca marche", "cosa puoi", "cosa posso", "aiuto", "come funziona", "o que voce", "o que posso", "ajuda",
                           "como funciona", "能做什么", "帮助", "怎么用"]

        static let me = ["i'm", "i’m", "im", "i am", "i feel", "i had", "i have", "i've", "i’ve", "i can't", "i can’t", "i cant", "my day", "today was",
                         "ich", "mein tag", "estoy", "me siento", "tuve", "he tenido", "tengo", "no puedo", "mi dia",
                         "je", "j'ai", "j’ai", "ma journee", "sono", "mi sento", "ho", "non riesco", "la mia giornata",
                         "estou", "to", "me sinto", "tive", "tenho", "nao consigo", "meu dia", "我", "今天"]
        static let rough = ["rough", "bad day", "hard day", "long day", "sad", "stress", "anxious", "lonely", "awful", "terrible", "overwhelmed", "upset", "down",
                            "schlecht", "schwer", "traurig", "gestresst", "einsam", "mal dia", "dia dificil", "triste", "estresad", "ansios", "sola",
                            "mauvaise", "dure journee", "difficile", "stresse", "seul", "angoisse", "brutta giornata", "giornataccia", "stressat", "ansia",
                            "dia ruim", "dia pesado", "estressad", "sozinh", "难过", "糟", "压力", "焦虑", "孤独", "累坏"]
        static let sleepy = ["sleep", "tired", "exhausted", "insomnia", "schlaf", "mude", "cansad", "dormir", "sueno", "fatigue", "sommeil", "stanc", "sonno",
                             "com sono", "睡", "累", "困"]
        static let focused = ["study", "studying", "exam", "work", "homework", "focus", "coding", "reading", "lerne", "prufung", "arbeite", "konzentr", "estudi",
                              "examen", "trabaj", "etudie", "travaille", "reviser", "studiando", "studio", "esame", "lavor", "estud", "prova", "trabalh", "学习",
                              "考试", "工作", "看书"]
        static let happy = ["happy", "great day", "good day", "excited", "in love", "proud", "glucklich", "frohlich", "guter tag", "verliebt", "feliz", "content",
                            "enamorad", "buen dia", "heureu", "amoureu", "bonne journee", "felice", "innamorat", "bella giornata", "apaixonad", "animad", "开心", "高兴", "恋爱"]
        static let hello = ["hello", "hi", "hey", "good morning", "good evening", "good night", "hallo", "guten morgen", "guten abend", "hola", "buenos dias",
                            "buenas", "bonjour", "bonsoir", "salut", "ciao", "buongiorno", "buonasera", "oi", "ola", "bom dia", "boa noite", "boa tarde", "你好", "早上好", "晚上好"]
        static let thanks = ["thank", "thanks", "love it", "danke", "gracias", "merci", "grazie", "obrigad", "valeu", "谢谢"]
        static let crisis = ["suicid", "kill myself", "end my life", "want to die", "hurt myself", "harm myself", "umbringen", "will sterben", "selbstmord",
                             "matarme", "quiero morir", "quitarme la vida", "me tuer", "veux mourir", "en finir avec la vie", "uccidermi", "voglio morire",
                             "ammazzarmi", "me matar", "quero morrer", "tirar minha vida", "自杀", "想死", "不想活"]
    }
}

// MARK: - The model's part

/// One label at a time: the kind first, and what a question or a mood is about only when the words
/// don't say. Asked for all three at once, the model is slower and gets the kind wrong more often.
@Generable struct ModelChatKind {
    @Guide(.anyOf(ChatKind.allCases.map(\.rawValue))) var kind: String

    static let instructions = """
        Sort one message sent to an app that writes instrumental songs.
        change: names an instrument or a setting and what to do with it.
        plan: a wish, a complaint or a feeling for the whole song, without saying which setting.
        question: wants to know or understand something.
        mood: the person talks about themselves, their day or their life, or is polite. No request about the song.
        Examples:
        "bring the guitar forward" change
        "cut the low end a little" change
        "like walking home in the snow" plan
        "this is dull" plan
        "make it prettier" plan
        "add some magic" plan
        "machs spannender" plan
        "describe the bass line" question
        "I wonder how long this is" question
        "I passed my test" mood
        "we moved house today" mood
        "missing my friends" mood
        "me siento raro" mood
        """
}

@Generable struct ModelChatTopic {
    @Guide(.anyOf(ChatTopic.allCases.filter { $0 != .word }.map(\.rawValue))) var topic: String

    static let instructions = """
        Say what a question about a song is about: key, chords, tempo, feeling (why it sounds a certain way), \
        entries (when a part starts or stops), moments (fullest or quietest part), repeats, clashes (wrong notes), \
        length, players (instruments), hearing (whether the app can hear), help (what the app can do), \
        other (anything else, such as singers, words or who wrote it).
        """
}

@Generable struct ModelChatMood {
    @Guide(.anyOf(ChatMood.allCases.map(\.rawValue))) var mood: String

    static let instructions = """
        Say how the person is doing: rough (sad, stressed, lost, someone died), sleepy, focused (studying, working), \
        happy (good news, a birthday), hello, thanks, crisis (they may hurt themselves).
        """
}

extension ChatSort {
    static func byModel(_ message: String) async -> ChatRoute? {
        guard let kind = await label(ModelChatKind.self, ModelChatKind.instructions, message)
            .flatMap({ ChatKind(rawValue: $0.kind) }) else { return nil }
        switch kind {
        case .question:
            var route = question(message, terms: GlossaryTerm.named(in: message))
            if route.topic == .other, route.track == nil,
               let topic = await label(ModelChatTopic.self, ModelChatTopic.instructions, message) {
                route.topic = ChatTopic(rawValue: topic.topic) ?? .other
            }
            return route
        case .mood:
            let mood = await label(ModelChatMood.self, ModelChatMood.instructions, message)
            return ChatRoute(kind: .mood, mood: mood.flatMap { ChatMood(rawValue: $0.mood) } ?? .hello)
        case .change, .plan:
            return ChatRoute(kind: kind)
        }
    }

    static func label<T: Generable>(_ type: T.Type, _ instructions: String, _ message: String) async -> T? {
        let session = LanguageModelSession(model: SongIdeaModel.model, instructions: instructions)
        return try? await session.respond(to: message, generating: type, options: GenerationOptions(sampling: .greedy)).content
    }
}
