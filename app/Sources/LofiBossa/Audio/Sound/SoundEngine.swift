import Foundation

/// What one instrument's strip is asked to do, in the units it works in. The main thread writes it
/// and the audio thread reads it; every number glides to its new value, so a half-new set for one
/// buffer is harmless.
struct StripTarget: Equatable {
    var blend: Float = 0
    var synthGain: Float = 1
    var shape: Float = 0
    var octave: Float = 0
    var thickness: Float = 0
    var lowGain: Float = 0, lowHz: Float = 155
    var middleGain: Float = 0, middleHz: Float = 1000
    var highGain: Float = 0, highHz: Float = 4900
    var start: Float = 0
    var attack: Float = 0.004           // seconds, from `start`
    var fade: Float = 0
    var release: Float = 0.2            // seconds, from `fade`
    var punch: Float = 0
    var shimmer: Float = 0
    var tremble: Float = 0
    var rate: Float = 0.5               // turns a second
    var width: Float = 0
    var gain: Float = 1
    var isDrums = false
    /// How far a held note sinks: a plucked instrument's synth layer dies down like it does.
    var sustain: Float = 0.9
}

extension StripTarget {
    /// `synthLevel`: decibels that make this instrument's synth as loud as its recording.
    init(_ values: SoundValues, for id: TrackID, level: Double, synthLevel: Double, beat: Double) {
        func place(_ control: SoundControl, _ low: Double, _ high: Double) -> Float { Float(low * pow(high / low, values[control])) }
        blend = Float(values[.blend])
        synthGain = Float(pow(10, synthLevel / 20))
        shape = Float(values[.shape])
        octave = Float(values[.octave])
        thickness = Float(values[.thickness])
        lowGain = Float(values[.low]); lowHz = place(.lowPlace, 60, 400)
        middleGain = Float(values[.middle]); middleHz = place(.middlePlace, 300, 3400)
        highGain = Float(values[.high]); highHz = place(.highPlace, 2000, 12000)
        start = Float(values[.start])
        attack = Float(0.004 * pow(250, values[.start]))
        release = Float(values[.fade] < 0 ? 0.2 * pow(0.15, -values[.fade]) : 0.2 * pow(12, values[.fade]))
        fade = Float(values[.fade])
        punch = Float(values[.punch])
        shimmer = Float(values[.shimmer])
        tremble = Float(values[.tremble])
        rate = Float(values.movementRate(beat: beat))
        width = Float(values[.width])
        gain = Float(pow(10, level / 20))
        isDrums = id == .drums
        sustain = switch id {
        case .keys, .lead: 0.9
        case .bass: 0.6
        default: 0.35
        }
    }
}

/// What the main thread and the audio thread leave for each other. Each field is written by only one
/// of them, and a value read a moment too early or late is harmless.
struct StripMailbox {
    static let scopeSize = 2048

    // From the main thread.
    var target = StripTarget()
    /// Counts the times the sound had to begin afresh, at `place` seconds into the song.
    var restarts = 0
    var place: Double = 0
    /// Counts the times every note had to end.
    var releases = 0
    var isWatched = false

    // From the audio thread, while `isWatched`: the level meter and the wave on screen.
    var peak: Float = 0
    var scopePosition = 0
    let scope = UnsafeMutablePointer<Float>.allocate(capacity: scopeSize)

    init() { scope.initialize(repeating: 0, count: Self.scopeSize) }

    /// The latest `count` samples (at most 2048), oldest first.
    func latest(_ count: Int) -> [Float] {
        let count = min(count, Self.scopeSize), end = scopePosition
        return (0..<count).map { scope[(end - count + $0) & (Self.scopeSize - 1)] }
    }
}

