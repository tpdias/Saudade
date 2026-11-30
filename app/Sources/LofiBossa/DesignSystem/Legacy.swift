import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// DEPRECATED: the pre-Saudade names, kept as thin aliases onto the Saudade tokens so every
// current view picks up the new palette unedited. Screen PRs should move to the Saudade API
// (Tokens.swift, StyleTheme.swift, Metrics.swift, Typography.swift) and delete this file.

extension Color {
    /// `#RRGGBB`.
    init(hex: String) {
        let c = SaudadeRGBA(hex: hex)
        self.init(red: c.red, green: c.green, blue: c.blue)
    }

    static let lfbWindow = Color.canvas
    static let lfbSidebar = Color.sidebar
    static let lfbSurface = Color.surface
    static let lfbRaised = Color.surface
    static let lfbWell = Color.surfaceSunk
    static let lfbHairline = Color.hairline
    static let lfbControlHairline = Color.controlStroke
    static let lfbControl = Color.surface
    static let lfbText = Color.ink
    static let lfbTextSecondary = Color.ink2
    static let lfbTextTertiary = Color.ink3
    // Not style-aware: Lo-Fi. Style-aware code reads \.saudadeStyle.
    static let lfbAccent = Color.lofiAccent
    static let lfbOnAccent = Color.onLofiAccent
    static let lfbAccentWash = Color.lofiWash
    static let lfbAccentText = Color.lofiAccent
    static let lfbPiano = Color.trackPiano
    static let lfbGuitar = Color.trackGuitar
    static let lfbBass = Color.trackBass
    static let lfbDrums = Color.trackDrums
    static let lfbKeys = Color.trackKeys
    static let lfbLead = Color.trackLead
    static let lfbVibes = Color.trackVibes
    static let lfbPianoInk = Color.trackPianoInk
    static let lfbGuitarInk = Color.trackGuitarInk
    static let lfbBassInk = Color.trackBassInk
    static let lfbDrumsInk = Color.trackDrumsInk
    static let lfbKeysInk = Color.trackKeysInk
    static let lfbLeadInk = Color.trackLeadInk
    static let lfbVibesInk = Color.trackVibesInk
    static let lfbReady = Color.statusReady
    static let lfbCaution = Color.statusCaution
    static let lfbFailure = Color.statusFailure
}

enum LFBSpace {
    static let xs = SaudadeSpace.s4
    static let sm = SaudadeSpace.s8
    static let md = SaudadeSpace.s12
    static let lg = SaudadeSpace.s16
    static let xl = SaudadeSpace.s24
}

enum LFBRadius {
    static let key = SaudadeRadius.control
    static let button = SaudadeRadius.control
    static let segmented = SaudadeRadius.control
    static let banner = SaudadeRadius.tile
    static let card = SaudadeRadius.card
}

enum LFBSize {
    static let trackHeaderWidth = SaudadeSize.trackTag
    static let trackRowMinHeight = SaudadeSize.laneMin
    static let trackRowCompactHeight = SaudadeSize.laneCompact
    static let rulerHeight = SaudadeSize.ruler
    static let transportHeight = SaudadeSize.transport
    static let toolbarHeight: CGFloat = 52
    static let recipeBarHeight: CGFloat = 49
    static let inspectorWidth = SaudadeSize.inspector
    static let sidebarWidth = SaudadeSize.sidebar
    static let controlHeight = SaudadeSize.control
    static let controlHeightSmall: CGFloat = 24
    static let playButton = SaudadeSize.play
    static let effectCardHeight: CGFloat = 64
    static let libraryCardThumbHeight: CGFloat = 112
    static let minWindow = SaudadeSize.minWindow
    static var isTouch: Bool { SaudadePlatform.current.isTouch }
}

