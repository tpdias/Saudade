import ImageIO
import SwiftUI

/// The little clay character: at the turntables behind the library, and on a song's band either
/// nodding in headphones or writing in a notebook while the model writes. It is drawn live
/// (`ClayCharacterView`), after three recordings: looping animated PNGs (keyed out of the artist's
/// green-screen GIFs by `tools/cutout.swift`) in the asset catalog, still shown where it can't be drawn.
enum CharacterArt: String {
    case dj = "character-dj"
    case vibing = "character-vibing"
    case thinking = "character-thinking"

    /// The same, drawn live.
    var mood: ClayMood {
        switch self { case .dj: .djing; case .vibing: .vibing; case .thinking: .writing }
    }
    var shot: ClayCharacterRenderer.Shot {
        switch self { case .dj: .desk; case .vibing: .head; case .thinking: .bust }
    }

    /// Every frame, decoded once and kept for the app's lifetime (a few MB each).
    @MainActor fileprivate var frames: Frames? {
        if let cached = Self.cache[self] { return cached }
        guard let data = NSDataAsset(name: rawValue)?.data,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        var images: [CGImage] = []
        var delays: [Double] = []
        for i in 0..<CGImageSourceGetCount(source) {
            guard let image = CGImageSourceCreateImageAtIndex(source, i, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
            else { continue }
            let png = (CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any])?[kCGImagePropertyPNGDictionary] as? [CFString: Any]
            let delay = (png?[kCGImagePropertyAPNGUnclampedDelayTime] as? Double) ?? (png?[kCGImagePropertyAPNGDelayTime] as? Double) ?? 0.1
            images.append(image)
            delays.append(max(delay, 0.02))
        }
        guard !images.isEmpty else { return nil }
        let frames = Frames(images: images, delays: delays)
        Self.cache[self] = frames
        return frames
    }

    @MainActor private static var cache: [CharacterArt: Frames] = [:]
}

fileprivate struct Frames {
    let images: [CGImage]
    let delays: [Double]
    var aspectRatio: CGFloat { CGFloat(images[0].width) / CGFloat(images[0].height) }

    /// Forward to the last frame, then back to the first, and again: first … last … second, so
    /// neither end shows twice in a row.
    private var order: [Int] { images.count < 3 ? Array(images.indices) : Array(images.indices) + Array((1..<(images.count - 1)).reversed()) }

    func frame(at time: Double) -> CGImage {
        let order = order
        let duration = order.reduce(0) { $0 + delays[$1] }
        var t = time.truncatingRemainder(dividingBy: duration)
        for (image, delay) in order.map({ (images[$0], delays[$0]) }) {
            if t < delay { return image }
            t -= delay
        }
        return images[images.count - 1]
    }
}

/// One character, looping while `isPlaying` (still on its first frame otherwise, and always
/// still with Reduce Motion). Decorative: hidden from VoiceOver, never takes a tap.
struct CharacterView: View {
    let art: CharacterArt
    var isPlaying = true
    /// A soft light behind the character, so it sits in the scene instead of on it.
    var glow: Color?
    /// The live one only sits there, breathing.
    var isResting = false
    /// The song it hears; without one it hears a slow song of its own.
    var pulse: (@MainActor () -> ClayCharacterView.Pulse?)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if ClayCharacterView.isOn {
            ClayCharacterView(mood: isResting ? .resting : art.mood, shot: art.shot, isMoving: isPlaying || isResting, pulse: pulse)
                .background { light }
        } else if let frames = art.frames {
            let animate = isPlaying && !reduceMotion
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animate)) { context in
                let image = animate ? frames.frame(at: context.date.timeIntervalSinceReferenceDate) : frames.images[0]
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(frames.aspectRatio, contentMode: .fit)
            }
            .aspectRatio(frames.aspectRatio, contentMode: .fit)
            .background { light }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var light: some View {
        if let glow {
            // Wider than the character, an eased falloff that reaches nothing before its own edge, so
            // no square shows.
            GeometryReader { geo in
                RadialGradient(
                    stops: [.init(color: glow.opacity(0.55), location: 0),
                            .init(color: glow.opacity(0.38), location: 0.25),
                            .init(color: glow.opacity(0.18), location: 0.5),
                            .init(color: glow.opacity(0.06), location: 0.75),
                            .init(color: glow.opacity(0), location: 1)],
                    center: .center, startRadius: 0,
                    endRadius: min(geo.size.width, geo.size.height) * 0.75)
                .frame(width: geo.size.width * 1.5, height: geo.size.height * 1.5)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
            .allowsHitTesting(false)
        }
    }
}

/// A song's character: writes in its notebook while the model writes (or rewrites) the song,
/// nods along in headphones while it plays, and sits still otherwise.
struct SongCharacter: View {
    let model: ProjectViewModel
    @Environment(\.lfbTheme) private var theme

    var body: some View {
        let thinking = model.isGeneratorBusy
        CharacterView(art: thinking ? .thinking : .vibing, isPlaying: thinking || model.isPlaying, glow: theme.glow,
                      isResting: !thinking && !model.isPlaying, pulse: { [weak model] in model?.pulse })
            .id(thinking)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.25), value: thinking)
    }
}

extension ProjectViewModel {
    /// Where its song is and how loud, for a character to move to; nil while it doesn't play.
    var pulse: ClayCharacterView.Pulse? {
        guard isPlaying, let grid = displayedSnapshot?.beatGrid, grid.beat > 0 else { return nil }
        return .init(beat: (audio.position - grid.offset) / grid.beat, level: MixerLevels.along(meter: audio.peak(of: nil)))
    }
}

/// The DJ at the bottom centre of the library, behind its content.
struct LibraryCharacters: View {
    /// iPhone and other narrow screens: smaller.
    var compact = false

    var body: some View {
        CharacterView(art: .dj, glow: Color(red: 1, green: 0.78, blue: 0.42))
            .frame(width: compact ? 180 : 280)
            .padding(.bottom, compact ? 36 : SaudadeSpace.s16)   // iPhone: clear of the footer strip
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
