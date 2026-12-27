import Foundation

/// One control of an instrument's sound: what the Character pad moves and "Shape It Yourself" lets
/// a hand set. The raw values are saved in projects.
enum SoundControl: String, CaseIterable {
    // Wave: the synth blended with the recorded instrument.
    case blend          // 0 the instrument alone, 1 the synth alone
    case shape          // 0 round (sine), then triangle, saw, 1 sharp (square)
    case octave         // -1, 0 or 1; for the drums a pitch anywhere between
    case thickness      // a second, slightly detuned voice; longer hits for the drums
    // Tone: decibels, and where each band sits in its range (0...1).
    case low, lowPlace, middle, middlePlace, high, highPlace
    // Shape: how a note begins and ends.
    case start          // 0 as recorded, 1 a slow swell
    case fade           // -1 cut short, 0 as recorded, 1 a long tail
    case punch          // the first instant of each note stands out
    // Movement
    case shimmer        // chorus
    case tremble        // volume
    case speed          // see `SoundValues.movementRate`
    case onBeat         // 1 the speed follows the song's beat, 0 it is free
    // Space
    case width          // -1 one point, 0 as recorded, 1 wide

    var range: ClosedRange<Double> {
        switch self {
        case .octave, .fade, .width: -1...1
        case .low, .middle, .high: -12...12
        default: 0...1
        }
    }

    /// Where the control does nothing (or, for a place or a speed, where it starts).
    var neutral: Double {
        switch self {
        case .lowPlace, .middlePlace, .highPlace, .speed: 0.5
        case .onBeat: 1
        default: 0
        }
    }
}

extension SoundControl {
    /// The band a tone place moves through, low to high in even steps of pitch.
    var hertz: ClosedRange<Double>? {
        switch self {
        case .lowPlace: 60...400
        case .middlePlace: 300...3400
        case .highPlace: 2000...12000
        default: nil
        }
    }
    func hertz(at value: Double) -> Double {
        guard let hertz else { return 0 }
        return hertz.lowerBound * pow(hertz.upperBound / hertz.lowerBound, value)
    }
    func value(atHertz hz: Double) -> Double {
        guard let hertz else { return neutral }
        return min(max(log(hz / hertz.lowerBound) / log(hertz.upperBound / hertz.lowerBound), 0), 1)
    }
}

/// A sound the player saved under a name, for any song's same instrument: how it was shaped and its
/// effects. Not where it sits from left to right, which belongs to the song.
struct SavedSound: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    let track: TrackID
    let sound: TrackSound?
    let effects: TrackEffects

    init(name: String, of track: Track) {
        self.name = name
        self.track = track.id
        sound = track.sound
        effects = Self.unplaced(track.effects)
    }

    func matches(_ track: Track) -> Bool {
        track.id == self.track && track.sound == sound && Self.unplaced(track.effects) == effects
    }
    private static func unplaced(_ effects: TrackEffects) -> TrackEffects {
        var effects = effects
        effects.pan = 0
        return effects
    }
}

/// A value for every control. Neutral ones leave the recorded instrument exactly as it is.
struct SoundValues: Hashable {
    private var changed: [SoundControl: Double] = [:]

    init(_ values: [SoundControl: Double] = [:]) {
        for (control, value) in values { self[control] = value }
    }

    subscript(control: SoundControl) -> Double {
        get { changed[control] ?? control.neutral }
        set {
            let value = min(max(newValue.isFinite ? newValue : control.neutral, control.range.lowerBound), control.range.upperBound)
            changed[control] = value == control.neutral ? nil : value
        }
    }

    /// How fast shimmer and tremble move, in turns a second: once a bar, half note, beat or
    /// eighth, or anywhere from a turn in ten seconds to eight a second when free.
    func movementRate(beat: Double) -> Double {
        guard self[.onBeat] >= 0.5 else { return 0.1 * pow(80, self[.speed]) }
        let beats = [4.0, 2, 1, 0.5][min(Int(self[.speed] * 4), 3)]
        return 1 / (beats * max(beat, 0.1))
    }
}

/// How the player shaped one instrument: a place on the Character pad, and the controls set by
/// hand, which keep their value wherever the pad goes. A track without one (every song made before
/// the Mixer) sounds as it always did.
struct TrackSound: Codable, Hashable {
    /// 0...1 from the left and from the bottom. The ready-made sounds each have a spot on the pad;
    /// between them the sound is a mix of the nearest ones.
    struct Place: Codable, Hashable {
        var x: Double
        var y: Double
    }

    var pad: Place
    private var byHand: [String: Double] = [:]

    init(pad: Place = ReadyMadeSound.naturalSpot) { self.pad = pad }
    init(_ sound: ReadyMadeSound) { self.init(pad: sound.spot) }

    /// The value a control was set to by hand; nil: the pad decides.
    subscript(control: SoundControl) -> Double? {
        get { byHand[control.rawValue] }
        set { byHand[control.rawValue] = newValue }
    }

    var hasHandSetControls: Bool { !byHand.isEmpty }

    /// What every control is at, on this instrument.
    func values(for id: TrackID) -> SoundValues {
        var values = ReadyMadeSound.values(at: pad, for: id)
        for control in SoundControl.allCases { if let value = self[control] { values[control] = value } }
        // Notes can only be whole octaves away; the drums have no key to be out of.
        if id != .drums { values[.octave] = values[.octave].rounded() }
        return values
    }

    /// Decibels that keep every place on the pad as loud as the untouched instrument.
    func level(for id: TrackID, program: UInt8, in bank: URL?) -> Double {
        zip(ReadyMadeSound.weights(at: pad), SoundLevels.readyMade(id, program: program, in: bank)).reduce(0) { $0 + $1.0 * $1.1 }
    }

    /// The ready-made sound this is, if nothing was changed since it was picked.
    func readyMade(for id: TrackID) -> ReadyMadeSound? {
        hasHandSetControls ? nil : ReadyMadeSound.all(for: id).first { $0.spot == pad }
    }

    /// The two ready-made sounds that count the most here, and how much of the two the first is.
    private func nearest(for id: TrackID) -> (first: String, second: String?, share: Double)? {
        let near = zip(ReadyMadeSound.all(for: id), ReadyMadeSound.weights(at: pad)).sorted { $0.1 > $1.1 }
        guard near.count > 1 else { return nil }
        let isOnSpot = near[0].1 == 1
        return (near[0].0.title, isOnSpot ? nil : near[1].0.title, near[0].1 / (near[0].1 + near[1].1))
    }
    /// Its name where there is little room: "Felt", "Felt + Glass" between two, "Felt, Edited" once
    /// a control was set by hand.
    func title(for id: TrackID) -> String {
        guard let near = nearest(for: id) else { return L("My Sound") }
        if hasHandSetControls { return L("\(near.first), Edited") }
        return near.second.map { "\(near.first) + \($0)" } ?? near.first
    }
    /// Where it is on the pad, in a sentence's words: "Mostly Felt, a little Glass".
    func description(for id: TrackID) -> String {
        guard !hasHandSetControls, let near = nearest(for: id), let second = near.second else { return title(for: id) }
        return near.share >= 0.62 ? L("Mostly \(near.first), a little \(second)") : L("Between \(near.first) and \(second)")
    }
}

extension TrackSound {
    private enum CodingKeys: String, CodingKey { case pad, byHand }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pad = try c.decodeIfPresent(Place.self, forKey: .pad) ?? ReadyMadeSound.naturalSpot
        byHand = try c.decodeIfPresent([String: Double].self, forKey: .byHand) ?? [:]
    }
}
