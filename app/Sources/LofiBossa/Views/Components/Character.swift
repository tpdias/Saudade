import ImageIO
import SwiftUI

/// The little clay characters: the DJ and the dancer behind the library, and the head in
/// headphones on a song's band. Each is a looping animated PNG (cut out of the artist's GIFs by
/// `tools/cutout.swift`) kept as a data set in the asset catalog.
enum CharacterArt: String {
    case dj = "character-dj"
    case dancer = "character-dancer"
    case vibing = "character-vibing"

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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let frames = art.frames {
            let animate = isPlaying && !reduceMotion
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animate)) { context in
                let image = animate ? frames.frame(at: context.date.timeIntervalSinceReferenceDate) : frames.images[0]
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(frames.aspectRatio, contentMode: .fit)
            }
            .aspectRatio(frames.aspectRatio, contentMode: .fit)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// The DJ and the dancer in the bottom corners, behind the library's content.
struct LibraryCharacters: View {
    /// iPhone and other narrow screens: smaller, so they stay in the corners.
    var compact = false

    var body: some View {
        HStack(alignment: .bottom) {
            CharacterView(art: .dj)
                .frame(width: compact ? 150 : 240)
            Spacer(minLength: 0)
            CharacterView(art: .dancer)
                .frame(width: compact ? 90 : 140)
        }
        .padding(.horizontal, compact ? SaudadeSpace.s8 : SaudadeSpace.s24)
        .padding(.bottom, compact ? 0 : SaudadeSpace.s16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
