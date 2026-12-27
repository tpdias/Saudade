import Foundation
import FoundationModels

// MARK: - What a message asks for, in the app's terms

/// One thing a chat message asks to change in the song. The model (or the keyword matcher)
/// only names it; `ChatApplier` does it and reports what really happened.
struct ChatChange: Equatable, Sendable {
    var action: ChatAction
    /// nil = the whole song (or no track named).
    var track: TrackID? = nil
    var direction: ChatDirection = .more
    var amount: ChatAmount = .some
    /// A key ("A minor"), a mode ("minor"), a BPM, a style ("bossa"), a background ("rain") or a name.
    var value: String? = nil
    /// The part of the song it is about, in seconds; nil = all of it.
    var part: ClosedRange<Double>? = nil
}

enum ChatAction: String, CaseIterable, Sendable {
    // Song settings: heard in the next take.
    case tempo, busyness, noteLength, groove, dynamics, key, mode
    // The mix: heard at once.
    case volume, mute, unmute, warmth, reverb, echo, grit, vinyl, wobble, pump, tape, background
    // One instrument's own sound (the Mixer's page): heard at once too.
    case sound, synth, start = "softStart", fade, punch, shimmer, tremble, width, low, high
    // Writing: new notes, through the usual line.
    case rewrite, extend, addTrack
    // Asked first.
    case newTake, style, removeTrack
    case rename, undo

    /// These wait for a tap: they replace the song's notes or drop a part.
    var asksFirst: Bool { [.newTake, .style, .removeTrack, .addTrack].contains(self) }
    /// The Mixer control a sound action moves; nil for the others, and for `sound`, which picks a whole one.
    var soundControl: SoundControl? {
        switch self {
        case .synth: .blend
        case .start: .start
        case .fade: .fade
        case .punch: .punch
        case .shimmer: .shimmer
        case .tremble: .tremble
        case .width: .width
        case .low: .low
        case .high: .high
        default: nil
        }
    }
    /// It is always about one instrument.
    var needsTrack: Bool { soundControl != nil || [.volume, .mute, .unmute, .echo, .grit, .sound, .rewrite].contains(self) }
    /// It says what an instrument is made of, by name or by how much synth: one of these is enough.
    var isKindOfSound: Bool { self == .sound || self == .synth }
    /// Saved now, heard when the next take is written.
    var isSongSetting: Bool { [.tempo, .busyness, .noteLength, .groove, .dynamics, .key, .mode].contains(self) }
}

enum ChatDirection: String, CaseIterable, Sendable { case more, less, set, on, off }

enum ChatAmount: String, CaseIterable, Sendable {
    case little, some, lot
    /// A step on a 0...1 knob.
    var step: Double { switch self { case .little: 0.1; case .some: 0.2; case .lot: 0.35 } }
    /// A step in BPM.
    var bpm: Double { switch self { case .little: 4; case .some: 8; case .lot: 14 } }
}

/// The answer to one message, before anything is applied.
struct ChatReply: Equatable, Sendable {
    /// One or two short sentences, in the person's language.
    var reply: String
    var changes: [ChatChange] = []
    /// Short follow-ups, shown as chips.
    var suggestions: [String] = []
    /// Set when the request was unclear ("Which track carries the melody?").
    var question: String? = nil
    /// Quick answers to `question`.
    var choices: [String] = []
}

// MARK: - The shape the on-device model fills in

@Generable(description: "One change to a short instrumental lo-fi or bossa nova song")
struct ModelChatChange {
    @Guide(description: "What to change. tempo, key, mode, busyness, noteLength, groove and dynamics are heard in the next take; volume, mute, unmute, warmth, reverb, echo, grit, vinyl, wobble, pump, tape and background are heard at once; sound gives one track a named sound (value), or synth; synth blends a synth wave into one track; softStart makes the notes of one track begin more softly (more) or more sharply (less); fade more lets its notes ring longer; punch, shimmer, tremble, width, low and high shape one track; rewrite writes a track again; extend makes the song longer; newTake writes the whole song again; style switches between lofi and bossa; addTrack and removeTrack add or remove keys, lead or vibes; rename gives the song a new name; undo takes back the last change",
           .anyOf(ChatAction.allCases.map(\.rawValue)))
    var action: String
    @Guide(description: "The track it is about, or song for the whole song",
           .anyOf(TrackID.allCases.map(\.rawValue) + ["song"]))
    var track: String
    @Guide(description: "more or less (louder, faster, busier…), set for an exact value, on or off",
           .anyOf(ChatDirection.allCases.map(\.rawValue)))
    var direction: String
    @Guide(description: "How much: a little, some, or a lot", .anyOf(ChatAmount.allCases.map(\.rawValue)))
    var amount: String
    @Guide(description: "Only when needed, otherwise empty: a key like A minor, major or minor, a BPM, lofi or bossa, a background (rain, forest, wind, ocean, fire, road, kitchen, white, grey, brown, none), a sound name, or a new name")
    var value: String

    var change: ChatChange? {
        guard let action = ChatAction(rawValue: action) else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return ChatChange(action: action, track: TrackID(rawValue: track),
                          direction: ChatDirection(rawValue: direction) ?? .more,
                          amount: ChatAmount(rawValue: amount) ?? .some,
                          value: trimmed.isEmpty ? nil : trimmed)
    }
}

@Generable(description: "The answer to someone asking to change the song they are listening to")
struct ModelChatReply {
    @Guide(description: "One or two short sentences in the person's language saying what changes, such as Softened the drums. Never say I, no exclamation marks, no emoji")
    var reply: String
    @Guide(description: "The changes asked for, in order. Empty if the request is unclear or not about the music", .maximumCount(4))
    var changes: [ModelChatChange]
    @Guide(description: "Up to three short follow-up requests the person might want next, two to four words each, in their language", .maximumCount(3))
    var suggestions: [String]
    @Guide(description: "A short question only when the request is unclear, such as which track; otherwise empty")
    var question: String
    @Guide(description: "Two to four short answers to the question; empty without a question", .maximumCount(4))
    var choices: [String]

    var chatReply: ChatReply {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        return ChatReply(reply: reply.trimmingCharacters(in: .whitespacesAndNewlines),
                         changes: changes.compactMap(\.change),
                         suggestions: suggestions.filter { !$0.isEmpty },
                         question: q.isEmpty ? nil : q,
                         choices: q.isEmpty ? [] : choices.filter { !$0.isEmpty })
    }
}
