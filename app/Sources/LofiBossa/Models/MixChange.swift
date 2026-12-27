import Foundation

/// Everything the Mixer can change in a song: each track without its notes, and the song's own mix.
struct MixState: Equatable {
    private(set) var tracks: [Track]
    private(set) var effects: MixEffects

    init(_ song: SongSnapshot) {
        tracks = song.tracks.map { var track = $0; track.notes = []; return track }
        effects = song.effects
    }

    /// The mix with one knob of the whole song at another value.
    func setting(_ knob: WritableKeyPath<MixEffects, Double>, to value: Double) -> MixState {
        var mix = self
        mix.effects[keyPath: knob] = value
        return mix
    }

    /// Puts the mix back, keeping the notes. Tracks added since stay as they are.
    func apply(to song: inout SongSnapshot) {
        for i in song.tracks.indices {
            guard var track = tracks.first(where: { $0.id == song.tracks[i].id }) else { continue }
            track.notes = song.tracks[i].notes
            song.tracks[i] = track
        }
        song.effects = effects
    }
}

/// One step of the Mixer's undo: the mix before (or after) it, and what it was.
struct MixStep: Equatable {
    var state: MixState
    var change: MixChange
}

/// What a step in the Mixer did, for "Undo Piano Volume".
enum MixChange: Equatable {
    case volume(TrackID), pan(TrackID), effects(TrackID), sound(TrackID), nextRewrite(TrackID)
    case instrument(TrackID)
    case mute(TrackID, Bool), solo(TrackID, Bool), lock(TrackID, Bool)
    case songMix
    /// The sound of several instruments at once.
    case bandSound

    /// nil: nothing changed.
    init?(from before: MixState, to after: MixState) {
        let shaped = after.tracks.filter { new in before.tracks.contains { $0.id == new.id && $0.sound != new.sound } }
        if shaped.count > 1 { self = .bandSound; return }
        for new in after.tracks {
            guard let old = before.tracks.first(where: { $0.id == new.id }), old != new else { continue }
            let id = new.id
            if old.volume != new.volume { self = .volume(id) }
            else if old.isMuted != new.isMuted { self = .mute(id, new.isMuted) }
            else if old.isSoloed != new.isSoloed { self = .solo(id, new.isSoloed) }
            else if old.isLocked != new.isLocked { self = .lock(id, new.isLocked) }
            else if old.instrument != new.instrument { self = .instrument(id) }
            else if old.sound != new.sound { self = .sound(id) }
            else if old.effects != new.effects {
                var moved = old.effects
                moved.pan = new.effects.pan
                self = moved == new.effects ? .pan(id) : .effects(id)
            } else { self = .nextRewrite(id) }
            return
        }
        guard before.effects != after.effects else { return nil }
        self = .songMix
    }

    /// Whether a drag makes many of them, which undo as one.
    var isGradual: Bool {
        switch self {
        case .volume, .pan, .effects, .sound, .nextRewrite, .songMix: true
        case .instrument, .mute, .solo, .lock, .bandSound: false
        }
    }

    var title: String {
        switch self {
        case .volume(let id): L("\(id.title) Volume")
        case .pan(let id): L("\(id.title) Pan")
        case .effects(let id): L("\(id.title) Effects")
        case .sound(let id): L("\(id.title) Sound")
        case .instrument(let id): L("\(id.title) Instrument")
        case .nextRewrite(let id): L("\(id.title) Next Rewrite")
        case .mute(let id, let on): on ? L("Mute \(id.title)") : L("Unmute \(id.title)")
        case .solo(let id, let on): on ? L("Solo \(id.title)") : L("Unsolo \(id.title)")
        case .lock(let id, let on): on ? L("Lock \(id.title)") : L("Unlock \(id.title)")
        case .songMix: L("Song Mix")
        case .bandSound: L("Band Sound")
        }
    }
}
