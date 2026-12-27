import Foundation

/// A sound for the whole band: one of the ready-made sounds for each instrument.
struct BandSound: Hashable, Identifiable {
    /// The English name, which is also what identifies it.
    let name: String
    /// The ready-made sound's name for each instrument.
    let parts: [TrackID: String]
    var id: String { name }
    var title: String { localizedName(name) }

    /// nil: as recorded, like a track nobody has touched.
    func sound(for id: TrackID) -> TrackSound? {
        guard let name = parts[id], let sound = ReadyMadeSound.all(for: id).first(where: { $0.name == name }) else { return nil }
        let track = TrackSound(sound)
        return track == TrackSound() ? nil : track
    }

    static let all: [BandSound] = [
        BandSound("Natural", piano: "Natural", guitar: "Natural", bass: "Natural", drums: "Natural", keys: "Natural", lead: "Natural", vibes: "Natural"),
        BandSound("Late Night", piano: "Felt", guitar: "Muted", bass: "Round", drums: "Brushed", keys: "Soft", lead: "Distant", vibes: "Muted"),
        BandSound("Old Tape", piano: "Tape Keys", guitar: "Old Radio", bass: "Tape Bass", drums: "Dusty", keys: "Old Tape", lead: "Old Radio", vibes: "Old Tape"),
        BandSound("Glass", piano: "Glass", guitar: "Crystal", bass: "Rubber", drums: "Crisp", keys: "Glow", lead: "Bright", vibes: "Glass"),
        BandSound("Synth", piano: "Soft Synth", guitar: "Soft Synth", bass: "Deep Synth", drums: "Machine", keys: "Soft Synth", lead: "Soft Synth", vibes: "Soft Synth"),
        BandSound("Retro", piano: "Retro", guitar: "Buzz", bass: "Growl", drums: "Thump", keys: "Retro", lead: "Whistle", vibes: "Retro")
    ]

    private init(_ name: String, piano: String, guitar: String, bass: String, drums: String, keys: String, lead: String, vibes: String) {
        self.name = name
        parts = [.piano: piano, .guitar: guitar, .bass: bass, .drums: drums, .keys: keys, .lead: lead, .vibes: vibes]
    }
}