/// Everything the audio thread keeps for one instrument: the synth's voices, the movement's delay
/// line, the tone's filters. Plain memory with no classes, locks or allocation, so nothing in
/// `render` can make it wait. `SoundStrip` owns it.
///
/// In order: the recording's notes shaped -> blended with the synth -> tail -> shimmer -> tremble -> width -> tone -> punch.
/// With every control at neutral, `render` doesn't touch the sound at all.
struct SoundEngine {
    private struct Voice {
        var isOn = false
        var isReleasing = false
        var isDecaying = false
        var note: Int32 = 0
        var gain: Float = 0
        var envelope: Float = 0
        var phaseA: Float = 0, phaseB: Float = 0
        var softA: Float = 0, softB: Float = 0      // a gentle low-pass on each oscillator
        // Drums: a falling tone and a burst of noise.
        var tone: Float = 0, toneFall: Float = 0, toneHz: Float = 0
        var sweep: Float = 0, sweepFall: Float = 0
        var noise: Float = 0, noiseFall: Float = 0, noiseEdge: Float = 0, noiseLow: Float = 0
    }
    private struct Filter {
        var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
        var l1: Float = 0, l2: Float = 0, r1: Float = 0, r2: Float = 0
        var gain: Float = 0, hz: Float = 0      // what the numbers above were worked out for
    }

    static let voiceCount = 8
    /// Sounds are worked on this many samples at a time; within one, levels move in a straight line.
    static let block = 32
    private static let lineSize = 4096          // the shimmer's delay, a power of two

    private let voices = UnsafeMutablePointer<Voice>.allocate(capacity: voiceCount)
    private let left = UnsafeMutablePointer<Float>.allocate(capacity: block)
    private let right = UnsafeMutablePointer<Float>.allocate(capacity: block)
    private let lineL = UnsafeMutablePointer<Float>.allocate(capacity: lineSize)
    private let lineR = UnsafeMutablePointer<Float>.allocate(capacity: lineSize)
    private let tail = UnsafeMutablePointer<Float>.allocate(capacity: 4 * lineSize)
    private let filters = UnsafeMutablePointer<Filter>.allocate(capacity: 3)
    private let sine = WaveTables.table(shape: 0, level: 9)

    private let sampleRate: Float
    private let glide: Float
    private var now = StripTarget()
    private var bend: Float = 1
    private var expression: Float = 1
    private var random: UInt32 = 0x9E3779B9
    private var linePosition = 0
    private var usesLine = false
    private var fast: Float = 0, slow: Float = 0, punchGain: Float = 1
    private var tremor: Float = 1, tapL: Float = 0, tapR: Float = 0
    // The recording's notes: how many are held, and the two gains that shape them.
    private var held = 0, sinceOnset = Int.max / 2
    private var swell: Float = 1, gate: Float = 1
    private var tailPosition = 0, usesTail = false
    private var damp: (Float, Float, Float, Float) = (0, 0, 0, 0)
    private var clock: Double = 0               // seconds into the song

    private let mail: UnsafeMutablePointer<StripMailbox>
    private var target = StripTarget()
    private var restarts = 0, releases = 0      // how many of the mailbox's were done

    init(sampleRate: Double, mail: UnsafeMutablePointer<StripMailbox>) {
        self.mail = mail
        self.sampleRate = Float(sampleRate)
        glide = 1 - exp(-Float(Self.block) / (0.015 * Float(sampleRate)))
        voices.initialize(repeating: Voice(), count: Self.voiceCount)
        filters.initialize(repeating: Filter(), count: 3)
        for buffer in [left, right] { buffer.initialize(repeating: 0, count: Self.block) }
        tail.initialize(repeating: 0, count: 4 * Self.lineSize)
        for buffer in [lineL, lineR] { buffer.initialize(repeating: 0, count: Self.lineSize) }
    }

    func deallocate() {
        voices.deallocate(); filters.deallocate(); tail.deallocate()
        left.deallocate(); right.deallocate(); lineL.deallocate(); lineR.deallocate()
    }

    // MARK: Notes

    mutating func midi(_ status: UInt8, _ a: UInt8, _ b: UInt8) {
        switch status & 0xF0 {
        case 0x90 where b > 0:
            onset()
            start(note: a, velocity: b)
        case 0x80, 0x90:
            guard !now.isDrums else { return }   // a hit rings by itself
            held = max(held - 1, 0)
            for i in 0..<Self.voiceCount where voices[i].isOn && !voices[i].isReleasing && voices[i].note == Int32(a) {
                voices[i].isReleasing = true
                return
            }
        case 0xE0: bend = powf(2, (Float(Int(a) | Int(b) << 7) - 8192) / 8192 / 6)      // two semitones either way
        case 0xB0 where a == 11: expression = Float(b) * Float(b) / (127 * 127)
        case 0xB0 where a == 120 || a == 123: releaseAll()
        default: break
        }
    }

