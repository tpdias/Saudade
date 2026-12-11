import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Names for Radio songs, so each one has its own title instead of "Rainy study · 3".
///
/// The station asks a `RadioSongNaming` (the on-device Foundation model, where Apple Intelligence
/// is on) for the *next* song's name while the current one plays, so naming never holds up the
/// music. When there is no model, or it hasn't answered in time, `RadioSongNames.offline` makes
/// one from the mood's own words, at once and offline.
enum RadioSongNames {
    /// A two- or three-word title from the mood's words, not one of `avoiding` (case ignored).
    static func offline(for mood: ScenePreset, avoiding: [String], using rng: inout some RandomNumberGenerator) -> String {
        let words = vocabulary[mood.name] ?? fallback
        let taken = Set(avoiding.map { $0.lowercased() })
        var title = ""
        for _ in 0..<24 {
            title = compose(words, using: &rng)
            if !taken.contains(title.lowercased()) { return title }
        }
        return title
    }

    private static func compose(_ words: Words, using rng: inout some RandomNumberGenerator) -> String {
        let adjective = words.adjectives.randomElement(using: &rng)!
        let noun = words.nouns.randomElement(using: &rng)!
        switch Int.random(in: 0..<4, using: &rng) {
        case 0: return "\(noun) \(words.joins.randomElement(using: &rng)!) \(words.places.randomElement(using: &rng)!)"
        case 1: return "The \(adjective) \(noun)"
        default: return "\(adjective) \(noun)"
        }
    }

    /// Whether `title` is fit to show: a few words, no quotes or line breaks, not too long.
    static func clean(_ raw: String) -> String? {
        var title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’«»。.!·:-–—*#"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let line = title.split(whereSeparator: \.isNewline).first { title = String(line) }
        let words = title.split(separator: " ")
        let lower = title.lowercased()
        guard !title.isEmpty, title.count <= 36, (1...5).contains(words.count),
              !banned.contains(where: lower.contains),
              !words.contains(where: isRunTogether) else { return nil }
        // Title Case for a lower-case answer ("muted grooves" → "Muted Grooves").
        if title == lower, title.unicodeScalars.contains(where: CharacterSet.lowercaseLetters.contains) {
            title = words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        }
        return title
    }

    /// Words a model title must not have: labels, the key or tempo, the genre.
    private static let banned = ["title", "minor", "major", "bpm", "lo-fi", "lofi", "bossa", "song", "track"]

    /// "GoldenHorizon": capitals inside a word (but not "McCoy"-short or "a.m.").
    private static func isRunTogether(_ word: Substring) -> Bool {
        word.dropFirst().filter(\.isUppercase).count >= 1 && word.count > 6 && word.allSatisfy(\.isLetter)
    }

    struct Words {
        var adjectives: [String]
        var nouns: [String]
        var places: [String]
        var joins = ["on", "in", "by", "after", "under"]
    }

    static let vocabulary: [String: Words] = [
        "Rainy study": Words(
            adjectives: ["Grey", "Quiet", "Damp", "Slow", "Dim", "Patient", "Soft", "Misty", "Late", "Pencilled"],
            nouns: ["Notebook", "Window", "Puddles", "Lamp", "Margins", "Drizzle", "Pages", "Tea", "Umbrella", "Footnotes"],
            places: ["the Sill", "the Library", "Platform 4", "the Attic", "Wet Streets", "the Desk"]),
        "Morning coffee": Words(
            adjectives: ["Warm", "Golden", "Early", "Sunny", "Easy", "Bright", "Toasted", "Lazy", "Fresh", "Honeyed"],
            nouns: ["Espresso", "Croissant", "Balcony", "Sunbeam", "Newspaper", "Cup", "Breakfast", "Kettle", "Linen", "Steam"],
            places: ["the Corner Café", "the Terrace", "Rua das Flores", "the Kitchen", "the Market", "the Bakery"]),
        "Beach sunset": Words(
            adjectives: ["Salty", "Amber", "Barefoot", "Coral", "Drifting", "Low", "Rosy", "Breezy", "Sandy", "Lazy"],
            nouns: ["Tide", "Seashell", "Horizon", "Kiosk", "Wave", "Palm", "Sail", "Postcard", "Hammock", "Lighthouse"],
            places: ["the Shore", "Ipanema", "the Pier", "the Dunes", "the Boardwalk", "the Bay"]),
        "Late night drive": Words(
            adjectives: ["Neon", "Empty", "Midnight", "Electric", "Distant", "Blue", "Humming", "Sleepless", "Velvet", "Dashboard"],
            nouns: ["Highway", "Taillights", "Radio", "Overpass", "Exit", "Mile", "Headlights", "Rearview", "Static", "Tunnel"],
            places: ["Route 9", "the Bridge", "the City", "the Gas Station", "the Coast Road", "3 a.m."]),
        "Cozy fireplace": Words(
            adjectives: ["Crackling", "Woollen", "Amber", "Sleepy", "Cinnamon", "Ember", "Snowed-in", "Gentle", "Cozy", "Mulled"],
            nouns: ["Blanket", "Embers", "Cocoa", "Armchair", "Snowfall", "Sweater", "Candle", "Logs", "Slippers", "Cabin"],
            places: ["the Hearth", "the Cabin", "the Window", "the Woods", "the Old House", "the Rug"]),
    ]

