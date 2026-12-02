import Accelerate
import Foundation

/// A piece of the station's audio, ready to schedule: stereo PCM plus where in which song it is.
struct RadioSegment {
    /// Where a song (or a stretch of one) begins inside the segment.
    struct Mark: Equatable {
        var frame: Int
        var songID: Int
        var songTime: Double
        /// Frames over which this song fades in over the one before (0 = continues seamlessly).
        var crossfadeFrames: Int
        var isFiller: Bool
    }

    var channels: [[Float]]
    var marks: [Mark]

    var frameCount: Int { channels.first?.count ?? 0 }
    func seconds(at sampleRate: Double) -> Double { Double(frameCount) / sampleRate }
}

/// Joins rendered stretches into one continuous stream (pure sample processing, no audio
/// objects, so it is tested on its own):
///
/// - Same song: each stretch's tail (note releases, reverb past its end) is overlap-added onto
///   the start of the next one, so a note held across a stretch boundary keeps ringing.
/// - New song: the last `crossfade` seconds of the old song fade out while the new one fades
///   in, with equal-power (quarter-sine / quarter-cosine) curves.
///
/// To be able to crossfade, the last `crossfade` seconds of what it has (plus the tail) are
/// always held back as `carry`; `append` returns everything before that.
struct RadioMixer {
    let sampleRate: Double
    let crossfade: Double

    /// Held-back audio: `carryBodyFrames` of song, then the tail ringing past it.
    private(set) var carry: [[Float]] = [[], []]
    private(set) var carryBodyFrames = 0
    /// The song position the carry starts at (for the next segment's first mark).
    private var carryMark: RadioSegment.Mark?

    init(sampleRate: Double, crossfade: Double = 4) {
        self.sampleRate = sampleRate
        self.crossfade = crossfade
    }

    var crossfadeFrames: Int { Int(crossfade * sampleRate) }
    var carrySeconds: Double { Double(carryBodyFrames) / sampleRate }
    var isEmpty: Bool { carry[0].isEmpty }

    /// Adds a rendered stretch: `pcm` is `bodyFrames` of music followed by its tail.
    /// `songID`/`songTime` say what it is. Returns the audio that is now final, if any.
    mutating func append(_ pcm: [[Float]], bodyFrames: Int, startsNewSong: Bool, songID: Int,
                         songTime: Double, isFiller: Bool = false) -> RadioSegment? {
        precondition(pcm.count == 2, "stereo only")
        let length = pcm[0].count
        let bodyFrames = min(bodyFrames, length)
        var combined: [[Float]]
        var marks: [RadioSegment.Mark] = []
        let bodyEnd: Int

        if isEmpty {
            combined = pcm
            bodyEnd = bodyFrames
            marks.append(.init(frame: 0, songID: songID, songTime: songTime, crossfadeFrames: 0, isFiller: isFiller))
        } else if !startsNewSong {
            // Overlap-add: the next stretch starts where the carry's body ends.
            let offset = carryBodyFrames
            let total = max(carry[0].count, offset + length)
            combined = carry.map { $0 + [Float](repeating: 0, count: total - $0.count) }
            for c in 0..<2 { Self.add(pcm[c], into: &combined[c], at: offset) }
            bodyEnd = offset + bodyFrames
            if let carryMark { marks.append(carryMark) }
            marks.append(.init(frame: offset, songID: songID, songTime: songTime, crossfadeFrames: 0, isFiller: isFiller))
        } else {
            // Crossfade: the new song begins where the carry begins and fades in as it fades out.
            let fade = min(carryBodyFrames, crossfadeFrames, max(bodyFrames, 1))
            // Equal power: the old fades on a quarter cosine, the new on a quarter sine.
            var angle = [Float](repeating: 0, count: fade)
            var start: Float = 0, step = Float.pi / 2 / Float(max(fade, 1))
            vDSP_vramp(&start, &step, &angle, 1, vDSP_Length(fade))
            let fadeOut = vForce.cos(angle), fadeIn = vForce.sin(angle)
            combined = pcm
            for c in 0..<2 {
                combined[c].withUnsafeMutableBufferPointer { new in
                    vDSP_vmul(new.baseAddress!, 1, fadeIn, 1, new.baseAddress!, 1, vDSP_Length(fade))
                }
                let old = vDSP.multiply(Array(carry[c].prefix(fade)), fadeOut)
                Self.add(old, into: &combined[c], at: 0)
            }
            bodyEnd = bodyFrames
            if let carryMark { marks.append(carryMark) }
            marks.append(.init(frame: 0, songID: songID, songTime: songTime, crossfadeFrames: fade, isFiller: isFiller))
        }

        // Hold back the last `crossfade` of body (and the tail after it) for what comes next.
        let emitEnd = max(0, bodyEnd - crossfadeFrames)
        carry = combined.map { Array($0[emitEnd...]) }
        carryBodyFrames = bodyEnd - emitEnd
        // Two overlapping peaks must not wrap.
        for c in 0..<2 where emitEnd > 0 {
            var low: Float = -1, high: Float = 1
            combined[c].withUnsafeMutableBufferPointer { samples in
                vDSP_vclip(samples.baseAddress!, 1, &low, &high, samples.baseAddress!, 1, vDSP_Length(emitEnd))
            }
        }
        let emitted = combined.map { Array($0[0..<emitEnd]) }

        // The carry now starts at emitEnd: the song there is the last mark at or before it.
        let lastMark = marks.last { $0.frame <= emitEnd } ?? marks[marks.count - 1]
        let carrySongTime = lastMark.songTime + Double(emitEnd - lastMark.frame) / sampleRate
        carryMark = .init(frame: 0, songID: lastMark.songID, songTime: carrySongTime, crossfadeFrames: 0,
                          isFiller: lastMark.isFiller)

        guard emitEnd > 0 else { return nil }
        return RadioSegment(channels: emitted, marks: marks.filter { $0.frame < emitEnd })
    }

    /// Everything held back, faded out over its body (for when the station stops for good).
    mutating func flush() -> RadioSegment? {
        guard !isEmpty else { return nil }
        var out = carry.map { Array($0.prefix(carryBodyFrames)) }
        for c in 0..<2 {
            ExportProcessing.applyFades(&out[c], sampleRate: sampleRate, fadeIn: 0, fadeOut: carrySeconds)
        }
        let mark = carryMark
        carry = [[], []]
        carryBodyFrames = 0
        carryMark = nil
        guard !out[0].isEmpty else { return nil }
        return RadioSegment(channels: out, marks: mark.map { [$0] } ?? [])
    }

    /// `destination[offset...] += source` (destination must be long enough). Accelerate, so
    /// joining 30 s of audio takes milliseconds on the main actor even in a debug build (the
    /// plain loops took 0.5–1 s there and froze the UI each time a stretch came in).
    private static func add(_ source: [Float], into destination: inout [Float], at offset: Int) {
        let count = min(source.count, destination.count - offset)
        guard count > 0 else { return }
        source.withUnsafeBufferPointer { src in
            destination.withUnsafeMutableBufferPointer { dst in
                let d = dst.baseAddress! + offset
                vDSP_vadd(src.baseAddress!, 1, d, 1, d, 1, vDSP_Length(count))
            }
        }
    }

    mutating func reset() {
        carry = [[], []]
        carryBodyFrames = 0
        carryMark = nil
    }
}