    /// The recording arrives with all its notes mixed, so a new one can't be faded in alone:
    /// everything dips as far as the new note is of all that sounds, then rises with it. The notes
    /// of one chord count as one.
    private mutating func onset() {
        if now.start > 0, sinceOnset > Int(0.02 * sampleRate) { swell = min(swell, Float(held) / Float(held + 1)) }
        if sinceOnset > Int(0.02 * sampleRate) { sinceOnset = 0 }
        if !now.isDrums { held += 1 }
        gate = 1
    }

    private mutating func releaseAll() {
        held = 0
        for i in 0..<Self.voiceCount { voices[i].isReleasing = true }
    }

    private mutating func start(note: UInt8, velocity: UInt8) {
        // A free voice, else the quietest one that is ending, else the quietest.
        var pick = 0, best = Float.infinity
        for i in 0..<Self.voiceCount {
            let v = voices[i], cost = !v.isOn ? -1 : (v.isReleasing ? 0 : 10) + v.envelope * v.gain
            if cost < best { best = cost; pick = i }
        }
        var v = voices[pick]
        if !v.isOn { v = Voice(); v.phaseB = 0.37 }     // a taken voice goes on from where it is: no click
        v.isOn = true; v.isReleasing = false; v.isDecaying = false
        v.note = Int32(note)
        let loudness = Float(velocity) / 127
        v.gain = loudness * loudness
        if now.isDrums { hit(&v, note: Int(note)) }
        voices[pick] = v
    }

    /// The drum the note stands for, as a falling tone and a burst of noise.
    private func hit(_ v: inout Voice, note: Int) {
        // tone (Hz, how loud, seconds), how much higher it starts, noise (how loud, seconds, how thin 0...1)
        let d: (hz: Float, tone: Float, ring: Float, sweep: Float, noise: Float, hiss: Float, thin: Float) = switch note {
        case 35, 36: (48, 1.3, 0.16, 3.2, 0.05, 0.01, 0.3)                          // kick
        case 38, 40: (185, 0.55, 0.09, 0.6, 0.75, 0.10, 0.25)                      // snare
        case 37, 39: (420, 0.45, 0.03, 0.3, 0.55, 0.05, 0.35)                      // side stick, clap
        case 41, 43, 45, 47, 48, 50: (70 * powf(1.13, Float(note - 41)), 0.9, 0.18, 0.7, 0.08, 0.03, 0.2)
        case 46: (0, 0, 0.01, 0, 0.5, 0.20, 0.85)                                  // open hat
        case 49, 51, 52, 53, 55, 57, 59: (0, 0, 0.01, 0, 0.45, 0.40, 0.75)         // cymbals
        case 42, 44, 54, 69, 70, 82: (0, 0, 0.01, 0, 0.5, 0.035, 0.85)             // closed hat, shakers
        default: (820, 0.5, 0.04, 0.1, 0.08, 0.015, 0.5)                           // sticks and blocks
        }
        let longer = (1 + 1.2 * now.thickness) * powf(3, now.fade)
        func fall(_ seconds: Float) -> Float { expf(-1 / (seconds * longer * sampleRate)) }
        v.envelope = 0
        v.toneHz = d.hz; v.tone = d.tone; v.toneFall = fall(d.ring)
        v.sweep = d.sweep; v.sweepFall = expf(-1 / (0.028 * sampleRate))
        v.noise = d.noise; v.noiseFall = fall(d.hiss); v.noiseEdge = 0.05 + 0.75 * d.thin
        v.phaseA = 0
    }

    // MARK: Sound

