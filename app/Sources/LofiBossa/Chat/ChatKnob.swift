import Foundation

/// A change in Talk that is one 0...1 knob, so it can be fine-tuned there with a slider.
@MainActor
struct ChatKnob {
    let action: ChatAction
    let track: TrackID?

    /// nil when the change isn't one knob that is heard at once ("Muted", a new sound, new notes).
    init?(_ change: AppliedChange) {
        // The value it had is written as a number only for a knob ("None → Rain" isn't one).
        guard change.kind == .mix, change.before.flatMap(Int.init) != nil else { return nil }
        switch change.action {
        case .volume where change.track != nil, .warmth, .reverb, .vinyl, .wobble, .pump, .tape: break
        case .echo where change.track != nil, .grit where change.track != nil: break
        default: return nil
        }
        action = change.action
        track = change.track
    }

    func isInSong(_ model: ProjectViewModel) -> Bool {
        model.mixBlocker == nil && (track == nil || model.project.currentSnapshot?.hasTrack(track!) == true)
    }

    func value(in model: ProjectViewModel) -> Double {
        guard let track else { return songPath.map { model.currentEffects[keyPath: $0] } ?? 0 }
        guard let part = model.project.currentSnapshot?.track(track) else { return 0 }
        return trackPath.map { part.effects[keyPath: $0] } ?? part.volume
    }

    func set(_ value: Double, in model: ProjectViewModel) {
        let value = min(max(value, 0), 1)
        if let track {
            guard let part = model.project.currentSnapshot?.track(track) else { return }
            guard let trackPath else { return model.setVolume(value, for: track) }
            var effects = part.effects
            effects[keyPath: trackPath] = value
            model.setTrackEffects(effects, for: track)
        } else if let songPath {
            var effects = model.currentEffects
            effects[keyPath: songPath] = value
            model.setEffects(effects)
        }
    }

    private var trackPath: WritableKeyPath<TrackEffects, Double>? {
        switch action {
        case .warmth: \.warmth
        case .reverb: \.reverb
        case .echo: \.echo
        case .grit: \.grit
        default: nil
        }
    }

    private var songPath: WritableKeyPath<MixEffects, Double>? {
        switch action {
        case .warmth: \.warmth
        case .reverb: \.reverb
        case .vinyl: \.vinyl
        case .wobble: \.wobble
        case .pump: \.pump
        case .tape: \.tape
        default: nil
        }
    }
}
