import Foundation

/// Who says it: the producer, who runs the chat, or an instrument of the band.
enum ChatSpeaker: Equatable, Sendable {
    case producer
    case band(TrackID)
}

/// One piece of an answer in Talk. An answer is a list of these, each drawn by its own bubble.
enum ChatBlock: Equatable, Identifiable {
    /// Someone speaks; with a moment, a tap plays the song from there.
    case says(ChatSpeaker, String, at: Double? = nil)
    /// Chord tiles that light up as the song reaches them.
    case chords([SongEars.Chord])
    /// A word explained, and how the song sounds with and without it.
    case lesson(GlossaryTerm)
    /// Moves to tick and do together.
    case plan
    /// What the turn changed, or asks to change, with its Undo.
    case changes
    case nextTakeNote
    case question(String, choices: [String])
    /// Offers a new take, for settings that are heard only in one.
    case newTake
    case suggestions([String])

    /// The same bubble while its contents change. Only `says` and `lesson` can come more than once.
    var id: String {
        switch self {
        case .says(let who, let text, _): "says \(who) \(text)"
        case .chords: "chords"
        case .lesson(let term): "lesson \(term.rawValue)"
        case .plan: "plan"
        case .changes: "changes"
        case .nextTakeNote: "nextTakeNote"
        case .question: "question"
        case .newTake: "newTake"
        case .suggestions: "suggestions"
        }
    }
}

extension SongChat.Turn {
    /// The answer, in reading order; empty until there is one. Made from the turn itself, so an
    /// undone or confirmed change can't leave an old bubble behind.
    var blocks: [ChatBlock] {
        // The first half of a message is on its card while the rest is worked out.
        if waiting != nil, state == .thinking, !outcome.applied.isEmpty { return [.changes] }
        guard state == .answered else { return [] }
        var out = said
        if plan?.state == .offered { out.append(.plan) }
        let hasCard = !outcome.applied.isEmpty || outcome.confirmation != nil
        let waitsForTake = outcome.heardInNextTake && !isUndone
        // With a card the card is the answer (the reply line repeats it, for VoiceOver).
        if hasCard { out.append(.changes) } else if said.isEmpty, !reply.isEmpty { out.append(.says(.producer, reply)) }
        if waitsForTake { out.append(.nextTakeNote) }
        if let question { out.append(.question(question, choices: choices)) }
        if waitsForTake, outcome.confirmation == nil { out.append(.newTake) }
        if !suggestions.isEmpty, question == nil { out.append(.suggestions(suggestions)) }
        return out
    }
}