    /// Call once at the start of each buffer, before its notes.
    mutating func readMail() {
        target = mail.pointee.target
        if restarts != mail.pointee.restarts {
            restarts = mail.pointee.restarts
            clock = mail.pointee.place
            now = target
            bend = 1; expression = 1
            random = 0x9E3779B9
            voices.update(repeating: Voice(), count: Self.voiceCount)
            filters.update(repeating: Filter(), count: 3)
            usesLine = false; usesTail = false
            held = 0; sinceOnset = Int.max / 2; swell = 1; gate = 1
            fast = 0; slow = 0; punchGain = 1; tremor = 1; tapL = 0; tapR = 0
        }
        if releases != mail.pointee.releases {
            releases = mail.pointee.releases
            releaseAll()
        }
    }

    /// Nothing to do to the sound: every control is at neutral and has finished gliding there.
    private var isIdle: Bool {
        return now.blend == 0 && target.blend == 0 && now.shimmer == 0 && target.shimmer == 0
            && now.tremble == 0 && target.tremble == 0 && now.width == 0 && target.width == 0
            && now.lowGain == 0 && target.lowGain == 0 && now.middleGain == 0 && target.middleGain == 0
            && now.highGain == 0 && target.highGain == 0 && now.punch == 0 && target.punch == 0
            && now.gain == 1 && target.gain == 1
            && now.start == 0 && target.start == 0 && now.fade == 0 && target.fade == 0 && swell == 1 && gate == 1
    }

    /// Changes `count` samples in place. Returns whether it did anything.
    mutating func render(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ count: Int) -> Bool {
        let idle = isIdle
        if idle {
            now = target
            usesLine = false; usesTail = false
            if sinceOnset < Int.max / 2 { sinceOnset += count }
            clock += Double(count) / Double(sampleRate)
            dropSilentVoices()
        } else {
            var done = 0
            while done < count {
                let n = min(Self.block, count - done)
                process(l + done, r + done, n)
                done += n
            }
        }
        if mail.pointee.isWatched { watch(l, r, count) }
        return !idle
    }

    /// With the synth off, a note that ended is gone, and one still held starts anew if the synth
    /// comes up under it.
    private mutating func dropSilentVoices() {
        for i in 0..<Self.voiceCount where voices[i].isOn {
            voices[i].envelope = 0
            voices[i].isDecaying = false
            if voices[i].isReleasing || now.isDrums { voices[i].isOn = false }
        }
    }

    private mutating func process(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        let old = now
        move()
        let step = 1 / Float(n)

        shapeNotes(l, r, n)
        // Recording and synth, evenly loud all the way across.
        if old.blend > 0 || now.blend > 0 {
            left.update(repeating: 0, count: n); right.update(repeating: 0, count: n)
            for i in 0..<Self.voiceCount where voices[i].isOn {
                if now.isDrums { playHit(&voices[i], n) } else { playNote(&voices[i], n) }
            }
            let turn = Float.pi / 2
            var dry = cosf(old.blend * turn), wet = sinf(old.blend * turn) * old.synthGain * expression
            let dryStep = (cosf(now.blend * turn) - dry) * step
            let wetStep = (sinf(now.blend * turn) * now.synthGain * expression - wet) * step
            for i in 0..<n {
                l[i] = l[i] * dry + left[i] * wet
                r[i] = r[i] * dry + right[i] * wet
                dry += dryStep; wet += wetStep
            }
        } else {
            dropSilentVoices()
        }

        clock += Double(n) / Double(sampleRate)
        if now.fade > 0 || old.fade > 0 { ringOn(l, r, n, from: max(old.fade, 0)) } else { usesTail = false }
        if now.shimmer > 0 || old.shimmer > 0 || now.width > 0 || old.width > 0 { thicken(l, r, n, old) } else { usesLine = false }
        if now.tremble > 0 || old.tremble > 0 || tremor != 1 {
            let turn = Float((clock * Double(now.rate)).truncatingRemainder(dividingBy: 1))
            var aim = 1 - now.tremble * 0.75 * (0.5 - 0.5 * cosf(2 * .pi * turn))
            if now.tremble == 0 && tremor > 0.999 { aim = 1; tremor = 1 }
            // It glides, so a new speed (which puts the turn somewhere else) doesn't click.
            let next = tremor + (aim - tremor) * 0.25, change = (next - tremor) * step
            for i in 0..<n { let g = tremor + change * Float(i); l[i] *= g; r[i] *= g }
            tremor = next
        }
        if now.width < 0 || old.width < 0 {
            let a = 1 + min(old.width, 0), b = 1 + min(now.width, 0)
            for i in 0..<n {
                let middle = (l[i] + r[i]) * 0.5, side = (l[i] - r[i]) * 0.5 * (a + (b - a) * Float(i) * step)
                l[i] = middle + side; r[i] = middle - side
            }
        }
        filter(0, now.lowGain, now.lowHz, l, r, n)
        filter(1, now.middleGain, now.middleHz, l, r, n)
        filter(2, now.highGain, now.highHz, l, r, n)
        if now.punch > 0 || old.punch > 0 || punchGain != 1 { punch(l, r, n) }
        if old.gain != 1 || now.gain != 1 {
            for i in 0..<n { let g = old.gain + (now.gain - old.gain) * Float(i) * step; l[i] *= g; r[i] *= g }
        }
    }

