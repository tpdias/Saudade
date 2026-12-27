import Foundation

/// What a picture or a description suggests about a song, in words rather than numbers: the
/// on-device language model chooses words far more reliably than it picks values, so it fills in
/// these choices and `IdeaBlender` turns them into the generator's settings.
///
/// Both interpreters (`PhotoInterpreter`, `DescriptionInterpreter`) and the offline fallback
/// (`OfflineIdeas`) return one; the blender weighs a photo's and a description's together.
struct SongIdea: Equatable, Sendable {
    var style: IdeaStyle = .either
    /// The `ScenePreset` it is closest to, by name (nil = no opinion).
    var nearestMood: String?
    var energy: IdeaEnergy = .easy
    var brightness: IdeaBrightness = .neutral
    var density: IdeaDensity = .medium
    var noteFeel: IdeaNoteFeel = .mixed
    var texture: IdeaTexture = .dusty
    var place: IdeaPlace = .none
    /// A short title for the song (may be empty).
    var title = ""
    /// One sentence on what it saw or read, for the person.
    var why = ""
    /// The choices the input stated outright ("fast", "bossa", "no rain"); only a description has
    /// these, and they win over the picture whatever the weights say.
    var explicit: Set<IdeaField> = []
    var confidence: IdeaConfidence = .medium
}

/// A choice in a `SongIdea` that `explicit` can name.
enum IdeaField: String, CaseIterable, Sendable {
    case style, energy, brightness, density, noteFeel, texture, place
}

enum IdeaStyle: String, CaseIterable, Sendable {
    case lofi, bossa, either
    var musicStyle: MusicStyle? { self == .lofi ? .lofi : self == .bossa ? .bossa : nil }
}

enum IdeaEnergy: String, Codable, CaseIterable, Sendable { case veryCalm, calm, easy, lively }
enum IdeaBrightness: String, Codable, CaseIterable, Sendable { case dark, neutral, bright }
enum IdeaDensity: String, CaseIterable, Sendable { case sparse, medium, full }
enum IdeaNoteFeel: String, CaseIterable, Sendable { case short, mixed, long }
enum IdeaTexture: String, CaseIterable, Sendable { case clean, dusty, wornTape }

/// The sound under the song.
enum IdeaPlace: String, CaseIterable, Sendable {
    case none, rain, forest, wind, ocean, fireplace, road, kitchen

    var background: BackgroundSound {
        switch self {
        case .none: BackgroundSound()
        case .rain: BackgroundSound(ambience: .rain, level: 0.45)
        case .forest: BackgroundSound(ambience: .forest, level: 0.4)
        case .wind: BackgroundSound(ambience: .wind, level: 0.35)
        case .ocean: BackgroundSound(ambience: .ocean, level: 0.4)
        case .fireplace: BackgroundSound(ambience: .fire, level: 0.45)
        case .road: BackgroundSound(ambience: .road, level: 0.4)
        case .kitchen: BackgroundSound(ambience: .kitchen, level: 0.45)
        }
    }
}

enum IdeaConfidence: String, CaseIterable, Sendable {
    case low, medium, high
    var weight: Double {
        switch self {
        case .low: 0.5
        case .medium: 0.8
        case .high: 1
        }
    }
}

/// Where a song idea came from.
enum IdeaSource: String, Sendable {
    case photo, words, offline
}