enum LFBTouchSize {
    static let controlHeight = SaudadeSize.Touch.control
    static let controlHeightSmall: CGFloat = 32
    static let keyMS = CGSize(width: 36, height: 32)
    static let trackHeaderWidth = SaudadeSize.Touch.trackTag
    static let trackRowMinHeight = SaudadeSize.Touch.laneMin
    static let transportHeight = SaudadeSize.Touch.transport
    static let playButton = SaudadeSize.Touch.play
    static let inspectorWidth = SaudadeSize.Touch.inspector
    static let sidebarWidth = SaudadeSize.Touch.sidebar
    static let sliderThumb: CGFloat = 24
    static let effectCardHeight: CGFloat = 76
    static let topInset: CGFloat = 24
}

/// iPhone and iPhone Duo (tokens.json `sizePhone`).
enum LFBPhoneSize {
    static let navBar: CGFloat = 44
    static let chipHeight: CGFloat = 36
    static let cardRadius = SaudadeRadius.card
    static let cardHeader: CGFloat = 40
    static let keyMS = CGSize(width: 40, height: 36)          // drawn size; hit area padded to 44
    static let minHitTarget: CGFloat = 44
    static let laneRadius: CGFloat = 10
    static let transportRadius: CGFloat = 26
    static let playButton = SaudadeSize.Phone.play
    static let playButtonShort: CGFloat = 48
    static let sheetRadius: CGFloat = 34
    static let listRow: CGFloat = 50
    static let bigButton: CGFloat = 52
    static let pianoRowHeight: CGFloat = 18
    static let pianoRowHeightLandscape: CGFloat = 12
    static let pianoKeyColumn: CGFloat = 40
    /// Below this height (the Duo's outer display) the short variant applies (`.m-short`).
    static let shortVariantBelowHeight: CGFloat = 760
    /// Kept clear around the fold on the Duo's inner display; nothing interactive spans it.
    static let foldGap: CGFloat = 24

    /// Safe-area insets the artboards were drawn with. The system supplies the real ones; use
    /// these only to match the artboards, never to lay out around hardware.
    enum ArtboardInsets {
        static let iphonePortrait = (top: CGFloat(62), bottom: CGFloat(34))
        static let iphoneLandscape = (sides: CGFloat(59), bottom: CGFloat(21))
        static let duoOuter = (top: CGFloat(44), bottom: CGFloat(16))
    }
}

/// Artboard sizes in points (tokens.json `devices`). Layouts flex; read sizes at runtime. The
/// Duo sizes are unconfirmed third-party arithmetic (HANDOFF §3).
enum LFBDevice {
    static let iphone = CGSize(width: 402, height: 874)
    static let ipad11 = CGSize(width: 1194, height: 834)
    static let duoOuter = CGSize(width: 466, height: 678)
    static let duoInner = CGSize(width: 890, height: 626)
}

// MARK: - Type
// Rounded design for titles and numerals, default SF Pro for everything else.

extension Font {
    static let lfbLargeTitle = lfbText(26, .bold, .rounded, .largeTitle)
    static let lfbTitle = lfbText(17, .semibold, .rounded, .title3)
    static let lfbHeadline = lfbText(14, .semibold, .rounded, .headline)
    static let lfbBody = lfbText(13, .regular, .default, .body)
    static let lfbBodyMedium = lfbText(13, .medium, .default, .body)
    static let lfbCaption = lfbText(11, .medium, .default, .caption1)
    static let lfbTimecode = lfbText(20, .semibold, .rounded, .title3).monospacedDigit()

    /// The design's fixed size on the Mac; on iOS the same size scaled by the user's Dynamic Type
    /// setting (read when the app starts, capped so the layouts stay usable at the largest sizes).
    private static func lfbText(_ size: CGFloat, _ weight: Font.Weight, _ design: Font.Design,
                                _ style: LFBTextStyle) -> Font {
        #if os(iOS)
        var base = UIFont.systemFont(ofSize: size, weight: UIFont.Weight(rawValue: weightValue(weight)))
        if design == .rounded, let rounded = base.fontDescriptor.withDesign(.rounded) {
            base = UIFont(descriptor: rounded, size: size)
        }
        return Font(UIFontMetrics(forTextStyle: style).scaledFont(for: base, maximumPointSize: size * 1.6))
        #else
        return Font.system(size: size, weight: weight, design: design)
        #endif
    }