    /// A step of the glide from where each control is to where it should be.
    private mutating func move() {
        func go(_ value: inout Float, _ aim: Float, _ near: Float = 0.0005) {
            value += (aim - value) * glide
            if abs(aim - value) < near { value = aim }
        }
        go(&now.blend, target.blend); go(&now.synthGain, target.synthGain); go(&now.shape, target.shape)
        go(&now.thickness, target.thickness)
        go(&now.lowGain, target.lowGain, 0.01); go(&now.middleGain, target.middleGain, 0.01); go(&now.highGain, target.highGain, 0.01)
        go(&now.lowHz, target.lowHz, 0.5); go(&now.middleHz, target.middleHz, 1); go(&now.highHz, target.highHz, 4)
        go(&now.punch, target.punch); go(&now.shimmer, target.shimmer); go(&now.tremble, target.tremble)
        go(&now.width, target.width); go(&now.gain, target.gain)
        go(&now.octave, target.octave)
        go(&now.start, target.start); go(&now.fade, target.fade)
        now.attack = target.attack; now.release = target.release
        now.rate = target.rate; now.isDrums = target.isDrums; now.sustain = target.sustain
    }

    /// Start and a short Fade on the recording: each new note swells in, and once the last one is let
    /// go (or, for the drums, after every hit) the sound closes early.
    private mutating func shapeNotes(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        if sinceOnset < Int.max / 2 { sinceOnset += n }
        guard now.start > 0 || now.fade < 0 || swell != 1 || gate != 1 else { return }
        let rise = now.start > 0 ? 1 - expf(-1.6 / (now.attack * sampleRate)) : 0.01
        let closing = now.fade < 0 && held == 0
        let time = now.isDrums ? 0.6 * powf(0.12, -now.fade) : now.release
        let fall = closing ? expf(-3 / (time * sampleRate)) : 1
        for i in 0..<n {
            swell += (1 - swell) * rise
            gate = closing ? gate * fall : gate + (1 - gate) * 0.02
            l[i] *= swell * gate; r[i] *= swell * gate
        }
        if swell > 0.9995 { swell = 1 }
        if !closing && gate > 0.9995 { gate = 1 }
    }

    /// A long Fade: what was played rings on, in four delays that feed each other and lose a little
    /// every time around.
    private mutating func ringOn(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, from old: Float) {
        let mask = Self.lineSize - 1, size = Self.lineSize
        if !usesTail {
            usesTail = true
            tail.update(repeating: 0, count: 4 * size)
            damp = (0, 0, 0, 0)
        }
        let seconds = 0.5 * powf(5, max(now.fade, 0))
        func keep(_ delay: Float) -> Float { powf(10, -3 * delay / (seconds * sampleRate)) }
        let (g0, g1, g2, g3) = (keep(1117), keep(1559), keep(2011), keep(2633))
        var wet = old * 0.55
        let step = (max(now.fade, 0) * 0.55 - wet) / Float(n)
        for i in 0..<n {
            let p = tailPosition
            damp.0 += (tail[(p - 1117) & mask] - damp.0) * 0.45
            damp.1 += (tail[size + ((p - 1559) & mask)] - damp.1) * 0.45
            damp.2 += (tail[2 * size + ((p - 2011) & mask)] - damp.2) * 0.45
            damp.3 += (tail[3 * size + ((p - 2633) & mask)] - damp.3) * 0.45
            let a = damp.0 * g0, b = damp.1 * g1, c = damp.2 * g2, d = damp.3 * g3
            let x = l[i] * 0.5, y = r[i] * 0.5
            tail[p] = x + (a + b + c + d) * 0.5
            tail[size + p] = y + (a - b + c - d) * 0.5
            tail[2 * size + p] = x + (a + b - c - d) * 0.5
            tail[3 * size + p] = y + (a - b - c + d) * 0.5
            l[i] += (a + c) * wet; r[i] += (b + d) * wet
            wet += step
            tailPosition = (p + 1) & mask
        }
    }