    static let fallback = Words(
        adjectives: ["Soft", "Slow", "Warm", "Quiet", "Golden", "Blue", "Hazy", "Gentle"],
        nouns: ["Afternoon", "Echo", "Postcard", "Daydream", "Memory", "Breeze", "Melody", "Letter"],
        places: ["the Window", "the Corner", "the Sea", "the City"])
}

/// Names a Radio song. Returns nil when it can't (then the offline name is used).
@MainActor
protocol RadioSongNaming: AnyObject {
    func name(mood: ScenePreset, key: String, tempo: Double, avoiding: [String]) async -> String?
}

/// Names songs with the on-device Foundation model (Apple Intelligence), in the listener's
/// language. Offline and private like the rest of the app; nil where the model isn't available.
@MainActor
final class OnDeviceSongNamer: RadioSongNaming {
    func name(mood: ScenePreset, key: String, tempo: Double, avoiding: [String]) async -> String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, iOS 26.0, *) {
            return await ModelNamer.name(mood: mood, key: key, tempo: tempo, avoiding: avoiding)
        }
        #endif
        return nil
    }
}

#if canImport(FoundationModels)
@available(macOS 26.0, iOS 26.0, *)
@Generable
struct RadioSongTitle {
    @Guide(description: "The title: two to four ordinary words separated by spaces, in Title Case")
    var title: String
}

@available(macOS 26.0, iOS 26.0, *)
enum ModelNamer {
    @MainActor static func name(mood: ScenePreset, key: String, tempo: Double, avoiding: [String]) async -> String? {
        let model = SystemLanguageModel.default
        guard model.isAvailable else { return nil }
        let code = Locale.current.language.languageCode?.identifier ?? "en"
        let language = Locale(identifier: "en").localizedString(forLanguageCode: code) ?? "English"
        let session = LanguageModelSession(model: model, instructions: """
            You title instrumental \(mood.style == .bossa ? "bossa nova" : "lo-fi") tracks for a radio station. \
            A title is a small, concrete image: a place, an object, a moment. Never mention the genre, the key, \
            the tempo, music or songs. Write in \(language).
            """)
        // A couple of the mood's own images as a nudge, different each time, so names vary.
        let words = RadioSongNames.vocabulary[mood.name] ?? RadioSongNames.fallback
        let images = (words.nouns + words.places).shuffled().prefix(2).joined(separator: ", ")
        let recent = avoiding.suffix(12).joined(separator: "; ")
        let prompt = """
            Mood: \(mood.name): \(mood.blurb) Some images from this mood: \(images). Title one new track.
            Not one of these: \(recent.isEmpty ? "none" : recent).
            """
        do {
            let response = try await session.respond(to: prompt, generating: RadioSongTitle.self,
                                                     options: GenerationOptions(temperature: 1.0))
            guard let title = RadioSongNames.clean(response.content.title),
                  !avoiding.contains(where: { $0.caseInsensitiveCompare(title) == .orderedSame }) else { return nil }
            return title
        } catch {
            return nil
        }
    }
}
#endif
