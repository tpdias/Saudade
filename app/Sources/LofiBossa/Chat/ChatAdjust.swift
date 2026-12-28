import Foundation

/// Less or more of what a card changed, from its two buttons. The card stays one change with one Undo.
enum ChatNudge: Sendable { case less, more }

@MainActor
extension AppliedChange {
    /// Where the knob goes: half of the way back, or half as far again. nil when there is no way left.
    func value(after nudge: ChatNudge, now: Double) -> Double? {
        guard asked == nil, before != nil, kind == .mix || kind == .setting, let from = steps?.from, let range = action.knobRange else { return nil }
        let smallest = action.smallestStep, way = now - from
        // The way it went, also when it could not go far ("98 → 100").
        guard way != 0 else { return nil }
        let new = switch nudge {
        case .less: from + way / 2
        case .more: now + (way > 0 ? 1 : -1) * max(abs(way) / 2, smallest)
        }
        // Less never takes all of it back: that is Undo.
        if nudge == .less, abs(way) < smallest * 2 { return nil }
        let clamped = min(max(new, range.lowerBound), range.upperBound)
        return abs(clamped - now) < 0.005 ? nil : clamped
    }

    /// A part of the song that was made softer or louder goes one size down or up.
    func amount(after nudge: ChatNudge) -> ChatAmount? {
        guard let asked, asked.action == .volume, kind == .mix else { return nil }
        let sizes: [ChatAmount] = [.little, .some, .lot], i = sizes.firstIndex(of: asked.amount)! + (nudge == .less ? -1 : 1)
        return sizes.indices.contains(i) ? sizes[i] : nil
    }
}

@MainActor
extension SongChat {
    /// Whether the card's change can be made smaller or bigger at all: "Muted" and new notes can't.
    func canAdjust(_ turn: Turn) -> Bool { ChatNudge.allCases.contains { !steps($0, of: turn).isEmpty } }
    func canAdjust(_ turn: Turn, _ nudge: ChatNudge) -> Bool { !steps(nudge, of: turn).isEmpty }

    /// The turn's changes that can take this step, by position.
    func steps(_ nudge: ChatNudge, of turn: Turn) -> [Int] {
        guard turn.canUndo, turn.state == .answered, let model, model.mixBlocker == nil, let song = model.project.currentSnapshot else { return [] }
        return turn.outcome.applied.indices.filter { i in
            let change = turn.outcome.applied[i]
            if change.asked != nil {
                // The notes are made again from how they were, so only while nobody else changed them.
                return change.amount(after: nudge) != nil && turn.madeVersion == model.project.currentVersionID && !model.isGeneratorBusy
            }
            guard change.track.map(song.hasTrack) ?? true, let now = ChatApplier.value(of: change.action, on: change.track, in: model) else { return false }
            return change.value(after: nudge, now: now) != nil
        }
    }
}

extension ChatNudge: CaseIterable {}

extension ChatAction {
    var smallestStep: Double { self == .tempo ? 2 : (soundControl?.range.upperBound ?? 1) > 1 ? 1 : 0.05 }

    /// The values its knob can have; nil when it isn't one.
    var knobRange: ClosedRange<Double>? {
        if let soundControl { return soundControl.range }
        return switch self {
        case .tempo: Project.tempoRange
        case .busyness, .noteLength, .groove, .dynamics, .volume, .warmth, .reverb, .echo, .grit, .vinyl, .wobble, .pump, .tape, .background: 0...1
        default: nil
        }
    }

    /// This knob at an exact value. The applier reads 0...1, BPM and decibels as they are.
    func set(_ track: TrackID?, to value: Double) -> ChatChange {
        let low = soundControl?.range.lowerBound ?? 0
        let text = self == .tempo ? "\(Int(value.rounded()))" : String(format: "%.2f", max(value, low))
        return ChatChange(action: self, track: track, direction: .set, value: text)
    }
}
