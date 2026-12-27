import Foundation

/// What a Talk message came to, for the tutorial's Talk step.
enum TalkResult: Equatable {
    /// When a change is heard: a mix change at once, a song setting in the next take, new notes
    /// once they are written.
    enum Heard: Equatable { case now, nextTake, whenWritten }

    case changed(Heard)
    /// It asked a question, or a big change waits for a tap.
    case waiting
    /// It answered a question about the song.
    case answered
    /// The person answered a confirmation with Not Now: nothing changed, as they wanted.
    case declined
    /// Nothing changed, or the reply failed.
    case nothing

    /// nil while the reply is being read.
    init?(_ turn: SongChat.Turn) {
        switch turn.state {
        case .thinking: return nil
        case .failed: self = .nothing
        case .answered:
            let made = turn.outcome.realChanges
            if made.contains(where: { $0.kind == .mix }) || (made.isEmpty && turn.tookBack) { self = .changed(.now) }
            else if made.contains(where: { $0.kind == .setting }) { self = .changed(.nextTake) }
            else if !made.isEmpty { self = .changed(.whenWritten) }
            else if turn.outcome.confirmation != nil || turn.question != nil || turn.plan?.state == .offered { self = .waiting }
            else if !turn.said.isEmpty { self = .answered }
            else if turn.declined { self = .declined }
            else { self = .nothing }
        }
    }
}

/// The note step's highlight: how far it reaches around the note, and what counts as inside it.
/// While it shows, a drag that starts in it moves that note (never resizes it or scrolls).
enum TutorialHighlight {
    /// The target around the note, and the ring's distance from the target.
    static let noteMargin = CGSize(width: 4, height: 3)
    static let ringPad: CGFloat = 6

    static func contains(_ point: CGPoint, noteRect: CGRect) -> Bool {
        noteRect.insetBy(dx: -noteMargin.width - ringPad, dy: -noteMargin.height - ringPad).contains(point)
    }
}