    #if os(iOS)
    private static func weightValue(_ w: Font.Weight) -> CGFloat {
        switch w {
        case .bold: UIFont.Weight.bold.rawValue
        case .semibold: UIFont.Weight.semibold.rawValue
        case .medium: UIFont.Weight.medium.rawValue
        default: UIFont.Weight.regular.rawValue
        }
    }
    #endif
}

// MARK: - Motion

enum LFBMotion {
    static let sweepSeconds: Double = 1.8
    static let writeHeadPulseSeconds: Double = 1.2
    static let spinnerSeconds: Double = 0.8
}

#if os(iOS)
typealias LFBTextStyle = UIFont.TextStyle
#else
/// On the Mac the sizes are fixed, so the text style is only a name.
enum LFBTextStyle { case largeTitle, title3, headline, body, caption1 }
#endif

// MARK: - Elevation (tokens.json `elevation`)

/// Two stacked shadows per level: a tight dark one for contact and a wide warm one for lift.
/// Shared by the Mac, iPad, iPhone and Duo layouts through `ButtonStyles.swift`.
struct LFBElevation: Equatable {
    var tightRadius: CGFloat, tightY: CGFloat, tightOpacity: Double
    var wideRadius: CGFloat, wideY: CGFloat, wideOpacity: Double

    static let none = LFBElevation(tightRadius: 0, tightY: 0, tightOpacity: 0, wideRadius: 0, wideY: 0, wideOpacity: 0)
    static let low = LFBElevation(tightRadius: 1, tightY: 1, tightOpacity: 0.14, wideRadius: 4, wideY: 2, wideOpacity: 0.08)
    static let mid = LFBElevation(tightRadius: 1.5, tightY: 1.5, tightOpacity: 0.18, wideRadius: 10, wideY: 5, wideOpacity: 0.14)
    static let high = LFBElevation(tightRadius: 2, tightY: 2, tightOpacity: 0.22, wideRadius: 20, wideY: 10, wideOpacity: 0.2)

    /// Pressed buttons sit closer to the surface.
    var pressed: LFBElevation {
        LFBElevation(tightRadius: tightRadius * 0.5, tightY: tightY * 0.4, tightOpacity: tightOpacity * 0.8,
                     wideRadius: wideRadius * 0.4, wideY: wideY * 0.3, wideOpacity: wideOpacity * 0.5)
    }
}

/// Note glow (tokens.json `glow`).
enum LFBGlow {
    static let haloRadius: CGFloat = 8
    static let haloPadding: CGFloat = 3.5
    static let releaseSeconds: Double = 0.18
    static let particleLifeSeconds: Double = 0.6
    static let maxParticles = 300
}

/// Deprecated: `SaudadeStyle` through `\.saudadeStyle`. Reading or setting `\.lfbTheme` reads or
/// sets `\.saudadeStyle`; no style resolves to Lo-Fi.
struct LFBTheme: Equatable {
    var style: SaudadeStyle
    var accent: Color { style.accent }
    var onAccent: Color { style.onAccent }
    var glow: Color { style.glow }
    var wash: Color { style.wash }

    static let standard = LFBTheme(style: .lofi)
    static let lofi = LFBTheme(style: .lofi)
    static let bossa = LFBTheme(style: .bossa)

    init(style: SaudadeStyle) { self.style = style }
    init(_ style: MusicStyle?) { self.style = SaudadeStyle(style) }
}

extension EnvironmentValues {
    var lfbTheme: LFBTheme {
        get { LFBTheme(style: saudadeStyle) }
        set { saudadeStyle = newValue.style }
    }
}
