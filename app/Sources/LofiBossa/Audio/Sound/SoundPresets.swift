import Foundation

/// A sound to start from. Each instrument has six, at six spots on its Character pad.
struct ReadyMadeSound: Hashable {
    /// The English name, which is also what identifies it.
    let name: String
    /// The name in the reader's language. "Muted" alone means silenced in the rest of the app.
    var title: String { name == "Muted" ? L("Muted (sound)") : localizedName(name) }
    let spot: TrackSound.Place
    let values: SoundValues

    /// Across the pad the synth comes in, on every instrument. Up the pad only these get brighter,
    /// as measured in `ShapedSongTests`: on the others a tape or a radio low on the pad has more
    /// highs than what is above it, and the lead's Whistle, high up, is the softest wave there is.
    static func getsBrighterUpward(_ id: TrackID) -> Bool { [.piano, .bass, .drums].contains(id) }

    static let naturalSpot = TrackSound.Place(x: 0.06, y: 0.76)
    private static let spots: [TrackSound.Place] = [
        naturalSpot, .init(x: 0.12, y: 0.16), .init(x: 0.5, y: 0.8), .init(x: 0.4, y: 0.36),
        .init(x: 0.8, y: 0.2), .init(x: 0.9, y: 0.74)
    ]

    /// How much each sound counts at a place on the pad: at a spot only that sound does, elsewhere
    /// the nearer ones do more. They add up to 1.
    static func weights(at place: TrackSound.Place) -> [Double] {
        let near = spots.map { spot -> Double in
            let dx = spot.x - place.x, dy = spot.y - place.y
            let d = (dx * dx + dy * dy).squareRoot()
            return d < 0.004 ? .infinity : 1 / (d * d * d)
        }
        if let at = near.firstIndex(of: .infinity) { return near.indices.map { $0 == at ? 1 : 0 } }
        let total = near.reduce(0, +)
        return near.map { $0 / total }
    }

    /// The controls anywhere on the pad.
    static func values(at place: TrackSound.Place, for id: TrackID) -> SoundValues {
        let sounds = all(for: id), weights = weights(at: place)
        if let only = weights.firstIndex(of: 1) { return sounds[only].values }
        var values = SoundValues()
        for control in SoundControl.allCases {
            values[control] = zip(sounds, weights).reduce(0) { $0 + $1.0.values[control] * $1.1 }
        }
        return values
    }

    static func all(for id: TrackID) -> [ReadyMadeSound] { library[id] ?? [] }

    /// A place on the pad, or the ready-made sound's spot it is as good as on.
    static func settled(_ place: TrackSound.Place, for id: TrackID) -> TrackSound.Place {
        let inside = TrackSound.Place(x: min(max(place.x, 0), 1), y: min(max(place.y, 0), 1))
        return all(for: id).map(\.spot).first { hypot($0.x - inside.x, $0.y - inside.y) < 0.03 } ?? inside
    }