    private func playNote(_ v: inout Voice, _ n: Int) {
        let hz = 440 * powf(2, (Float(v.note) - 69) / 12 + now.octave) * bend
        let detune = 1 + 0.007 * now.thickness
        let cycle = min(hz / sampleRate, 0.45), stepA = cycle * detune, stepB = cycle / detune
        let place = now.shape * Float(WaveTables.shapes - 1), first = min(Int(place), WaveTables.shapes - 2), mix = place - Float(first)
        let level = WaveTables.level(cyclesPerSample: cycle)
        let a = WaveTables.table(shape: first, level: level), b = WaveTables.table(shape: first + 1, level: level)
        let second = min(now.thickness * 2, 1), main = 1 / (1 + 0.45 * second)
        let soft = 1 - expf(-2 * .pi * min(1500 + 5 * hz, 16000) / sampleRate)
        let rise = 1.25 * (1 - expf(-1.6 / (now.attack * sampleRate)))
        let sink = 1 - expf(-1 / (0.9 * sampleRate)), fall = 1 - expf(-4 / (now.release * sampleRate))
        let size = Float(WaveTables.size)
        for i in 0..<n {
            if v.isReleasing {
                v.envelope -= v.envelope * fall
            } else if v.isDecaying {
                v.envelope += (now.sustain - v.envelope) * sink
            } else {
                v.envelope += (1.25 - v.envelope) * rise / 1.25
                if v.envelope >= 1 { v.envelope = 1; v.isDecaying = true }
            }
            func read(_ phase: Float) -> Float {
                let p = phase * size, k = min(Int(p), WaveTables.size - 1), t = p - Float(k)
                let x = a[k] + (a[k + 1] - a[k]) * t, y = b[k] + (b[k + 1] - b[k]) * t
                return x + (y - x) * mix
            }
            v.softA += (read(v.phaseA) - v.softA) * soft
            v.phaseA += stepA; if v.phaseA >= 1 { v.phaseA -= 1 }
            v.softB += (read(v.phaseB) - v.softB) * soft
            v.phaseB += stepB; if v.phaseB >= 1 { v.phaseB -= 1 }
            // The second voice leans to the other side.
            let g = v.envelope * v.gain * main * 0.25, x = v.softA, y = v.softB * second
            left[i] += (x + y * 0.55) * g
            right[i] += (x * (1 - 0.25 * second) + y) * g
        }
        if v.isReleasing && v.envelope < 0.0002 { v = Voice() }
    }

    private mutating func playHit(_ v: inout Voice, _ n: Int) {
        let pitch = powf(2, now.octave), drive = 1 + 5 * now.shape, even = 1 / (1 + 0.4 * now.shape)
        let rise = 1 - expf(-3 / (max(now.attack - 0.0035, 0.0005) * 0.4 * sampleRate))
        let size = Float(WaveTables.size)
        for i in 0..<n {
            v.envelope += (1 - v.envelope) * rise
            var x: Float = 0
            if v.toneHz > 0 {
                let p = v.phaseA * size, k = min(Int(p), WaveTables.size - 1)
                let s = (sine[k] + (sine[k + 1] - sine[k]) * (p - Float(k))) * drive
                x = s / (1 + abs(s)) * (1 + 1 / drive) * even * 1.3 * v.tone
                v.phaseA += v.toneHz * pitch * (1 + v.sweep) / sampleRate
                if v.phaseA >= 1 { v.phaseA -= 1 }
                v.tone *= v.toneFall; v.sweep *= v.sweepFall
            }
            random ^= random << 13; random ^= random >> 17; random ^= random << 5
            let white = Float(Int32(bitPattern: random)) / Float(Int32.max)
            v.noiseLow += (white - v.noiseLow) * v.noiseEdge
            x += (white - v.noiseLow) * v.noise
            v.noise *= v.noiseFall
            x *= v.envelope * v.gain * 0.5
            left[i] += x; right[i] += x
        }
        if v.tone < 0.0003 && v.noise < 0.0003 { v = Voice() }
    }

