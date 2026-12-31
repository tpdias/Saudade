import Foundation
import simd

/// How the clay character holds itself in one frame: only numbers, so any two poses can be mixed.
/// Lengths are in heads: 1 is the radius of its head. Its left and right are the viewer's.
struct ClayPose: Equatable {
    // The head, in radians: a nod down, a turn to the right, a tilt to the right.
    var nod: Float = 0, turn: Float = 0, tilt: Float = 0
    /// The whole of it up and down, and how much it is pressed flat.
    var lift: Float = 0, squash: Float = 0
    /// The body leaning to the right, in radians, and the shoulders pulled up.
    var lean: Float = 0, shrug: Float = 0

    /// 0 shut, 1 open.
    var eyes: Float = 0
    /// What shut eyes look like: 1 laughing, -1 asleep.
    var joy: Float = 1
    /// Where it looks, -1...1 each way.
    var gaze = SIMD2<Float>.zero
    /// -1 sad, 1 a broad smile.
    var smile: Float = 0.75
    /// 0 shut, 1 singing.
    var mouth: Float = 0

    /// Where its wrists are, seen from the middle of its head.
    var leftHand = SIMD3<Float>(-0.92, -2.92, 1.2), rightHand = SIMD3<Float>(0.92, -2.92, 1.2)
    /// 0 lying flat, 1 held up with the palm to the front, -1 held up with the palm to itself.
    var leftPalm: Float = 0, rightPalm: Float = 0
    /// 0 fingers stretched, 1 a loose fist.
    var leftCurl: Float = 0.4, rightCurl: Float = 0.4
    /// The hand turning on its wrist, in radians: to the right, and up from it.
    var leftSwing: Float = 0, rightSwing: Float = 0, leftFlex: Float = 0, rightFlex: Float = 0

    /// The notebook and the pencil: 0 put away, 1 there; and where the notebook is held.
    var book: Float = 0, bookAt = SIMD3<Float>(0.12, -2.92, 1.72)
    /// At the table: how far the records have turned, in radians, where the fader is, -1...1, and how the plant sways.
    var leftRecord: Float = 0, rightRecord: Float = 0, fader: Float = 0, sway: Float = 0

    /// Part of the way to another one.
    func mixed(with other: ClayPose, _ amount: Float) -> ClayPose {
        var p = self
        for path in Self.numbers { p[keyPath: path] += (other[keyPath: path] - self[keyPath: path]) * amount }
        p.gaze += (other.gaze - gaze) * amount
        p.leftHand += (other.leftHand - leftHand) * amount
        p.rightHand += (other.rightHand - rightHand) * amount
        p.bookAt += (other.bookAt - bookAt) * amount
        return p
    }

    nonisolated(unsafe) private static let numbers: [WritableKeyPath<ClayPose, Float>] = [
        \.nod, \.turn, \.tilt, \.lift, \.squash, \.lean, \.shrug, \.eyes, \.joy, \.smile, \.mouth, \.leftPalm, \.rightPalm, \.leftCurl, \.rightCurl,
        \.leftSwing, \.rightSwing, \.leftFlex, \.rightFlex,
        \.book, \.leftRecord, \.rightRecord, \.fader, \.sway]
}

/// What the character is up to. Each is a pose for every moment, worked out and not recorded: it
/// never repeats exactly, and it can follow the song.
enum ClayMood: CaseIterable {
    /// Awake, breathing, looking about.
    case resting
    /// Eyes shut, swaying with the beat.
    case vibing
    /// Looking up for an idea, a hand at its chin.
    case thinking
    /// Singing along.
    case singing
    /// Hello.
    case waving
    /// Writing in its notebook; now and then it looks up for the next idea.
    case writing
    /// At the turntables. For `Shot.desk`.
    case djing

