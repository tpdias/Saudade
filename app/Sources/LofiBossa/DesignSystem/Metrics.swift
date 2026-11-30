import SwiftUI
#if os(iOS)
import UIKit
#endif

// Space, radius, size, stroke, shadow and motion (docs/design/saudade/tokens.css and
// saudade-tokens.json). Names follow the CSS tokens: `space-28` → `SaudadeSpace.s28`,
// `radius-card` → `SaudadeRadius.card`, `size-band` → `SaudadeSize.band`.

// MARK: - Platform

/// Which size set applies: the Mac's pointer sizes, iPad (touch, Mac layout) or iPhone.
enum SaudadePlatform: Sendable {
    case mac, pad, phone

    static var current: SaudadePlatform {
        #if os(macOS)
        .mac
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? .pad : .phone
        #endif
    }

    var isTouch: Bool { self != .mac }
}

// MARK: - Space

/// Spacing steps. Mac and iPad content insets are `s28`; inspector padding `s16` with `s20`
/// between sections; iPhone margins `s16`.
enum SaudadeSpace {
    /// Note gap minimum, glyph to badge.
    static let s2: CGFloat = 2
    /// Icon to label inside a control; mute/solo gap.
    static let s4: CGFloat = 4
    /// Between related controls; tile grid gap.
    static let s8: CGFloat = 8
    /// Track tag inset on the stage; row vertical padding.
    static let s12: CGFloat = 12
    /// Inspector side padding; iPhone screen margin.
    static let s16: CGFloat = 16
    /// Gap between inspector sections.
    static let s20: CGFloat = 20
    /// Band inner gap (cover to title); card grid gap on Mac.
    static let s24: CGFloat = 24
    /// Content side inset on Mac and iPad (band, transport).
    static let s28: CGFloat = 28
    /// Empty-state vertical rhythm; section breaks in Library.
    static let s48: CGFloat = 48

    /// Content side inset for the current platform: 28 on Mac and iPad, 16 on iPhone.
    static var contentInset: CGFloat { SaudadePlatform.current == .phone ? s16 : s28 }
}

// MARK: - Radius

/// Corner radii. Capsules (`radius-capsule`) are only for band actions and the play disc:
/// use `Capsule()` / `Circle()` there, never for chips, tags or statuses.
enum SaudadeRadius {
    /// Note bars (half the bar height at most).
    static let note: CGFloat = 2
    /// Cover art, project-card art, mood art: a record sleeve is nearly square.
    static let sleeve: CGFloat = 4
    /// Mac buttons, fields.
    static let control: CGFloat = 6
    /// Sound tiles, segmented controls on iOS, the SectionBar, iPhone buttons.
    static let tile: CGFloat = 10
    /// Project and mood cards, iPhone track cards.
    static let card: CGFloat = 14
}

// MARK: - Size

/// Mac sizes (`size-*`). iPad and iPhone values are in `.touch` and `.phone`.
enum SaudadeSize {
    static let sidebar: CGFloat = 216
    static let inspector: CGFloat = 272
    /// StyleBand expanded. Collapses to `bandCompact` on scroll or under `bandCollapseBelowHeight`.
    static let band: CGFloat = 196
    static let bandCompact: CGFloat = 56
    /// Windows shorter than this show the compact band.
    static let bandCollapseBelowHeight: CGFloat = 720
    static let sleeve: CGFloat = 132
    /// Sleeve in the compact band.
    static let sleeveCompact: CGFloat = 40
    /// Sleeve on the Radio hero band.
    static let sleeveHero: CGFloat = 240
    static let trackTag: CGFloat = 200
    static let laneMin: CGFloat = 88
    /// Lanes while the piano roll is open.
    static let laneCompact: CGFloat = 44
    static let ruler: CGFloat = 24
    static let transport: CGFloat = 60
    static let play: CGFloat = 38
    static let control: CGFloat = 28
    /// Band action capsules.
    static let bandAction: CGFloat = 34
    static let note: CGFloat = 6
    static let minWindow = CGSize(width: 1000, height: 640)
    /// Library ProjectCard grid: adaptive columns between these widths.
    static let projectCardMin: CGFloat = 180
    static let projectCardMax: CGFloat = 240