    /// The shimmer (two copies whose delay sways, one each side) and the extra width (a late copy
    /// added to one side and taken from the other, so it vanishes in mono).
    private mutating func thicken(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int, _ old: StripTarget) {
        let mask = Self.lineSize - 1
        let turn = Float((clock * Double(now.rate)).truncatingRemainder(dividingBy: 1)) * 2 * .pi
        // A quicker sway is a smaller one, or fast shimmer would sound out of tune.
        let depth = sampleRate * min(0.0035, 0.0014 / max(now.rate, 0.05)) * 0.9, base = sampleRate * 0.011
        let aimL = base + depth * sinf(turn), aimR = base + depth * cosf(turn)
        if !usesLine {
            usesLine = true
            lineL.update(repeating: 0, count: Self.lineSize); lineR.update(repeating: 0, count: Self.lineSize)
            tapL = aimL; tapR = aimR
        }
        let nextL = tapL + (aimL - tapL) * 0.05, nextR = tapR + (aimR - tapR) * 0.05
        let stepL = (nextL - tapL) / Float(n), stepR = (nextR - tapR) / Float(n)
        var wet = old.shimmer * 0.7, wide = max(old.width, 0)
        let wetStep = (now.shimmer * 0.7 - wet) / Float(n), wideStep = (max(now.width, 0) - wide) / Float(n)
        let late = Int(sampleRate * 0.013)
        for i in 0..<n {
            lineL[linePosition] = l[i]; lineR[linePosition] = r[i]
            func tap(_ line: UnsafeMutablePointer<Float>, _ delay: Float) -> Float {
                let k = Int(delay), t = delay - Float(k)
                let x = line[(linePosition - k) & mask]
                return x + (line[(linePosition - k - 1) & mask] - x) * t
            }
            let keep = 1 - 0.3 * wet
            var x = l[i] * keep + tap(lineL, tapL) * wet, y = r[i] * keep + tap(lineR, tapR) * wet
            let copy = (lineL[(linePosition - late) & mask] + lineR[(linePosition - late) & mask]) * 0.25 * wide
            let middle = (x + y) * 0.5, side = (x - y) * 0.5 * (1 + 0.6 * wide) + copy
            if wide > 0 { x = middle + side; y = middle - side }
            l[i] = x; r[i] = y
            tapL += stepL; tapR += stepR; wet += wetStep; wide += wideStep
            linePosition = (linePosition + 1) & mask
        }
        tapL = nextL; tapR = nextR
    }

    /// One band of the tone: 0 a low shelf, 1 a bell, 2 a high shelf.
    private func filter(_ band: Int, _ gain: Float, _ hz: Float, _ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        var f = filters[band]
        guard gain != 0 || f.gain != 0 else { return }
        if f.gain != gain || f.hz != hz {
            let c = ToneBand(band, gain: Double(gain), hz: Double(hz), sampleRate: Double(sampleRate))
            f.b0 = Float(c.b0); f.b1 = Float(c.b1); f.b2 = Float(c.b2); f.a1 = Float(c.a1); f.a2 = Float(c.a2)
            f.gain = gain; f.hz = hz
        }
        for i in 0..<n {
            let x = l[i], y = f.b0 * x + f.l1
            f.l1 = f.b1 * x - f.a1 * y + f.l2; f.l2 = f.b2 * x - f.a2 * y
            l[i] = y
            let u = r[i], w = f.b0 * u + f.r1
            f.r1 = f.b1 * u - f.a1 * w + f.r2; f.r2 = f.b2 * u - f.a2 * w
            r[i] = w
        }
        // Numbers too small to hear are slow to work with.
        if abs(f.l1) < 1e-15 { f.l1 = 0 }; if abs(f.l2) < 1e-15 { f.l2 = 0 }
        if abs(f.r1) < 1e-15 { f.r1 = 0 }; if abs(f.r2) < 1e-15 { f.r2 = 0 }
        if gain == 0 { f = Filter() }
        filters[band] = f
    }

