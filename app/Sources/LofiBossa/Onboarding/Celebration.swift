import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// A short "well done" after a tutorial step the user *did* (not one they only pressed Next on):
/// confetti from the thing they changed, a ta-da in the song's key and tempo, a success
/// haptic, and a spoken line for VoiceOver. With Reduce Motion the confetti is a gentle glow.
struct Celebration: Identifiable, Equatable {
    enum Kind: Equatable {
        /// The note in the piano roll was moved.
        case note
        /// A Talk change was made, and is heard at once.
        case talk
        /// A Talk change was made, but is heard later (the next take, or once it's written).
        case talkLater
        /// The first song of their own started playing.
        case ownSong
    }

    let id = UUID()
    let kind: Kind

    /// Where the burst comes from: the thing the user changed; nil is the middle of the window.
    var origin: OnboardingTarget? {
        switch kind {
        case .note: .note
        case .talk, .talkLater: .talk
        case .ownSong: nil
        }
    }

    /// What VoiceOver says.
    var spoken: String {
        switch kind {
        case .note: L("Nice! You changed a note.")
        case .talk: L("Nice! Your song changed.")
        case .talkLater: L("Nice! Your change is in.")
        case .ownSong: L("Here's your own song.")
        }
    }

    /// How long the confetti (or the glow) lasts.
    static let duration: Double = 2
}

// MARK: - The chime

enum CelebrationChime {
    /// The notes of the chime: the song's home chord broken upwards (root, third, fifth, octave)
    /// around C5, so it sits above the band and never clashes with the key.
    static func pitches(key: String?) -> [Int] {
        let (root, minor) = parse(key)
        let base = 72 + root - (root > 5 ? 12 : 0)   // the root nearest C5
        let third = minor ? 3 : 4
        return [base, base + third, base + 7, base + 12]
    }

    /// The gap between the run's notes: a 32nd note at the song's tempo, kept between 50 and
    /// 80 ms, so the run is a quick sparkle into the "da".
    static func gap(bpm: Double?) -> Double {
        guard let bpm, bpm > 0 else { return 0.065 }
        return min(max(60 / bpm / 8, 0.05), 0.08)
    }

    /// The "da" after the run: the home chord an octave up (root, third, fifth), held. Its top
    /// note is the third above the run's last note, so it lands brighter than it started.
    static func chord(key: String?) -> [Int] {
        let run = pitches(key: key)
        let (_, minor) = parse(key)
        let top = run[3] + (minor ? 3 : 4)
        return [run[3], top, run[3] + 7]
    }

    /// "A minor" → (9, true), "F# major" → (6, false). Unknown → C major.
    static func parse(_ key: String?) -> (root: Int, minor: Bool) {
        guard let key, let first = key.first else { return (0, false) }
        let names: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        guard var root = names[Character(first.uppercased())] else { return (0, false) }
        let rest = key.dropFirst()
        if rest.hasPrefix("#") || rest.hasPrefix("♯") { root += 1 }
        if rest.hasPrefix("b") || rest.hasPrefix("♭") { root -= 1 }
        return ((root + 12) % 12, key.lowercased().contains("minor") || key.hasSuffix("m"))
    }

    /// A ta-da on the song's own piano, through the song's audio engine (it follows the song's
    /// volume and output): a quick rising run of the home chord, then that chord an octave up,
    /// held and louder than the band, with a soft cymbal under it.
    @MainActor static func play(on song: ProjectViewModel) {
        let run = pitches(key: song.displayedKey)
        let step = gap(bpm: song.project.currentSnapshot?.beatGrid?.bpm)
        for (i, pitch) in run.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + step * Double(i)) {
                song.previewNote(pitch: pitch, velocity: 72 + 8 * i, track: .piano)
            }
        }
        let da = step * Double(run.count) + 0.05
        DispatchQueue.main.asyncAfter(deadline: .now() + da) {
            for pitch in chord(key: song.displayedKey) {
                song.previewNote(pitch: pitch, velocity: 108, track: .piano, length: 1.1)
            }
            if song.project.currentSnapshot?.trackIDs.contains(.drums) == true {
                song.previewNote(pitch: 49, velocity: 56, track: .drums, length: 1.1)   // crash, soft
            }
        }
    }
}

// MARK: - Haptics

/// Off while the tests run: the Mac's trackpad would tap all the way through them. (The UI tests
/// start the app on its own, with the fake generator.)
enum Haptics {
    static let areOn = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
        && !CommandLine.arguments.contains("--fake-generator")
}

