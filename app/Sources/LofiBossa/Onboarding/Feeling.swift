import Foundation

/// The tutorial's first answer, "What do you miss?": a place, how lively it feels and how much
/// light it has, with the words and the picture they may have come from. Everything starts filled
/// in, so there is always a song in it. Pure, so the whole step can be tested and saved.
struct Feeling: Codable, Equatable {
    /// Only a scene and a sound: every place goes with every feeling.
    enum Place: String, Codable, CaseIterable, Identifiable {
        case rain, sea, fire, forest, road, kitchen
        var id: String { rawValue }

        var title: String {
            switch self {
            case .rain: L("Rain")
            case .sea: L("Sea")
            case .fire: L("Fire")
            case .forest: L("Forest")
            case .road: L("Road")
            case .kitchen: L("Kitchen")
            }
        }

        /// The mood whose key, mix and cover are the nearest.
        var moodName: String {
            switch self {
            case .rain, .forest: "Rainy study"
            case .sea: "Beach sunset"
            case .fire: "Cozy fireplace"
            case .road: "Late night drive"
            case .kitchen: "Morning coffee"
            }
        }

        /// The song's cover; the forest has no clay scene yet.
        var cover: String? { self == .forest ? nil : moodName }

        var style: MusicStyle { ScenePreset.all.first { $0.name == moodName }?.style ?? .lofi }

        /// The sound under the song.
        var sound: IdeaPlace {
            switch self {
            case .rain: .rain
            case .sea: .ocean
            case .fire: .fireplace
            case .forest: .forest
            case .road: .road
            case .kitchen: .kitchen
            }
        }

        /// The place an idea is about, or nil when it names none.
        init?(_ idea: SongIdea) {
            switch idea.place {
            case .rain: self = .rain
            case .ocean: self = .sea
            case .fireplace: self = .fire
            case .road: self = .road
            case .kitchen: self = .kitchen
            case .forest: self = .forest
            case .wind, .none:
                guard let mood = idea.nearestMood,
                      let place = Self.allCases.first(where: { $0.cover?.caseInsensitiveCompare(mood) == .orderedSame }) else { return nil }
                self = place
            }
        }
    }

    /// The instrument that plays the phrase.
    var phraseTrack: TrackID { TutorialPhrase.track(for: style) }

    enum Control: String, Codable { case place, energy, light, style }

    var words = ""
    private(set) var place = Place.rain
    private(set) var energy = IdeaEnergy.calm
    private(set) var light = IdeaBrightness.dark
    private(set) var style = MusicStyle.lofi
    /// What the person set by hand: words and pictures leave it alone.
    private(set) var touched: Set<Control> = []

    // MARK: By hand

    mutating func choose(_ place: Place) {
        touched.insert(.place)
        move(to: place)
    }
    mutating func choose(_ energy: IdeaEnergy) { touched.insert(.energy); self.energy = energy }
    mutating func choose(_ light: IdeaBrightness) { touched.insert(.light); self.light = light }
    mutating func choose(_ style: MusicStyle) { touched.insert(.style); self.style = style }

    /// Another place and feeling, never the same place twice in a row.
    mutating func surprise(using rng: inout some RandomNumberGenerator) {
        touched.remove(.style)
        choose(Place.allCases.filter { $0 != place }.randomElement(using: &rng)!)
        choose(IdeaEnergy.allCases.randomElement(using: &rng)!)
        choose(IdeaBrightness.allCases.randomElement(using: &rng)!)
    }

    private mutating func move(to place: Place) {
        self.place = place
        if !touched.contains(.style) { style = place.style }
    }

    // MARK: From words and pictures

    /// Moves what the person hasn't touched to what was read. What wasn't in it stays where it is.
    mutating func follow(words: SongIdea?, picture: SongIdea?) {
        func read<T>(_ field: IdeaField, _ value: (SongIdea) -> T?) -> T? {
            // Said outright in words, then seen in the picture, then only suggested by the words.
            if let words, words.explicit.contains(field), let said = value(words) { return said }
            return picture.flatMap(value) ?? words.flatMap(value)
        }
        if !touched.contains(.place), let place = read(.place, { Place($0) }) { move(to: place) }
        if !touched.contains(.energy),
           let energy = read(.energy, { $0.energy == .easy && !$0.explicit.contains(.energy) ? nil : $0.energy }) { self.energy = energy }
        if !touched.contains(.light),
           let light = read(.brightness, { $0.brightness == .neutral && !$0.explicit.contains(.brightness) ? nil : $0.brightness }) { self.light = light }
        if !touched.contains(.style), let style = read(.style, { $0.style.musicStyle }) { self.style = style }
    }

    // MARK: The song

    /// How long the first song is: short enough to be written in one piece (see
    /// `OnDeviceGeneratorClient`), so its notes can be changed as soon as it is there.
    static let songSeconds: Double = 30

    /// The choices as an idea with nothing left open. `read` adds what the controls don't show.
    func idea(from read: SongIdea? = nil) -> SongIdea {
        var idea = SongIdea()
        idea.style = style == .lofi ? .lofi : .bossa
        idea.nearestMood = place.moodName
        idea.energy = energy
        idea.brightness = light
        idea.place = place.sound
        idea.density = read.flatMap { $0.explicit.contains(.density) ? $0.density : nil } ?? (energy == .veryCalm ? .sparse : .medium)
        idea.noteFeel = read.flatMap { $0.explicit.contains(.noteFeel) ? $0.noteFeel : nil }
            ?? (energy == .veryCalm || energy == .calm ? .long : energy == .easy ? .mixed : .short)
        idea.texture = read.flatMap { $0.explicit.contains(.texture) ? $0.texture : nil } ?? (style == .lofi ? .dusty : .clean)
        idea.title = [read?.title, words].compactMap { $0.flatMap(RadioSongNames.clean) }.first ?? ""
        idea.explicit = Set(IdeaField.allCases)
        idea.confidence = .high
        return idea
    }

    /// The settings of the song it becomes.
    func draft(from read: SongIdea? = nil, avoidingTitles: [String] = []) -> ProjectDraft {
        var draft = IdeaBlender.blend(photo: nil, words: idea(from: read), length: Self.songSeconds, avoidingTitles: avoidingTitles)?.draft
            ?? ProjectDraft()
        draft.mood = place.cover   // the scene on screen becomes its sleeve
        return draft
    }

    // MARK: In words

    /// "Because you said rain, calm and dark:"
    var because: String {
        // German keeps its nouns' capitals.
        let isGerman = Locale.current.language.languageCode == .german
        let list = [place.title, energy.title, light.title].map { isGerman ? $0 : $0.lowercased(with: .current) }.formatted(.list(type: .and))
        return L("Because you said \(list):")
    }

    /// "62 BPM", "A minor", "long notes": what it becomes, beside the style.
    func becomes(from read: SongIdea? = nil) -> [String] {
        let draft = draft(from: read)
        let notes = switch idea(from: read).noteFeel {
        case .long: L("long notes")
        case .mixed: L("long and short notes")
        case .short: L("short notes")
        }
        return [draft.tempo.map { L("\(Int($0)) BPM") }, draft.key.map { MusicKey.display($0) }, notes].compactMap { $0 }
    }
}

extension IdeaEnergy {
    var title: String {
        switch self {
        case .veryCalm: L("Very calm")
        case .calm: L("Calm")
        case .easy: L("Easygoing")
        case .lively: L("Lively")
        }
    }
}

extension IdeaBrightness {
    var title: String {
        switch self {
        case .dark: L("Dark")
        case .neutral: L("Soft light")
        case .bright: L("Bright")
        }
    }
}
