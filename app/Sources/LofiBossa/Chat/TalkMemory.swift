import Foundation
import Observation

/// What Talk learns from the changes someone keeps and takes back: "softer drums, kept twice".
/// Shared by all songs, kept on this device, and shown as it is in What the Band Remembers, where it
/// can be cleared or turned off. It only changes which ready moves a plan offers first.
@MainActor
@Observable
final class TalkTaste {
    static let shared = TalkTaste(defaults: AudioGraphLock.isUnitTests ? nil : .standard)

    /// One knob moved one way: "volume|drums|less".
    typealias Key = String
    /// Kept or taken back this often before it counts.
    static let enough = 2

    private(set) var scores: [Key: Int]
    var isOn: Bool { didSet { defaults?.set(!isOn, forKey: Self.offKey) } }
    /// The one line the band may leave after a take, or when a song is opened again.
    var leavesNotes: Bool { didSet { defaults?.set(!leavesNotes, forKey: Self.quietKey) } }

    private static let scoresKey = "lfb.talkTaste", offKey = "lfb.talkTasteOff", quietKey = "lfb.talkNotesOff"
    @ObservationIgnored private let defaults: UserDefaults?

    /// `defaults` nil = nothing is kept (unit tests).
    init(defaults: UserDefaults?) {
        self.defaults = defaults
        scores = defaults?.dictionary(forKey: Self.scoresKey) as? [String: Int] ?? [:]
        isOn = !(defaults?.bool(forKey: Self.offKey) ?? false)
        leavesNotes = !(defaults?.bool(forKey: Self.quietKey) ?? false)
    }

    // MARK: Learning

    /// The knobs these changes moved, and which way.
    static func keys(_ changes: [AppliedChange]) -> [Key] {
        changes.compactMap { c in
            guard c.kind == .mix, let old = c.before.flatMap(Int.init), let new = c.after.flatMap(Int.init), old != new else { return nil }
            return key(c.action, c.track, isMore: new > old)
        }
    }

    func kept(_ keys: [Key]) { add(1, to: keys) }
    /// Takes back what `kept` counted, and one more.
    func tookBack(_ keys: [Key]) { add(-2, to: keys) }

    private func add(_ points: Int, to keys: [Key]) {
        guard isOn, !keys.isEmpty else { return }
        for key in keys {
            let score = min(max(scores[key, default: 0] + points, -5), 5)
            scores[key] = score == 0 ? nil : score
        }
        defaults?.set(scores, forKey: Self.scoresKey)
    }

    func clear() {
        scores = [:]
        defaults?.removeObject(forKey: Self.scoresKey)
    }

    // MARK: Using it

    /// 1 = liked, −1 = usually taken back, 0 = neither.
    func leaning(_ move: ChatMove) -> Int {
        guard isOn else { return 0 }
        let points = move.changes.compactMap { c in
            c.direction == .more || c.direction == .less ? scores[Self.key(c.action, c.track, isMore: c.direction == .more)] : nil
        }
        return points.contains { $0 <= -Self.enough } ? -1 : points.contains { $0 >= Self.enough } ? 1 : 0
    }

    /// In words, for What the Band Remembers.
    var liked: [String] { lines { $0 >= Self.enough } }
    var disliked: [String] { lines { $0 <= -Self.enough } }

    private func lines(_ counts: (Int) -> Bool) -> [String] {
        scores.filter { counts($0.value) }.keys.compactMap(Self.words).sorted()
    }

    private static func key(_ action: ChatAction, _ track: TrackID?, isMore: Bool) -> Key {
        "\(action.rawValue)|\(track?.rawValue ?? "")|\(isMore ? "more" : "less")"
    }

    private static func words(_ key: Key) -> String? {
        let parts = key.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, let action = ChatAction(rawValue: parts[0]) else { return nil }
        let track = TrackID(rawValue: parts[1])
        let label = track.map { action == .volume ? L("\($0.title) volume") : ChatApplier.trackEffectTitle(action, $0) } ?? ChatApplier.effectTitle(action)
        return parts[2] == "more" ? L("More: \(label)") : L("Less: \(label)")
    }
}

/// The line an instrument leaves when nobody asked: one, dim, and only once for each take.
struct TalkNote: Equatable, Sendable {
    var track: TrackID
    var fact: SongEars.Fact
    var version: Version.ID
}

/// A song's chat as it is kept beside the song: what was said. Undo isn't kept, so a chat that is
/// opened again is there to read.
struct SavedTalk: Codable, Equatable {
    struct Line: Codable, Equatable {
        /// nil = the producer.
        var track: TrackID?
        var text: String
        var at: Double?
    }
    struct Turn: Codable, Equatable {
        var message: String
        var lines: [Line]
        /// The take that was current: the moments are true only for it.
        var version: Version.ID?
    }
    var turns: [Turn] = []
    /// The take the last quiet note was about.
    var noted: Version.ID?

    static let maxTurns = 40
}

extension SavedTalk.Turn {
    /// nil when there is nothing to keep: no answer, or it was about how the person is doing.
    @MainActor
    init?(_ turn: SongChat.Turn, version: Version.ID?) {
        guard turn.state == .answered, !turn.isPrivate else { return nil }
        var lines = turn.said.compactMap { block -> SavedTalk.Line? in
            guard case .says(let who, let text, let at) = block else { return nil }
            if case .band(let track) = who { return .init(track: track, text: text, at: at) }
            return .init(track: nil, text: text, at: at)
        }
        let made = turn.outcome.made
        if turn.isUndone {
            lines.append(.init(text: L("Taken back: \(made.map(\.label).joined(separator: ", ")).")))
        } else if !made.isEmpty {
            lines.append(.init(text: SongChat.summary(of: turn.outcome)))
        } else if lines.isEmpty, !turn.reply.isEmpty {
            lines.append(.init(text: turn.reply))
        }
        if lines.isEmpty, let question = turn.question { lines.append(.init(text: question)) }
        guard !lines.isEmpty else { return nil }
        self.init(message: turn.message, lines: lines, version: turn.version ?? version)
    }

    func restored(current: Version.ID?) -> SongChat.Turn {
        var turn = SongChat.Turn(message: message)
        turn.said = lines.map { .says($0.track.map(ChatSpeaker.band) ?? .producer, $0.text, at: version == current ? $0.at : nil) }
        turn.state = .answered
        turn.isRestored = true
        turn.version = version
        return turn
    }
}
