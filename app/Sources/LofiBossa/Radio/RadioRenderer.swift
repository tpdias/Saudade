import AVFoundation

/// Turns a stretch of notes into PCM. The station only needs this, so tests swap in a cheap fake.
protocol RadioRendering: AnyObject {
    var sampleRate: Double { get }
    /// Renders `song` from 0 to its `lengthSeconds`, plus `tail` seconds of ringing after it.
    /// Returns two channels, `(lengthSeconds + tail) × sampleRate` frames long.
    func render(_ song: SongSnapshot, tail: Double) async throws -> [[Float]]
}

/// Renders with a private `AudioEngine` (its own samplers, track effects and master chain, in
/// offline manual rendering), so live playback never stops or reloads its sequencer. Renders
/// run one at a time on a serial queue, off the main thread.
///
/// The background sound is not rendered here: the player mixes it live, so changing it is
/// heard at once. The vinyl noise is, since it belongs to the song's sound.
final class RadioRenderer: RadioRendering, @unchecked Sendable {
    let sampleRate = AudioEngine.renderRate
    private let queue = DispatchQueue(label: "radio.render", qos: .utility)
    private let soundBank: URL?
    /// Made on the queue on first use, and only ever touched there.
    private var engine: AudioEngine?

    init(soundBank: URL? = AudioEngine.defaultSoundBank) {
        self.soundBank = soundBank
    }

    func render(_ song: SongSnapshot, tail: Double) async throws -> [[Float]] {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                continuation.resume(with: Result { try renderNow(song, tail: tail) })
            }
        }
    }

    private func renderNow(_ song: SongSnapshot, tail: Double) throws -> [[Float]] {
        let audio = engine ?? AudioEngine(soundBank: soundBank)
        engine = audio
        audio.load(song)
        let anySolo = song.tracks.contains { $0.isSoloed }
        for track in song.tracks {
            let audible = anySolo ? track.isSoloed : !track.isMuted
            audio.setInstrument(track.id.program(for: track.instrument), for: track.id)
            audio.setVolume(audible ? track.volume : 0, for: track.id)
            audio.apply(track.effects, for: track.id)
        }
        var mix = song.effects
        mix.background = BackgroundSound()   // mixed live by the player instead
        audio.apply(mix)
        return try audio.renderPCM(tail: tail, includeVinyl: true, restartsLiveEngine: false)
    }
}