    /// iPad (`sizeTouch`). The Mac layout, touch-sized.
    enum Touch {
        static let sidebar: CGFloat = 300
        static let inspector: CGFloat = 320
        static let sleeve: CGFloat = 148
        static let trackTag: CGFloat = 240
        static let laneMin: CGFloat = 112
        static let transport: CGFloat = 76
        static let play: CGFloat = 52
        static let control: CGFloat = 36
        static let hit: CGFloat = 44
        static let note: CGFloat = 8
    }

    /// iPhone (`sizePhone`).
    enum Phone {
        static let sleeve: CGFloat = 88
        static let band: CGFloat = 148
        static let bandCompact: CGFloat = 52
        static let trackCardLane: CGFloat = 96
        static let trackCardHeader: CGFloat = 44
        static let play: CGFloat = 56
        /// The floating transport.
        static let transport: CGFloat = 64
        static let control: CGFloat = 44
        static let hit: CGFloat = 44
        static let cardRadius: CGFloat = SaudadeRadius.card
        static let pianoRowHeight: CGFloat = 18
        static let pianoRowHeightLandscape: CGFloat = 12
        static let pianoKeyColumn: CGFloat = 40
    }

    // Per-platform picks for values every layout needs.

    static func controlHeight(_ p: SaudadePlatform = .current) -> CGFloat {
        switch p { case .mac: control; case .pad: Touch.control; case .phone: Phone.control }
    }
    static func playDisc(_ p: SaudadePlatform = .current) -> CGFloat {
        switch p { case .mac: play; case .pad: Touch.play; case .phone: Phone.play }
    }
    static func transportHeight(_ p: SaudadePlatform = .current) -> CGFloat {
        switch p { case .mac: transport; case .pad: Touch.transport; case .phone: Phone.transport }
    }
    static func sleeveSize(_ p: SaudadePlatform = .current) -> CGFloat {
        switch p { case .mac: sleeve; case .pad: Touch.sleeve; case .phone: Phone.sleeve }
    }
    static func bandHeight(_ p: SaudadePlatform = .current) -> CGFloat {
        p == .phone ? Phone.band : band
    }
    static func noteThickness(_ p: SaudadePlatform = .current) -> CGFloat {
        p == .mac ? note : Touch.note
    }
    /// The smallest hit target: the control height on Mac, 44 on touch.
    static func hitTarget(_ p: SaudadePlatform = .current) -> CGFloat {
        p == .mac ? control : Touch.hit
    }
}

// MARK: - Stroke

enum SaudadeStroke {
    /// Separators. Draw at 1 px: `SaudadeStroke.hairline / displayScale`.
    static let hairline: CGFloat = 1
    /// Secondary control outlines.
    static let control: CGFloat = 1
    /// Playhead and selection top/bottom edges.
    static let playhead: CGFloat = 2
    /// Keyboard focus ring width.
    static let focus: CGFloat = 3
    /// Gap between a control's edge and its focus ring.
    static let focusOffset: CGFloat = 2
    /// Saudade glyph line weight on the 24 pt grid.
    static let icon: CGFloat = 1.75
}

// MARK: - Shadow

/// Elevation. Almost nothing is raised. Under Increase Contrast both shadows become borders
/// (`.saudadeShadow` handles that).
enum SaudadeShadow: Sendable {
    /// Cover art lifted off the band.
    case sleeve
    /// Project/mood cards on hover, the SectionBar, toasts.
    case raised

    struct Layer: Equatable, Sendable {
        var opacity: Double, radius: CGFloat, y: CGFloat
    }

    /// The shadow layers (CSS blur ÷ 2 is the SwiftUI radius).
    func layers(dark: Bool) -> [Layer] {
        switch (self, dark) {
        case (.sleeve, false): [Layer(opacity: 0.38, radius: 14, y: 10)]
        case (.sleeve, true): [Layer(opacity: 0.55, radius: 14, y: 10)]
        case (.raised, false): [Layer(opacity: 0.10, radius: 1, y: 1), Layer(opacity: 0.10, radius: 12, y: 8)]
        case (.raised, true): [Layer(opacity: 0.5, radius: 1, y: 1), Layer(opacity: 0.35, radius: 12, y: 8)]
        }
    }

