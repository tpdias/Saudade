import Foundation
import CoreGraphics
import Observation

/// "Start from a picture or words": holds the inputs, reads them (both at once), falls back where
/// the model can't help, and blends the results into a song idea.
@MainActor @Observable
final class InspireModel {
    enum State: Equatable {
        case idle
        case reading
        case done(BlendedIdea)
        /// Nothing usable came back (both inputs declined, or nothing recognized).
        case failed(String)
    }

    var text = ""
    /// The picture's file data, kept for the song's sleeve and cover.
    private(set) var pictureData: Data?
    /// The picture, upright and small, for the screen and the model.
    private(set) var picture: CGImage?
    /// Picture ↔ Words: 0 all words, 1 all picture (only shown when both are given).
    var photoShare = 0.5
    private(set) var state: State = .idle
    /// What happened along the way, for the person ("Couldn't read that picture, used your words").
    private(set) var notes: [String] = []
    /// Which input made the idea, for the chips.
    private(set) var attempt = 0

    /// Makes the readers; tests swap in fakes.
    @ObservationIgnored var makeWordsReader: (String) -> any SongIdeaInterpreting = { DescriptionInterpreter(text: $0) }
    @ObservationIgnored var makePhotoReader: (CGImage) -> any SongIdeaInterpreting = { PhotoInterpreter(image: $0) }
    /// What Vision sees in a picture, for the offline fallback; tests swap it.
    @ObservationIgnored var readFacts: (CGImage) async -> PhotoFacts? = { try? await PhotoFacts.read($0) }
    /// `--inspire-offline`: never ask the model.
    @ObservationIgnored var offlineOnly = false
    @ObservationIgnored private var task: Task<Void, Never>?

    var hasWords: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var hasPicture: Bool { picture != nil }
    var canRead: Bool { (hasWords || hasPicture) && state != .reading }
    var idea: BlendedIdea? { if case .done(let idea) = state { idea } else { nil } }

    /// Sets the picture from file data; false if it isn't a picture the system can read.
    @discardableResult
    func setPicture(_ data: Data) -> Bool {
        guard let image = PhotoInterpreter.image(from: data) else { return false }
        pictureData = data
        picture = image
        if case .done = state { state = .idle }
        return true
    }

    func removePicture() {
        pictureData = nil
        picture = nil
        if case .done = state { state = .idle }
    }

    func cancel() {
        task?.cancel()
        task = nil
        if state == .reading { state = .idle }
    }

    /// Reads the inputs and blends them. Each new try is a little freer (a higher temperature), so
    /// Try Again gives a different idea.
    func read(length: Double, avoidingTitles: [String]) {
        guard canRead else { return }
        attempt += 1
        state = .reading
        notes = []
        task = Task { await run(length: length, avoidingTitles: avoidingTitles) }
    }

    /// `read`, awaited (tests and the dev flags).
    func readNow(length: Double, avoidingTitles: [String]) async {
        guard canRead else { return }
        attempt += 1
        state = .reading
        notes = []
        await run(length: length, avoidingTitles: avoidingTitles)
    }

    private func run(length: Double, avoidingTitles: [String]) async {
        let temperature = min(0.4 + 0.25 * Double(attempt - 1), 1)
        let words = hasWords ? text : nil
        let picture = picture
        async let fromWords: Reading? = if let words { await readWords(words, temperature: temperature) } else { nil }
        async let fromPicture: Reading? = if let picture { await readPicture(picture, temperature: temperature) } else { nil }
        let (w, p) = await (fromWords, fromPicture)
        guard !Task.isCancelled else { return }
        notes = [p?.note, w?.note].compactMap { $0 }.uniqued()
        let photoIdea = p?.idea
        let wordsIdea = w?.idea
        guard let blended = IdeaBlender.blend(photo: photoIdea, words: wordsIdea,
                                              photoShare: photoIdea != nil && wordsIdea != nil ? photoShare : 0.5,
                                              length: length, avoidingTitles: avoidingTitles) else {
            state = .failed(L("Couldn't find a mood in that. Try a few more words, or another picture."))
            return
        }
        state = .done(blended)
    }

    struct Reading {
        var idea: SongIdea?
        var note: String?
    }

    /// The words: the model, else keywords.
    func readWords(_ text: String, temperature: Double) async -> Reading {
        if offlineOnly { return Reading(idea: OfflineIdeas.idea(from: text)) }
        do {
            return Reading(idea: try await makeWordsReader(text).idea(temperature: temperature))
        } catch let problem as InterpretProblem {
            switch problem {
            case .declined:
                return Reading(idea: nil, note: L("Your words couldn't be used for a song, so they were left out."))
            case .modelUnavailable:
                return Reading(idea: OfflineIdeas.idea(from: text), note: Self.unavailableNote)
            case .unsupportedLanguage:
                return Reading(idea: OfflineIdeas.idea(from: text),
                               note: L("Apple Intelligence doesn't read this language yet, so your words were matched simply."))
            case .tooSlow, .unreadable, .failed:
                return Reading(idea: OfflineIdeas.idea(from: text), note: L("Your words were matched simply this time."))
            }
        } catch {
            return Reading(idea: OfflineIdeas.idea(from: text), note: L("Your words were matched simply this time."))
        }
    }

    /// The picture: the model, else what Vision sees in it.
    func readPicture(_ image: CGImage, temperature: Double) async -> Reading {
        func offline(_ note: String?) async -> Reading {
            guard let facts = await readFacts(image) else { return Reading(idea: nil, note: note) }
            return Reading(idea: OfflineIdeas.idea(fromLabels: facts.labels, brightness: facts.brightness, warmth: facts.warmth),
                           note: note)
        }
        if offlineOnly { return await offline(nil) }
        do {
            return Reading(idea: try await makePhotoReader(image).idea(temperature: temperature))
        } catch let problem as InterpretProblem {
            switch problem {
            case .declined:
                return Reading(idea: nil, note: L("That picture couldn't be used for a song, so it was left out."))
            case .modelUnavailable:
                return await offline(Self.unavailableNote)
            case .unsupportedLanguage, .tooSlow, .unreadable, .failed:
                return await offline(L("The picture was read simply this time."))
            }
        } catch {
            return await offline(L("The picture was read simply this time."))
        }
    }
}

extension InspireModel {
    /// Why simple matching was used when the model wasn't there.
    static var unavailableNote: String {
        SongIdeaModel.unavailableReason ?? L("Apple Intelligence isn't ready, so simple matching was used.")
    }
}

private extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
