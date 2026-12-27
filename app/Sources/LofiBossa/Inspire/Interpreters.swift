import Foundation
import CoreGraphics
import ImageIO
import FoundationModels
import Vision

/// Turns one input (a picture or a description) into a `SongIdea`.
protocol SongIdeaInterpreting: Sendable {
    func idea(temperature: Double) async throws -> SongIdea
}

/// Why an interpreter gave up; the caller then falls back to `OfflineIdeas` for that input.
enum InterpretProblem: Error, Equatable {
    /// Apple Intelligence is off, not on this device, or still downloading.
    case modelUnavailable
    /// The model declined the input (its safety rules, or a refusal).
    case declined
    /// The model doesn't support the language.
    case unsupportedLanguage
    case tooSlow
    case unreadable
    case failed
}

// MARK: - The model's answer

/// The shape the on-device model fills in. Its choices are words from fixed lists (`anyOf`),
/// mapped onto `SongIdea` by `songIdea`; anything unexpected maps to "no opinion".
@Generable(description: "What a picture or a description suggests for a short instrumental lo-fi or bossa nova song")
struct ModelSongIdea {
    @Guide(description: "The genre that fits best, or either", .anyOf(["lofi", "bossa", "either"]))
    var style: String
    @Guide(description: "The closest of these moods",
           .anyOf(["Rainy study", "Morning coffee", "Beach sunset", "Late night drive", "Cozy fireplace"]))
    var nearestMood: String
    @Guide(description: "How energetic", .anyOf(["veryCalm", "calm", "easy", "lively"]))
    var energy: String
    @Guide(description: "Dark and melancholic, neutral, or bright and hopeful", .anyOf(["dark", "neutral", "bright"]))
    var brightness: String
    @Guide(description: "How many notes play at once and how busy the parts are", .anyOf(["sparse", "medium", "full"]))
    var density: String
    @Guide(description: "Short, detached notes or long, flowing ones", .anyOf(["short", "mixed", "long"]))
    var noteFeel: String
    @Guide(description: "A clean modern sound, a little dusty, or a worn old cassette", .anyOf(["clean", "dusty", "wornTape"]))
    var texture: String
    @Guide(description: "The sound of the place under the music", .anyOf(["none", "rain", "forest", "wind", "ocean", "fireplace", "road", "kitchen"]))
    var place: String
    @Guide(description: "A title: two to four ordinary words, a small concrete image, in Title Case")
    var title: String
    @Guide(description: "One short sentence on what you saw or read that led to these choices")
    var why: String
    @Guide(description: "Only the choices the person asked for in so many words, such as a genre, a speed or a sound; empty for a picture",
           .maximumCount(7), .element(.anyOf(["style", "energy", "brightness", "density", "noteFeel", "texture", "place"])))
    var explicit: [String]
    @Guide(description: "How clearly the input suggests a mood", .anyOf(["low", "medium", "high"]))
    var confidence: String

    var songIdea: SongIdea {
        SongIdea(style: IdeaStyle(rawValue: style) ?? .either,
                 nearestMood: ScenePreset.all.first { $0.name == nearestMood }?.name,
                 energy: IdeaEnergy(rawValue: energy) ?? .easy,
                 brightness: IdeaBrightness(rawValue: brightness) ?? .neutral,
                 density: IdeaDensity(rawValue: density) ?? .medium,
                 noteFeel: IdeaNoteFeel(rawValue: noteFeel) ?? .mixed,
                 texture: IdeaTexture(rawValue: texture) ?? .dusty,
                 place: IdeaPlace(rawValue: place) ?? .none,
                 title: title, why: why,
                 explicit: Set(explicit.compactMap(IdeaField.init(rawValue:))),
                 confidence: IdeaConfidence(rawValue: confidence) ?? .low)
    }
}

// MARK: - The on-device model

enum SongIdeaModel {
    static var model: SystemLanguageModel { .default }

    /// Apple Intelligence is on, this device has it, and its model is ready.
    static var isAvailable: Bool { model.isAvailable }

