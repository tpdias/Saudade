import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The rendered clay covers in `Assets.xcassets/Covers` (prompts: docs/design/ASSET_PROMPTS_3.md):
/// `sleeve-lofi` / `sleeve-bossa` and up to three takes per mood, `mood-<mood>-<1…3>`
/// (`mood-rainy-study-2`), and the Radio's wide covers `radio-wide-lofi` / `radio-wide-bossa`.
/// Every one is optional: what isn't there yet falls back to the
/// drawing in code, so takes can ship a few at a time.
enum CoverArt {
    /// The style's sleeve, when its cover is in the catalog.
    @MainActor static func sleeve(_ style: SaudadeStyle) -> CGImage? {
        image(style == .lofi ? "sleeve-lofi" : "sleeve-bossa")
    }

    /// The style's wide cover behind the Radio's hero band, when it is in the catalog.
    @MainActor static func radioWide(_ style: SaudadeStyle) -> CGImage? {
        image(style == .lofi ? "radio-wide-lofi" : "radio-wide-bossa")
    }

    /// One of the mood's takes, picked by `variant` (the same variant always picks the same
    /// take); nil when the mood has none yet.
    @MainActor static func mood(_ name: String, variant: UInt64 = 0) -> CGImage? {
        let takes = moodTakes(name)
        guard !takes.isEmpty else { return nil }
        return takes[Int(variant % UInt64(takes.count))]
    }

    @MainActor private static func moodTakes(_ name: String) -> [CGImage] {
        let slug = name.lowercased().split(separator: " ").joined(separator: "-")
        return (1...3).compactMap { image("mood-\(slug)-\($0)") }
    }

    /// Decoded once; a missing name is remembered as missing.
    @MainActor private static var cache: [String: CGImage?] = [:]

    @MainActor private static func image(_ name: String) -> CGImage? {
        if let hit = cache[name] { return hit }
        #if os(macOS)
        let image = NSImage(named: name)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #else
        let image = UIImage(named: name)?.cgImage
        #endif
        cache[name] = image
        return image
    }
}

/// A cover filling its frame (cropped to fill, centred). Decorative.
struct CoverImage: View {
    let image: CGImage

    var body: some View {
        Color.clear
            .overlay { Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFill() }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// A mood's picture on its card and tile: its first clay take, else the style's sleeve.
struct MoodCover: View {
    let mood: ScenePreset
    var discScale: CGFloat = 0.62

    var body: some View {
        if let image = CoverArt.mood(mood.name) {
            CoverImage(image: image)
        } else {
            SleeveArt(style: SaudadeStyle(mood.style), discScale: discScale)
        }
    }
}
