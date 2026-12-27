import Foundation

/// A `SongIdea` from keywords, with no model at all: used when Apple Intelligence is off, not
/// available on this device, still downloading, or declines an input. Photo labels from the
/// Vision framework go through the same words.
///
/// The words cover the app's languages (English, German, Spanish, French, Italian, Portuguese
/// and Simplified Chinese). Matching ignores case and accents.
enum OfflineIdeas {
    static let maxLength = 2000

    /// nil when nothing in the text is recognized (then the input doesn't count).
    static func idea(from text: String, explicit: Bool = true) -> SongIdea? {
        // A whole pasted page would take seconds to look through; its start is enough.
        let folded = fold(String(text.prefix(maxLength)))
        guard !folded.isEmpty else { return nil }
        var idea = SongIdea()
        var hits = 0
        var stated: Set<IdeaField> = []

        func has(_ words: [String]) -> Bool {
            words.contains { word in
                let w = fold(word)
                // Chinese has no spaces: a substring match. Elsewhere, a whole word or a word's start.
                if w.unicodeScalars.contains(where: { $0.value >= 0x4E00 && $0.value <= 0x9FFF }) { return folded.contains(w) }
                return folded.range(of: "\\b\(NSRegularExpression.escapedPattern(for: w))", options: .regularExpression) != nil
            }
        }
        func set<T>(_ field: IdeaField, _ keyPath: WritableKeyPath<SongIdea, T>, _ value: T, if words: [String]) {
            guard has(words) else { return }
            idea[keyPath: keyPath] = value
            hits += 1
            stated.insert(field)
        }

        set(.style, \.style, .lofi, if: Lexicon.lofi)
        set(.style, \.style, .bossa, if: Lexicon.bossa)
        set(.energy, \.energy, .veryCalm, if: Lexicon.sleepy)
        set(.energy, \.energy, .calm, if: Lexicon.calm)
        set(.energy, \.energy, .lively, if: Lexicon.lively)
        set(.brightness, \.brightness, .dark, if: Lexicon.dark)
        set(.brightness, \.brightness, .bright, if: Lexicon.bright)
        set(.density, \.density, .sparse, if: Lexicon.sparse)
        set(.density, \.density, .full, if: Lexicon.full)
        set(.noteFeel, \.noteFeel, .long, if: Lexicon.long)
        set(.texture, \.texture, .wornTape, if: Lexicon.worn)
        set(.texture, \.texture, .clean, if: Lexicon.clean)
        set(.place, \.place, .rain, if: Lexicon.rain)
        set(.place, \.place, .ocean, if: Lexicon.ocean)
        set(.place, \.place, .forest, if: Lexicon.forest)
        set(.place, \.place, .wind, if: Lexicon.wind)
        set(.place, \.place, .fireplace, if: Lexicon.fire)
        if has(Lexicon.noSound) { idea.place = .none; stated.insert(.place); hits += 1 }

        // Scenes that imply a mood (and fill in what wasn't said).
        if has(Lexicon.coffee) { idea.nearestMood = "Morning coffee"; hits += 1 }
        if has(Lexicon.night) { idea.nearestMood = "Late night drive"; hits += 1
            if !stated.contains(.brightness) { idea.brightness = .dark } }
        if has(Lexicon.beach) { idea.nearestMood = "Beach sunset"; hits += 1
            if !stated.contains(.place) { idea.place = .ocean } }
        if has(Lexicon.study) { idea.nearestMood = "Rainy study"; hits += 1 }
        if has(Lexicon.fire) { idea.nearestMood = "Cozy fireplace" }
        if !stated.contains(.place), idea.place == .none {
            if has(Lexicon.night) { idea.place = .road } else if has(Lexicon.coffee) { idea.place = .kitchen }
        }
        if idea.place == .rain, idea.nearestMood == nil { idea.nearestMood = "Rainy study" }
        if idea.place == .ocean, idea.nearestMood == nil { idea.nearestMood = "Beach sunset" }

        guard hits > 0 else { return nil }
        idea.explicit = explicit ? stated : []
        idea.confidence = hits >= 3 ? .medium : .low
        return idea
    }