    /// The model can look at a picture itself (otherwise the Vision framework describes it).
    static var canSee: Bool { isAvailable && model.capabilities.contains(.vision) }

    /// Why it isn't available, for the person (nil when it is).
    static var unavailableReason: String? {
        switch model.availability {
        case .available: nil
        case .unavailable(.appleIntelligenceNotEnabled): L("Turn on Apple Intelligence for a closer read. Until then, simple matching is used.")
        case .unavailable(.modelNotReady): L("Apple Intelligence is still getting ready. Until then, simple matching is used.")
        default: L("This device doesn't have Apple Intelligence, so simple matching is used.")
        }
    }

    static let instructions = """
        You are the music supervisor for an app that writes short instrumental lo-fi and bossa nova songs \
        on the device. You read a picture or a description and choose how its song should feel. \
        Lo-fi is slow, warm, dusty hip-hop beats with jazzy chords: study, rain, night, city. \
        Bossa nova is light Brazilian guitar and soft percussion: sun, coffee, the sea, summer. \
        Choose from the lists you are given. Never write lyrics, and never name real artists or songs.
        """

    static func session() -> LanguageModelSession {
        LanguageModelSession(model: model, instructions: instructions)
    }

    /// Asks once with the 12 s limit, mapping the model's errors onto `InterpretProblem`.
    static func ask(temperature: Double, timeout: Duration = .seconds(12),
                    _ prompt: @escaping @Sendable (LanguageModelSession) async throws -> ModelSongIdea) async throws -> SongIdea {
        guard isAvailable else { throw InterpretProblem.modelUnavailable }
        let answer = try await withThrowingTaskGroup(of: ModelSongIdea?.self) { group in
            group.addTask { try await prompt(session()) }
            group.addTask { try await Task.sleep(for: timeout); return nil }
            defer { group.cancelAll() }
            guard let first = try await group.next(), let idea = first else { throw InterpretProblem.tooSlow }
            return idea
        }
        return answer.songIdea
    }

    /// The model's errors in the app's terms.
    static func problem(for error: Error) -> InterpretProblem {
        if let problem = error as? InterpretProblem { return problem }
        if let error = error as? LanguageModelError {
            switch error {
            case .guardrailViolation, .refusal: return .declined
            case .unsupportedLanguageOrLocale: return .unsupportedLanguage
            case .timeout, .rateLimited: return .tooSlow
            default: return .failed
            }
        }
        if let error = error as? LanguageModelSession.GenerationError {
            switch error {
            case .guardrailViolation, .refusal: return .declined
            case .unsupportedLanguageOrLocale: return .unsupportedLanguage
            case .assetsUnavailable: return .modelUnavailable
            default: return .failed
            }
        }
        return .failed
    }
}

// MARK: - Description

/// Reads a description ("rainy Sunday, a little hopeful") with the on-device model.
struct DescriptionInterpreter: SongIdeaInterpreting {
    /// Longer text is cut: the model only needs the gist, and its context is small.
    static let maxLength = 400
    let text: String

    /// The model tends to mark every choice as asked for outright. Only those the words really
    /// name (the keyword matcher finds them too) are kept, so the rest is weighed with the picture.
    static func grounded(_ idea: SongIdea, in text: String) -> SongIdea {
        var idea = idea
        idea.explicit.formIntersection(OfflineIdeas.idea(from: text)?.explicit ?? [])
        return idea
    }

    var trimmed: String { String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxLength)) }

    func idea(temperature: Double) async throws -> SongIdea {
        let text = trimmed
        guard !text.isEmpty else { throw InterpretProblem.unreadable }
        do {
            let idea = try await SongIdeaModel.ask(temperature: temperature) { session in
                try await session.respond(generating: ModelSongIdea.self, options: GenerationOptions(temperature: temperature)) {
                    "Someone described the song they want: \"\(text)\""
                    "Choose its feel. In explicit, list only what they asked for in so many words."
                    "Write the title in the language of their description."
                }.content
            }
            return Self.grounded(idea, in: text)
        } catch {
            throw SongIdeaModel.problem(for: error)
        }
    }
}

