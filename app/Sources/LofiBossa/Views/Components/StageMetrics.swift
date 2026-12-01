import SwiftUI

/// Sizes of the Project screen's stage on the Mac and the iPad (components/TrackRow, Transport,
/// NoteLane). One stage serves both; only these numbers change.
struct StageMetrics: Sendable {
    /// Track tag column.
    var tagWidth: CGFloat
    /// Smallest track row; rows share the rest of the height.
    var laneMin: CGFloat
    /// Track rows while the piano roll is open.
    var laneCompact: CGFloat
    var ruler: CGFloat
    /// Mute, solo and lock keys.
    var key: CGSize
    /// Effects, rewrite and other icon buttons in the tag column.
    var iconButton: CGFloat
    /// Back and loop on the transport.
    var transportButton: CGFloat
    /// Instrument shape cue beside the track name.
    var shapeCue: CGFloat
    /// Effects and rewrite show on hover and focus with a pointer, always on touch.
    var isTouch: Bool
    var rulerStyle: TimelineRuler.Style

    static let mac = StageMetrics(
        tagWidth: SaudadeSize.trackTag, laneMin: SaudadeSize.laneMin, laneCompact: SaudadeSize.laneCompact,
        ruler: SaudadeSize.ruler, key: CGSize(width: 24, height: 20), iconButton: 24, transportButton: 32,
        shapeCue: 12, isTouch: false, rulerStyle: TimelineRuler.mac)

    static let pad = StageMetrics(
        tagWidth: SaudadeSize.Touch.trackTag, laneMin: SaudadeSize.Touch.laneMin, laneCompact: 52,
        ruler: 28, key: CGSize(width: 36, height: 32), iconButton: 36, transportButton: SaudadeSize.Touch.hit,
        shapeCue: 14, isTouch: true, rulerStyle: TimelineRuler.pad)

    static var current: StageMetrics { SaudadePlatform.current == .mac ? .mac : .pad }
}

private struct ChromeColorSchemeKey: EnvironmentKey { static let defaultValue: ColorScheme? = nil }

extension EnvironmentValues {
    /// The window's own appearance. The stage forces dark; popovers and menus opened from it
    /// (chrome, not stage) go back to this.
    var chromeColorScheme: ColorScheme? {
        get { self[ChromeColorSchemeKey.self] }
        set { self[ChromeColorSchemeKey.self] = newValue }
    }
}

extension View {
    /// Content that is chrome again (a popover from a track tag): the window's appearance.
    func chromeAppearance() -> some View { modifier(ChromeAppearance()) }

    /// The stage: dark in every appearance. Remembers the window's appearance for `chromeAppearance`.
    func stageAppearance() -> some View { modifier(StageAppearance()) }
}

private struct ChromeAppearance: ViewModifier {
    @Environment(\.chromeColorScheme) private var chrome
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View { content.environment(\.colorScheme, chrome ?? scheme) }
}

private struct StageAppearance: ViewModifier {
    @Environment(\.chromeColorScheme) private var chrome
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content
            .environment(\.colorScheme, .dark)
            .environment(\.chromeColorScheme, chrome ?? scheme)
    }
}

private struct StillRenderKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Set by the ImageRenderer review pictures (`ProjectScreenRenderTests`): AppKit-backed views
    /// (the scroll-wheel catcher, scroll views) draw as placeholders there, so they are left out
    /// or replaced by plain stacks. Never set in the app.
    var isStillRender: Bool {
        get { self[StillRenderKey.self] }
        set { self[StillRenderKey.self] = newValue }
    }
}

/// A vertical ScrollView, or the plain content in a still render (see `isStillRender`).
struct StillAwareScroll<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.isStillRender) private var isStillRender
    var body: some View {
        if isStillRender { content.frame(maxHeight: .infinity, alignment: .top).clipped() } else { ScrollView { content } }
    }
}