    private static let library: [TrackID: [ReadyMadeSound]] = [
        .piano: sounds([
            ("Felt", [.high: -10, .highPlace: 0.2, .middle: -2, .low: 2, .start: 0.12, .width: -0.2]),
            ("Glass", [.blend: 0.28, .shape: 0.1, .high: 6, .low: -5, .fade: 0.4, .shimmer: 0.35, .speed: 0.3, .width: 0.4]),
            ("Tape Keys", [.high: -7, .highPlace: 0.4, .low: -3, .middle: 3, .shimmer: 0.55, .speed: 0.55]),
            ("Soft Synth", [.blend: 0.85, .shape: 0.35, .thickness: 0.6, .high: -6, .start: 0.25, .fade: 0.4, .shimmer: 0.3, .speed: 0.2, .width: 0.4]),
            ("Retro", [.blend: 0.8, .shape: 0.95, .thickness: 0.15, .high: -3, .low: -2, .punch: 0.2, .tremble: 0.35, .speed: 0.9])
        ]),
        .guitar: sounds([
            ("Muted", [.high: -9, .highPlace: 0.2, .low: 2, .fade: -0.7, .punch: 0.3]),
            ("Crystal", [.blend: 0.2, .shape: 0.3, .high: 7, .low: -4, .shimmer: 0.45, .speed: 0.35, .width: 0.5]),
            ("Old Radio", [.low: -12, .lowPlace: 0.8, .middle: 7, .middlePlace: 0.55, .high: -11, .highPlace: 0.3, .width: -1]),
            ("Soft Synth", [.blend: 0.8, .shape: 0.3, .thickness: 0.5, .high: -5, .start: 0.18, .fade: 0.35, .shimmer: 0.25, .speed: 0.2, .width: 0.3]),
            ("Buzz", [.blend: 0.7, .shape: 0.7, .thickness: 0.35, .middle: 3, .high: -2, .punch: 0.35])
        ]),
        .bass: sounds([
            ("Round", [.low: 4, .high: -10, .highPlace: 0.1, .middle: -3, .middlePlace: 0.6]),
            ("Rubber", [.blend: 0.35, .shape: 0.3, .middle: 4, .middlePlace: 0.35, .fade: -0.5, .punch: 0.6]),
            ("Tape Bass", [.low: 2, .lowPlace: 0.7, .high: -7, .highPlace: 0.3, .shimmer: 0.25, .speed: 0.4]),
            ("Deep Synth", [.blend: 0.85, .shape: 0.12, .low: 3, .high: -6, .fade: 0.15]),
            ("Growl", [.blend: 0.7, .shape: 0.7, .thickness: 0.3, .middle: 3, .middlePlace: 0.4, .punch: 0.3])
        ]),
        .drums: sounds([
            ("Brushed", [.high: -7, .highPlace: 0.5, .low: -2, .start: 0.06, .width: 0.2]),
            ("Crisp", [.high: 5, .highPlace: 0.7, .low: 1, .middle: -3, .punch: 0.5]),
            ("Dusty", [.high: -10, .highPlace: 0.4, .low: -4, .lowPlace: 0.3, .middle: 4, .middlePlace: 0.4, .width: -0.6]),
            ("Thump", [.blend: 0.6, .shape: 0.05, .octave: -0.15, .thickness: 0.6, .low: 4, .high: -4, .punch: 0.4]),
            ("Machine", [.blend: 0.9, .shape: 0.45, .thickness: 0.15, .punch: 0.4])
        ]),
        .keys: sounds([
            ("Soft", [.high: -9, .highPlace: 0.2, .start: 0.3, .fade: 0.3]),
            ("Glow", [.blend: 0.3, .shape: 0.2, .high: 4, .low: -3, .fade: 0.5, .shimmer: 0.5, .speed: 0.2, .width: 0.7]),
            ("Old Tape", [.low: -5, .middle: 3, .high: -8, .highPlace: 0.35, .shimmer: 0.6, .speed: 0.5]),
            ("Soft Synth", [.blend: 0.85, .shape: 0.4, .thickness: 0.8, .high: -7, .start: 0.35, .fade: 0.4, .width: 0.4]),
            ("Retro", [.blend: 0.8, .shape: 0.95, .thickness: 0.3, .high: -5, .tremble: 0.45, .speed: 0.9])
        ]),
        .lead: sounds([
            ("Distant", [.high: -8, .highPlace: 0.3, .low: -3, .start: 0.2, .fade: 0.3]),
            ("Bright", [.middle: 2, .middlePlace: 0.8, .high: 5, .punch: 0.2, .width: 0.3]),
            ("Old Radio", [.low: -12, .lowPlace: 0.8, .middle: 7, .middlePlace: 0.55, .high: -11, .highPlace: 0.3, .width: -1]),
            ("Soft Synth", [.blend: 0.85, .shape: 0.3, .thickness: 0.4, .high: -4, .start: 0.15, .fade: 0.35, .shimmer: 0.25, .speed: 0.3]),
            ("Whistle", [.blend: 0.9, .shape: 0, .start: 0.1, .fade: 0.2, .tremble: 0.25, .speed: 0.9])
        ]),
        .vibes: sounds([
            ("Muted", [.high: -8, .highPlace: 0.2, .fade: -0.6, .low: 2]),
            ("Glass", [.blend: 0.3, .shape: 0.05, .high: 6, .low: -4, .fade: 0.4, .shimmer: 0.4, .speed: 0.3, .width: 0.6]),
            ("Old Tape", [.low: -4, .middle: 3, .high: -8, .highPlace: 0.4, .shimmer: 0.6, .speed: 0.55]),
            ("Soft Synth", [.blend: 0.8, .shape: 0.3, .thickness: 0.5, .high: -5, .start: 0.2, .fade: 0.4, .width: 0.3]),
            ("Retro", [.blend: 0.75, .shape: 0.9, .high: -4, .tremble: 0.5, .speed: 0.9])
        ])
    ]

    /// Natural first, then the five given, each at its spot.
    private static func sounds(_ list: [(name: String, values: [SoundControl: Double])]) -> [ReadyMadeSound] {
        zip([("Natural", [:])] + list, spots).map { sound, spot in
            ReadyMadeSound(name: sound.name, spot: spot, values: SoundValues(sound.values))
        }
    }
}
