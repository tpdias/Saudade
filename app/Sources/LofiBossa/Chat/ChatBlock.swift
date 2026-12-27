import Foundation

/// One piece of an answer in Talk. An answer is a list of these, each drawn by its own bubble.
enum ChatBlock: Equatable, Identifiable {
    case text(String)
    /// What the turn changed, or asks to change, with its Undo.
    case changes
    case nextTakeNote
    case question(String, choices: [String])
    /// Offers a new take, for settings that are heard only in one.
    case newTake
    case suggestions([String])

    /// A turn has at most one of each kind, so the kind names it: its bubble stays the same one
    /// while its words change.
    var id: String {
        switch self {
        case .text: "text"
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
        guard state == .answered else { return [] }
        var out: [ChatBlock] = []
        let hasCard = !outcome.applied.isEmpty || outcome.confirmation != nil
        let waitsForTake = outcome.heardInNextTake && !isUndone
        // With a card the card is the answer (the reply line repeats it, for VoiceOver).
        if hasCard { out.append(.changes) } else if !reply.isEmpty { out.append(.text(reply)) }
        if waitsForTake { out.append(.nextTakeNote) }
        if let question { out.append(.question(question, choices: choices)) }
        if waitsForTake, outcome.confirmation == nil { out.append(.newTake) }
        if !suggestions.isEmpty, question == nil { out.append(.suggestions(suggestions)) }
        return out
    }
}