@MainActor enum CelebrationHaptic {
    static func play() {
        guard Haptics.areOn else { return }
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #else
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        #endif
    }
}

// MARK: - Confetti

/// A brief burst of confetti in the style's colours from `origin`, falling under gravity and
/// fading out within `Celebration.duration`. Drawn with `Canvas`, no hit testing. With Reduce
/// Motion: the pieces fade in and out in place, around a soft glow.
struct ConfettiBurst: View {
    let origin: CGPoint
    let colors: [Color]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // Made with the view, not in `onAppear`: the timeline's drawing closure could keep the empty
    // list from before it, and the whole burst was then drawn with no pieces.
    @State private var start = Date()
    @State private var pieces = Piece.burst()
    @State private var glow = false

    struct Piece {
        var angle: Double, speed: Double, spin: Double, size: CGSize, color: Int, delay: Double

        static func burst(count: Int = 90) -> [Piece] {
            (0..<count).map { i in
                Piece(angle: .random(in: -.pi * 0.95 ... -.pi * 0.05),   // upwards, in a fan
                      speed: .random(in: 500...1300),
                      spin: .random(in: -9...9),
                      size: CGSize(width: .random(in: 6...10), height: .random(in: 9...15)),
                      color: i,   // taken modulo the colours, so every colour shows
                      delay: .random(in: 0...0.12))
            }
        }
    }

    var body: some View {
        Group {
            if reduceMotion {
                // No flying: the pieces appear where a burst would have scattered them, hold
                // still and fade, with a check in the middle. Plain fades are fine for Reduce Motion.
                ZStack {
                    TimelineView(.animation) { timeline in
                        Canvas { context, _ in
                            let t = timeline.date.timeIntervalSince(start)
                            let envelope = min(t / 0.25, 1) * max(0, min(1, (Celebration.duration - t) / 0.9))
                            guard envelope > 0 else { return }
                            for piece in pieces {
                                let travel = piece.speed * 0.16
                                var c = context
                                c.opacity = envelope
                                c.translateBy(x: origin.x + cos(piece.angle) * travel,
                                              y: origin.y + sin(piece.angle) * travel * 0.8 + 40)
                                c.rotate(by: .radians(piece.spin * 0.2))
                                let rect = CGRect(x: -piece.size.width / 2, y: -piece.size.height / 2,
                                                  width: piece.size.width, height: piece.size.height)
                                c.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(colors[piece.color % colors.count]))
                            }
                        }
                    }
                    Circle()
                        .fill(RadialGradient(colors: [colors.first?.opacity(0.55) ?? .clear, .clear],
                                             center: .center, startRadius: 0, endRadius: 70))
                        .frame(width: 140, height: 140)
                        .overlay {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 30, weight: .semibold))
                                .foregroundStyle(.white, colors.first ?? .accentColor)
                        }
                        .position(origin)
                        .opacity(glow ? 0 : 1)
                        .onAppear {
                            withAnimation(.easeOut(duration: Celebration.duration).delay(0.3)) { glow = true }
                        }
                }
            } else {
                TimelineView(.animation) { timeline in
                    Canvas { context, _ in
                        let t = timeline.date.timeIntervalSince(start)
                        for piece in pieces {
                            let age = t - piece.delay
                            guard age > 0 else { continue }
                            // Solid for the first half, then fading out.
                            let fade = min(1, max(0, 2 * (1 - age / (Celebration.duration - piece.delay))))
                            guard fade > 0 else { continue }
                            // Thrown outwards, slowed by air, then drifting down like paper: slowly
                            // enough to stay in the window from Talk, near its bottom edge.
                            let travel = piece.speed * (1 - exp(-age * 3)) / 3
                            let x = origin.x + cos(piece.angle) * travel
                            let y = origin.y + sin(piece.angle) * travel + 130 * age * age
                            var c = context
                            c.opacity = fade
                            c.translateBy(x: x, y: y)
                            c.rotate(by: .radians(piece.spin * age))
                            // A flat paper strip turning over: its width swings with the spin.
                            let w = piece.size.width * abs(cos(piece.spin * age * 0.7))
                            let rect = CGRect(x: -w / 2, y: -piece.size.height / 2, width: max(w, 1), height: piece.size.height)
                            c.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(colors[piece.color % colors.count]))
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