// MARK: - Picture

/// Reads a picture: with the model's own eyes where it has them, otherwise from what the Vision
/// framework sees in it (labels, light and colour), described to the model as text.
struct PhotoInterpreter: SongIdeaInterpreting {
    let image: CGImage

    /// A picture from file data (HEIC, JPEG, PNG…), turned upright and at most `maxPixels` on its
    /// longest side; nil if the system can't read it.
    static func image(from data: Data, maxPixels: Int = 768) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,   // applies the photo's orientation
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    func idea(temperature: Double) async throws -> SongIdea {
        var idea = try await read(temperature: temperature)
        idea.explicit = []   // a picture asks for nothing outright
        return idea
    }

    private func read(temperature: Double) async throws -> SongIdea {
        let image = image
        do {
            if SongIdeaModel.canSee {
                return try await SongIdeaModel.ask(temperature: temperature) { session in
                    try await session.respond(generating: ModelSongIdea.self, options: GenerationOptions(temperature: temperature)) {
                        "Look at this picture and choose the feel of the song it would have."
                        Attachment(image).label("picture")
                        "Leave explicit empty. Write the title in \(Self.languageName)."
                    }.content
                }
            }
            let seen = try await PhotoFacts.read(image)
            guard SongIdeaModel.isAvailable else { throw InterpretProblem.modelUnavailable }
            return try await SongIdeaModel.ask(temperature: temperature) { session in
                try await session.respond(generating: ModelSongIdea.self, options: GenerationOptions(temperature: temperature)) {
                    "A picture shows: \(seen.labels.prefix(8).joined(separator: ", ")). \(seen.lightDescription)"
                    "Choose the feel of the song it would have. Leave explicit empty. Write the title in \(Self.languageName)."
                }.content
            }
        } catch {
            throw SongIdeaModel.problem(for: error)
        }
    }

    /// The person's language, in English ("Portuguese"), for the title.
    static var languageName: String {
        let code = Locale.current.language.languageCode?.identifier ?? "en"
        return Locale(identifier: "en").localizedString(forLanguageCode: code) ?? "English"
    }
}

/// What the Vision framework sees in a picture, with no language model: labels, how bright it is
/// and how warm its colours are. The offline fallback uses it too.
struct PhotoFacts: Sendable {
    var labels: [String]
    /// 0 black ... 1 white.
    var brightness: Double
    /// 0 cool (blue) ... 1 warm (red, orange).
    var warmth: Double

    var lightDescription: String {
        let light = brightness < 0.3 ? "It is dark" : brightness > 0.65 ? "It is bright" : "It is softly lit"
        let colour = warmth > 0.6 ? "with warm colours." : warmth < 0.4 ? "with cool colours." : "with mixed colours."
        return "\(light), \(colour)"
    }

    static func read(_ image: CGImage) async throws -> PhotoFacts {
        let observations = (try? await ClassifyImageRequest().perform(on: image)) ?? []
        let labels = observations.filter { $0.confidence > 0.3 }
            .sorted { $0.confidence > $1.confidence }
            .prefix(12)
            .map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
        let (brightness, warmth) = averageColour(image)
        return PhotoFacts(labels: Array(labels), brightness: brightness, warmth: warmth)
    }

    /// The picture's average brightness and warmth, from a 16 × 16 copy.
    static func averageColour(_ image: CGImage) -> (brightness: Double, warmth: Double) {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (0.5, 0.5) }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var r = 0.0, g = 0.0, b = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            r += Double(pixels[i]); g += Double(pixels[i + 1]); b += Double(pixels[i + 2])
        }
        let n = Double(side * side) * 255
        r /= n; g /= n; b /= n
        let brightness = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let warmth = min(max(0.5 + (r - b), 0), 1)
        return (brightness, warmth)
    }
}