    /// - Parameters:
    ///   - time: seconds, for what goes on by itself.
    ///   - beat: beats of the song so far.
    ///   - level: how loud it is, 0...1.
    func pose(time: Double, beat: Double, level: Double = 0.5) -> ClayPose {
        var p = ClayPose()
        let t = Float(time.truncatingRemainder(dividingBy: 3600)), loud = Float(level)
        func wave(_ rate: Float, _ from: Float = 0) -> Float { sin(t * rate + from) }
        // Two beats to a side; and a dip that falls on each beat and comes up slowly.
        let side = Float(sin(beat * .pi / 2)), part = Float(beat - beat.rounded(.down))
        let dip = exp(-3.2 * part) * (1 - exp(-22 * part))
        // It always breathes.
        p.lift = 0.018 * wave(1.7)
        p.shrug = 0.02 * wave(1.7, -0.6)

        // Hands are never quite still either, and never the same.
        p.leftCurl += 0.07 * wave(0.9)
        p.rightCurl += 0.07 * wave(0.8, 2)
        p.leftHand.y += 0.02 * wave(1.7, -0.9)
        p.rightHand.y += 0.02 * wave(1.7, -1.1)

        switch self {
        case .resting:
            p.eyes = 1 - Self.blink(time)
            p.joy = -0.45
            p.turn = 0.16 * wave(0.41) * wave(0.23, 1)
            p.tilt = 0.05 * wave(0.53, 2)
            p.gaze = SIMD2(0.8 * wave(0.41, 0.25) * wave(0.23, 1.2), 0.25 * wave(0.31))
            p.smile = 0.7
        case .vibing, .singing:
            let sway = 0.7 + 0.5 * loud
            p.tilt = 0.19 * side * sway
            p.turn = 0.10 * Float(sin(beat * .pi / 2 - 0.5)) * sway
            p.nod = 0.05 + 0.15 * dip * sway
            p.lift += -0.085 * dip * sway
            p.squash = 0.045 * dip * sway
            p.lean = 0.05 * side * sway
            p.shrug += 0.07 * dip
            p.smile = 0.95
            // The hands tap along, one after the other: up slowly, the wrist first and the fingers
            // hanging, then down so that they land on the beat, fingers last.
            func tap(_ from: Double) -> (rise: Float, flex: Float, curl: Float) {
                let turn = (beat - from) / 2, u = Float(turn - turn.rounded(.down)) * 2     // 0...2, landing at 0
                func hill(_ x: Float) -> Float { let v = min(max(x, 0), 1), up = min(v / 0.68, 1), down = min((1 - v) / 0.32, 1); return min(up * up * (3 - 2 * up), down * (2 - down)) }
                let wrist = hill(u - 1), fingers = hill(u - 0.94), give = exp(-9 * u) * (1 - exp(-40 * u))
                return (0.17 * wrist - 0.025 * give, 0.50 * fingers - 0.38 * wrist * (1 - fingers) - 0.10 * give, 0.22 * wrist - 0.18 * give)
            }
            let l = tap(0), r = tap(1)
            p.leftHand += SIMD3(0.05 * side, l.rise, 0) * sway
            p.rightHand += SIMD3(0.05 * side, r.rise, 0) * sway
            p.leftFlex = l.flex * sway
            p.rightFlex = r.flex * sway
            p.leftCurl += l.curl
            p.rightCurl += r.curl
            if self == .singing {
                p.mouth = min(max(0.2 + 0.9 * loud * (0.55 + 0.45 * Float(sin(beat * .pi * 1.5))), 0), 1)
                p.nod -= 0.14
            }
        case .writing:
            // Ten seconds: six and a half of writing, then a look up with the pencil at its chin.
            let at = Float((time / 10 - (time / 10).rounded(.down)) * 10)
            func ease(_ a: Float, _ b: Float) -> Float { let v = min(max((at - a) / (b - a), 0), 1); return v * v * (3 - 2 * v) }
            let up = ease(6.3, 7.2) * (1 - ease(9.2, 10)), handUp = ease(6.5, 7.6) * (1 - ease(8.9, 9.8))
            p.book = 1
            p.bookAt.y += 0.02 * wave(1.7, -0.5)
            // A line of writing takes about two seconds; then the hand goes back to the start.
            let line = at / 2 - (at / 2).rounded(.down), across = line < 0.86 ? line / 0.86 : 1 - (line - 0.86) / 0.14
            let writes: Float = (line < 0.86 ? 1 : 0) * (1 - handUp)
            var hand = SIMD3<Float>(-0.88 + 0.40 * across, -2.04, 1.24)
            hand += SIMD3(0.022 * wave(15), 0.030 * wave(19, 1) + (line < 0.86 ? 0 : 0.07 * sin(.pi * (line - 0.86) / 0.14)), 0.02 * wave(17)) * SIMD3(repeating: line < 0.86 ? writes : 1 - handUp)
            let chin = SIMD3<Float>(-0.52, -1.42 + 0.02 * wave(2.1), 1.12)
            // On its way to the chin it goes around the book.
            p.leftHand = hand + (chin - hand) * handUp + SIMD3(-0.12, 0, 0.12) * sin(.pi * handUp)
            p.leftPalm = -0.9 * handUp
            p.leftCurl = 0.85 + 0.05 * wave(16) * writes
            p.leftSwing = (0.12 + 0.09 * wave(15, 0.6) * writes) * (1 - handUp)
            // The other holds the book from below.
            p.rightHand = SIMD3(1.30, -3.24 + 0.02 * wave(1.7, -0.5), 1.62)
            p.rightPalm = -1
            p.rightSwing = -1.05
            p.rightCurl = 0.28
            p.lift -= 0.06 * (1 - up)
            p.nod = 0.12 * (1 - up) - 0.13 * up + 0.015 * wave(1.3)
            p.turn = (-0.05 + 0.10 * (across - 0.5)) * (1 - up) - 0.20 * up
            p.tilt = -0.03 * (1 - up) + 0.12 * up
            p.eyes = up * (1 - Self.blink(time))
            p.joy = -0.75 + 0.3 * up
            p.gaze = SIMD2(-0.3 + 0.4 * wave(0.9), 0.8)
            p.smile = 0.65
        case .djing:
            let sway = 0.7 + 0.5 * loud, k = Double.pi / 4
            // The hands take turns: for four beats one works its record to and fro while the other's runs.
            let left = Float(0.5 - 0.5 * cos(beat * k)), right = 1 - left
            func run(_ to: Double) -> Double { 0.5 * beat + 0.5 * to * sin(beat * k) / k }      // how long it ran so far
            func rub(_ from: Double) -> Float { Float(0.75 * sin(2 * .pi * beat + from) + 0.25 * sin(4 * .pi * beat)) }
            let l = 0.42 * rub(0) * left * left, r = 0.42 * rub(1) * right * right
            func turned(_ a: Double) -> Float { Float((a / (2 * .pi) - (a / (2 * .pi)).rounded(.down)) * 2 * .pi) }
            p.leftRecord = turned(-2.2 * run(1)) + l
            p.rightRecord = turned(-2.2 * run(-1)) + r
            // On the record the hand goes around with it; else it floats above it and taps along.
            func hand(_ side: Float, _ on: Float, _ turn: Float) -> SIMD3<Float> {
                let free = 1 - on * on
                return SIMD3(side * 1.04 + 0.34 * turn, -2.80 + free * (0.13 + 0.05 * (1 - 2 * dip)), 1.42 + side * 0.30 * turn * on)
            }
            p.leftHand = hand(-1, left, -l)
            p.rightHand = hand(1, right, -r)
            p.leftSwing = -0.75 * l
            p.rightSwing = -0.75 * r
            p.leftFlex = 0.22 * right - 0.16 * dip * right
            p.rightFlex = 0.22 * left - 0.16 * dip * left
            p.leftCurl = 0.30 + 0.15 * right
            p.rightCurl = 0.30 + 0.15 * left
            p.fader = Float(sin(beat * k + 0.6)) * 0.9
            p.sway = 0.035 * side + 0.02 * wave(0.8)
            // It leans to the side that works, and looks at it.
            let to = right - left
            p.tilt = 0.13 * side * sway + 0.05 * to
            p.turn = 0.16 * to
            p.nod = 0.08 + 0.12 * dip * sway
            p.lift += -0.07 * dip * sway
            p.squash = 0.035 * dip * sway
            p.lean = 0.035 * side * sway + 0.02 * to
            // Four bars awake, then two with its eyes shut.
            let song = beat / 24 - (beat / 24).rounded(.down), shut = Float(min(max((song - 0.66) * 40, 0), 1) * min(max((0.99 - song) * 40, 0), 1))
            p.eyes = (1 - Self.blink(time)) * (1 - shut)
            p.joy = -0.45
            p.gaze = SIMD2(0.7 * to, -0.6)
            p.smile = 0.75
        case .thinking:
            p.eyes = 1 - Self.blink(time)
            p.joy = -0.45
            p.nod = -0.16 + 0.03 * wave(0.7)
            p.tilt = 0.13 + 0.03 * wave(0.9)
            p.turn = -0.24 + 0.08 * wave(0.37)
            p.gaze = SIMD2(-0.45 + 0.5 * wave(0.5), 0.75 + 0.15 * wave(0.8))
            p.smile = 0.45
            p.leftHand = SIMD3(-0.45, -1.36 + 0.03 * wave(2.1), 1.12)
            p.leftPalm = -0.9
            // Fingers drumming at its chin, now and then.
            p.leftCurl = 0.80 + 0.13 * wave(7) * max(wave(0.9), 0)
            p.leftSwing = 0.10 + 0.05 * wave(0.9)
        case .waving:
            p.eyes = 1 - Self.blink(time)
            p.joy = -0.45
            p.tilt = 0.10 + 0.03 * wave(4)
            p.turn = 0.06
            p.smile = 1
            p.mouth = 0.55
            p.rightHand = SIMD3(1.70 + 0.20 * wave(7.5), -1.06 - 0.03 * abs(wave(7.5)), 0.6)
            p.rightPalm = 1
            // The arm leads, the hand follows it, and the fingers follow the hand.
            p.rightSwing = 0.10 + 0.34 * wave(7.5, -0.7)
            p.rightCurl = 0.14 + 0.12 * wave(7.5, -1.5)
            p.lean = -0.03
        }
        return p
    }

    /// 0 most of the time; 1 for a moment every few seconds, now and then twice.
    static func blink(_ time: Double) -> Float {
        let every = 3.4, number = (time / every).rounded(.down), at = time - number * every
        let start = 0.4 + 2.0 * abs(sin(number * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1)
        func shut(_ from: Double) -> Double { max(0, 1 - abs(at - from - 0.08) / 0.08) }
        let twice = Int(number) % 4 == 3 ? shut(start + 0.24) : 0
        let s = max(shut(start), twice)
        return Float(s * s * (3 - 2 * s))
    }
}
