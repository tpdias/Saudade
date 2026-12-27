import Foundation

/// A Band Meeting: the song plays, and each instrument speaks up at the moment it is talking
/// about, with its lane lit and the others a little quieter. About forty seconds. Everything said
/// comes from the notes, so it works on every device.
struct BandMeeting: Equatable, Sendable {
    struct Stop: Equatable, Sendable {
        var track: TrackID
        var fact: SongEars.Fact
        /// Where the instrument speaks up, in the song.
        var at: Double
    }

    var stops: [Stop]

    /// The song is heard this long before someone speaks, and this long after.
    static let lead = 1.5, stay = 5.5
    static let maxStops = 5
    /// How loud the others stay while one speaks.
    static let aside = 0.45

    /// Who speaks, in the order of the song: the remarks most worth making, two from one
    /// instrument at most, never two at the same moment.
    @MainActor
    init(_ ears: SongEars) {
        var out: [Stop] = []
        for fact in MoveBook.remarks(ears, limit: .max, perTrack: 2) {
            guard out.count < Self.maxStops, let track = fact.tracks.first, let part = ears.part(track) else { continue }
            // What is true all the way through is said a little after the part comes in.
            let at = fact.moment ?? min(part.enters + 4, part.leaves)
            guard !out.contains(where: { abs($0.at - at) < 3 }) else { continue }
            out.append(Stop(track: track, fact: fact, at: at))
        }
        stops = out.sorted { $0.at < $1.at }
    }

    /// The song's mix with one instrument in front.
    static func mix(_ song: SongSnapshot, front track: TrackID) -> MixState {
        var song = song
        for i in song.tracks.indices where song.tracks[i].id != track { song.tracks[i].volume *= aside }
        return MixState(song)
    }

    static func isAsked(_ message: String) -> Bool {
        OfflineChat.has(words, in: OfflineIdeas.fold(message))
    }

    // Folded: lower case, no accents.
    private static let words = ["band think", "band meeting", "band say", "meint die band", "denkt die band", "bandbesprechung", "opina la banda",
                                "piensa la banda", "reunion de la banda", "pense le groupe", "pense du groupe", "reunion du groupe", "pensa la band", "riunione della band",
                                "banda acha", "banda pensa", "reuniao da banda", "乐队怎么看", "乐队怎么想", "乐队会议"]
}