    /// An idea from a photo's Vision labels (and how bright and warm it is), or nil.
    static func idea(fromLabels labels: [String], brightness: Double?, warmth: Double?) -> SongIdea? {
        var idea = idea(from: labels.joined(separator: " "), explicit: false) ?? SongIdea(confidence: .low)
        if let brightness {
            idea.brightness = brightness < 0.3 ? .dark : brightness > 0.65 ? .bright : idea.brightness
            if brightness < 0.25, idea.nearestMood == nil { idea.nearestMood = "Late night drive" }
        }
        if let warmth, warmth > 0.6, idea.nearestMood == nil { idea.nearestMood = "Beach sunset" }
        return idea == SongIdea(confidence: .low) ? nil : idea
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Word starts are matched, so "rain" also finds "rainy" and "raining".
    enum Lexicon {
        static let lofi = ["lofi", "lo-fi", "lo fi", "chillhop", "hip hop", "hiphop", "低保真"]
        static let bossa = ["bossa", "brazil", "brasil", "brésil", "brasilien", "samba", "jobim", "rio", "巴萨", "波萨"]
        static let sleepy = ["sleep", "sleepy", "drowsy", "lullaby", "schlaf", "dormir", "sommeil", "dormire", "sonno", "sono", "睡"]
        static let calm = ["calm", "slow", "quiet", "gentle", "soft", "relax", "peaceful", "lazy", "ruhig", "langsam", "leise", "tranquil",
                           "lento", "lenta", "suave", "calme", "lent", "doux", "douce", "calmo", "calma", "piano piano", "devagar",
                           "安静", "慢", "平静", "轻柔"]
        static let lively = ["fast", "upbeat", "happy", "energetic", "lively", "dance", "party", "bright day", "schnell", "fröhlich",
                             "rapido", "rápido", "rapida", "alegre", "feliz", "fiesta", "festa", "joyeux", "joyeuse", "rapide", "allegro",
                             "veloce", "animado", "快", "欢快", "开心", "活泼"]
        static let dark = ["sad", "dark", "melancholy", "melancholic", "lonely", "moody", "gloomy", "night", "traurig", "dunkel",
                           "einsam", "triste", "oscuro", "oscura", "sombre", "nuit", "notte", "buio", "escuro", "noite", "saudade",
                           "悲伤", "黑暗", "孤独", "夜"]
        static let bright = ["bright", "sunny", "sun", "cheerful", "hopeful", "joy", "summer", "morning", "sonnig", "sonne", "hell",
                             "soleado", "sol", "manana", "mañana", "ensoleille", "soleil", "matin", "sole", "soleggiato", "mattina",
                             "ensolarado", "manha", "manhã", "阳光", "晴", "早晨", "希望"]
        static let sparse = ["sparse", "minimal", "simple", "empty", "spacious", "wenig", "einfach", "minimo", "sencillo", "vide",
                             "épuré", "vuoto", "simples", "vazio", "简单", "空"]
        static let full = ["busy", "full", "rich", "lush", "dense", "voll", "reich", "lleno", "rico", "plein", "riche", "pieno",
                           "cheio", "丰富", "饱满"]
        static let long = ["long notes", "smooth", "flowing", "dreamy", "ambient", "sustained", "verträumt", "traum", "sueño",
                           "soñador", "rêveur", "rêve", "sogno", "sognante", "sonhador", "梦", "悠长"]
        static let worn = ["vintage", "old", "dusty", "tape", "cassette", "vinyl", "retro", "nostalgic", "nostalgia", "alt", "staub",
                           "viejo", "antiguo", "vieux", "ancien", "vecchio", "velho", "antigo", "复古", "怀旧", "磁带", "老"]
        static let clean = ["clean", "crisp", "clear", "modern", "sauber", "klar", "limpio", "claro", "propre", "net", "pulito",
                            "limpo", "干净", "清澈"]
        static let rain = ["rain", "storm", "drizzle", "regen", "lluvia", "llueve", "pluie", "pleut", "pioggia", "chuva", "雨"]
        static let ocean = ["ocean", "sea", "wave", "beach", "shore", "meer", "strand", "welle", "mar", "playa", "ola", "mer", "plage",
                            "vague", "mare", "spiaggia", "onda", "praia", "海", "浪", "沙滩"]
        static let forest = ["forest", "woods", "tree", "birds", "garden", "wald", "baum", "vogel", "bosque", "arbol", "árbol",
                             "jardin", "jardín", "forêt", "foret", "arbre", "bosco", "foresta", "albero", "floresta", "árvore",
                             "森林", "树", "鸟", "花园"]
        static let wind = ["wind", "breeze", "windy", "viento", "brisa", "vent", "vento", "风"]
        static let fire = ["fire", "fireplace", "cozy", "cosy", "winter", "snow", "feuer", "kamin", "gemütlich", "fuego", "chimenea",
                           "acogedor", "feu", "cheminée", "cheminee", "fuoco", "camino", "lareira", "aconchegante", "壁炉", "火", "温暖"]
        static let noSound = ["no rain", "no sound", "no background", "silence", "kein regen", "sin lluvia", "sans pluie",
                              "senza pioggia", "sem chuva", "没有雨"]
        static let coffee = ["coffee", "cafe", "café", "breakfast", "kaffee", "frühstück", "desayuno", "petit déjeuner", "caffè",
                             "colazione", "café da manhã", "咖啡", "早餐", "kitchen", "küche", "cocina", "cuisine", "cucina", "cozinha", "厨房"]
        static let night = ["night drive", "driving", "road", "city lights", "neon", "highway", "nachtfahrt", "autobahn", "conducir",
                            "carretera", "conduire", "autoroute", "guidare", "autostrada", "dirigir", "estrada", "开车", "霓虹", "公路"]
        static let beach = ["beach", "sunset", "strand", "sonnenuntergang", "playa", "atardecer", "plage", "coucher de soleil",
                            "spiaggia", "tramonto", "praia", "pôr do sol", "por do sol", "海滩", "日落"]
        static let study = ["study", "studying", "homework", "reading", "library", "books", "lernen", "bibliothek", "buch",
                            "estudiar", "estudio", "biblioteca", "libro", "étudier", "etudier", "bibliothèque", "livre", "studiare",
                            "estudar", "livro", "学习", "读书", "图书馆"]
    }
}
