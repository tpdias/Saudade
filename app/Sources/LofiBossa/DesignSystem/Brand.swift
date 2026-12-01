import SwiftUI

/// Saudade brand pieces. Display name: "Saudade — Lo-Fi & Bossa". The wordmark is "Saudade" in
/// Fraunces; the mark is the app icon's record (`RecordDisc`): a dark disc with a glow label ring
/// and four note bars in the stage track colours.
enum SaudadeBrand {
    static let name = "Saudade"
    static let displayName = "Saudade — Lo-Fi & Bossa"
}

/// Deprecated name for `SaudadeBrand`, kept for files other screen PRs own.
typealias LFBBrand = SaudadeBrand

/// The mark: the record from the app icon, in the current style.
struct SaudadeMark: View {
    var size: CGFloat = 56
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        RecordDisc(style: style, grooves: size >= 40)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// "Saudade" in the display face. `display-l` by default; pass another display style to resize.
struct SaudadeWordmark: View {
    var style: SaudadeTextStyle = .displayL

    var body: some View {
        Text(verbatim: SaudadeBrand.name)
            .saudadeFont(style)
            .foregroundStyle(Color.ink)
            .accessibilityAddTraits(.isHeader)
    }
}