    /// Shadow colour: violet-black in light (rgba(10,6,30) / rgba(20,16,40)), black in dark.
    func color(dark: Bool) -> Color {
        if dark { return .black }
        return self == .sleeve ? Color(red: 10 / 255, green: 6 / 255, blue: 30 / 255)
            : Color(red: 20 / 255, green: 16 / 255, blue: 40 / 255)
    }

    /// Border width that replaces the shadow under Increase Contrast.
    var highContrastBorder: CGFloat { self == .sleeve ? 1 : 1.5 }
}

private struct SaudadeShadowModifier<S: InsettableShape>: ViewModifier {
    let shadow: SaudadeShadow
    let shape: S
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        if contrast == .increased {
            content.overlay(shape.strokeBorder(scheme == .dark ? Color.white : .black, lineWidth: shadow.highContrastBorder))
        } else {
            let dark = scheme == .dark
            let layers = shadow.layers(dark: dark)
            let color = shadow.color(dark: dark)
            content
                .shadow(color: color.opacity(layers[0].opacity), radius: layers[0].radius, y: layers[0].y)
                .shadow(color: layers.count > 1 ? color.opacity(layers[1].opacity) : .clear,
                        radius: layers.count > 1 ? layers[1].radius : 0, y: layers.count > 1 ? layers[1].y : 0)
        }
    }
}

extension View {
    /// `shadow-sleeve` or `shadow-raised`; a 1–1.5 pt border instead under Increase Contrast.
    /// `shape` is the outline the border follows.
    func saudadeShadow<S: InsettableShape>(_ shadow: SaudadeShadow, in shape: S) -> some View {
        modifier(SaudadeShadowModifier(shadow: shadow, shape: shape))
    }

    func saudadeShadow(_ shadow: SaudadeShadow, cornerRadius: CGFloat = 0) -> some View {
        saudadeShadow(shadow, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

// MARK: - Motion

/// Durations and easing. Use the animations, not raw numbers:
///
///     withAnimation(SaudadeMotion.move) { collapsed.toggle() }
///     .animation(SaudadeMotion.animation(.quick, reduceMotion: reduceMotion), value: isHovered)
enum SaudadeMotion {
    /// `dur-tap`: press feedback, toggle fills.
    static let tap: Double = 0.10
    /// `dur-quick`: hover, selection, menus.
    static let quick: Double = 0.16
    /// `dur-move`: band collapse, inspector swap, sheet content.
    static let move: Double = 0.24
    /// `dur-theme`: Lo-Fi ⇄ Bossa cross-fade.
    static let theme: Double = 0.42
    /// `dur-note-release`: note glow fade after the playhead passes.
    static let noteRelease: Double = 0.18
    /// `dur-write-pulse`: one write-head pulse while generating.
    static let writePulse: Double = 1.2

    /// `ease-standard` (cubic-bezier(0.2, 0, 0, 1)) for moves.
    static func standard(_ duration: Double = move) -> Animation {
        .timingCurve(0.2, 0, 0, 1, duration: duration)
    }
    /// `ease-out` (cubic-bezier(0, 0, 0.2, 1)) for things appearing.
    static func easeOut(_ duration: Double = quick) -> Animation {
        .timingCurve(0, 0, 0.2, 1, duration: duration)
    }
    /// `ease-linear`: time only (playhead, Radio scroll).
    static func linear(_ duration: Double) -> Animation { .linear(duration: duration) }

    /// Press feedback (`dur-tap`).
    static var press: Animation { easeOut(tap) }
    /// Band collapse, inspector swap.
    static var moveAnimation: Animation { .snappy(duration: move) }
    /// Style cross-fade.
    static var themeAnimation: Animation { .easeInOut(duration: theme) }

    /// The animation, or nil (an instant swap) under Reduce Motion.
    static func animation(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }
}