    /// Turns up the instant where a note begins and down a little what follows.
    private mutating func punch(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        let quick = 1 - expf(-1 / (0.0008 * sampleRate)), lazy = 1 - expf(-1 / (0.025 * sampleRate))
        let fall = 1 - expf(-1 / (0.09 * sampleRate))
        for i in 0..<n {
            let x = max(abs(l[i]), abs(r[i]))
            fast += (x - fast) * (x > fast ? quick : fall)
            slow += (x - slow) * (x > slow ? lazy : fall)
        }
        if fast < 1e-6 { fast = 0; slow = 0 }
        let rise = fast > 0.0005 ? fast / (slow + 0.0005) : 1
        let aim = now.punch == 0 ? 1 : min(powf(max(rise, 1), 0.6 * now.punch), 1 + 1.2 * now.punch) * (1 - 0.2 * now.punch)
        var next = punchGain + (aim - punchGain) * 0.5
        if now.punch == 0 && abs(next - 1) < 0.0005 { next = 1 }
        let change = (next - punchGain) / Float(n)
        for i in 0..<n { let g = punchGain + change * Float(i); l[i] *= g; r[i] *= g }
        punchGain = next
    }

    // MARK: Watching

    private func watch(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ count: Int) {
        let scope = mail.pointee.scope
        var top: Float = 0, position = mail.pointee.scopePosition
        for i in 0..<count {
            top = max(top, abs(l[i]), abs(r[i]))
            scope[position] = (l[i] + r[i]) * 0.5
            position = (position + 1) & (StripMailbox.scopeSize - 1)
        }
        mail.pointee.scopePosition = position
        // Falls by half in a tenth of a second, so a screen that looks 60 times a second sees every hit.
        mail.pointee.peak = max(top, mail.pointee.peak * powf(0.5, Float(count) / (0.1 * sampleRate)))
    }
}

/// The numbers of one tone band (the well-known "cookbook" filters), also used to draw its curve.
struct ToneBand {
    let b0, b1, b2, a1, a2: Double
    private let sampleRate: Double

    init(_ band: Int, gain: Double, hz: Double, sampleRate: Double = 44100) {
        self.sampleRate = sampleRate
        let a = pow(10, gain / 40), w = 2 * Double.pi * hz / sampleRate, c = cos(w)
        let alpha = sin(w) / 2 * (band == 1 ? 1 / 0.8 : 2.0.squareRoot()), root = 2 * a.squareRoot() * alpha
        let n0, n1, n2, d0, d1, d2: Double
        switch band {
        case 1:
            (n0, n1, n2) = (1 + alpha * a, -2 * c, 1 - alpha * a)
            (d0, d1, d2) = (1 + alpha / a, -2 * c, 1 - alpha / a)
        default:
            let s: Double = band == 0 ? 1 : -1      // the high shelf mirrors the low one
            n0 = a * ((a + 1) - s * (a - 1) * c + root)
            n1 = s * 2 * a * ((a - 1) - s * (a + 1) * c)
            n2 = a * ((a + 1) - s * (a - 1) * c - root)
            d0 = (a + 1) + s * (a - 1) * c + root
            d1 = -s * 2 * ((a - 1) + s * (a + 1) * c)
            d2 = (a + 1) + s * (a - 1) * c - root
        }
        b0 = n0 / d0; b1 = n1 / d0; b2 = n2 / d0; a1 = d1 / d0; a2 = d2 / d0
    }

    /// Decibels this band adds at a frequency.
    func gain(at hz: Double) -> Double {
        let w = 2 * Double.pi * hz / sampleRate
        func size(_ x: Double, _ y: Double, _ z: Double) -> Double {
            let re = x + y * cos(w) + z * cos(2 * w), im = y * sin(w) + z * sin(2 * w)
            return re * re + im * im
        }
        return 10 * log10(size(b0, b1, b2) / size(1, a1, a2))
    }
}
