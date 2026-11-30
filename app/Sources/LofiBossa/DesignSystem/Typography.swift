import SwiftUI
import CoreText
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// Type (docs/design/saudade/README.md, "Type"). Display is Fraunces (bundled, SIL OFL), text is
// SF Pro, numbers are SF Mono. Fraunces is only for song titles, screen titles, mood names, sheet
// and inspector headings, and empty-state headlines; never for controls or body text.
//
//     Text(song.title).saudadeFont(.displayXL)        // font, tracking, case, line height
//     Text("LO-FI · D MINOR").saudadeFont(.meta)
//     .font(.saudade(.readout))                       // the Font alone, when a modifier won't do
//
// On the Mac sizes are fixed. On iOS every style follows Dynamic Type: the SF styles are the
// system text styles, Fraunces and SF Mono scale relative to the style in `relativeTo`, and
// `ruler` stays fixed (hide it at accessibility sizes: `SaudadeTextStyle.showsRuler`).

// MARK: - Fraunces

/// Registers and builds the bundled Fraunces variable font.
enum SaudadeFonts {
    /// Resource name of the bundled font (app/Fonts, copied into both app targets).
    static let frauncesResource = "Fraunces[SOFT,WONK,opsz,wght]"

    /// Variation axes (four-character codes).
    enum Axis {
        static let weight = fourCC("wght")
        static let opticalSize = fourCC("opsz")
        static let softness = fourCC("SOFT")
        static let wonky = fourCC("WONK")
    }

    /// Softness for every display style: warm, inked serifs.
    static let softness: CGFloat = 50

    /// The base descriptor of the registered font, or nil when the font isn't in the bundle (a
    /// `swift run` build) or failed to register. Registration happens on first use.
    static let frauncesDescriptor: CTFontDescriptor? = {
        guard let url = Bundle.main.url(forResource: frauncesResource, withExtension: "ttf") else { return nil }
        // Already-registered is fine (a second app instance in tests); anything else falls back.
        var error: Unmanaged<CFError>?
        if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error),
           let code = error.map({ CFErrorGetCode($0.takeRetainedValue()) }),
           code != CTFontManagerError.alreadyRegistered.rawValue {
            return nil
        }
        let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
        return descriptors?.first
    }()

    static var isFrauncesAvailable: Bool { frauncesDescriptor != nil }

    /// Fraunces at a size, weight (100–900) and optical size (9–144), SOFT 50, WONK 0.
    static func fraunces(size: CGFloat, weight: CGFloat, opticalSize: CGFloat) -> CTFont? {
        guard let base = frauncesDescriptor else { return nil }
        let variations: [NSNumber: NSNumber] = [
            NSNumber(value: Axis.weight): NSNumber(value: Double(weight)),
            NSNumber(value: Axis.opticalSize): NSNumber(value: Double(opticalSize)),
            NSNumber(value: Axis.softness): NSNumber(value: Double(softness)),
            NSNumber(value: Axis.wonky): 0,
        ]
        let descriptor = CTFontDescriptorCreateCopyWithAttributes(
            base, [kCTFontVariationAttribute: variations] as CFDictionary)
        return CTFontCreateWithFontDescriptor(descriptor, size, nil)
    }

    private static func fourCC(_ s: String) -> UInt32 {
        s.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    }
}

// MARK: - Styles

/// The README type table.
enum SaudadeTextStyle: String, CaseIterable, Sendable {
    case displayXL, displayL, displayM, displayS
    case headline, body, label, caption
    case timecode, meta, readout, ruler

    enum Family: Sendable { case display, text, mono }

    /// The Dynamic Type style a scaled style follows on iOS.
    enum Relative: Sendable { case largeTitle, title2, headline, body, subheadline, footnote, caption }

    struct Spec: Equatable, Sendable {
        var family: Family
        /// Mac point size and line height.
        var size: CGFloat
        var lineHeight: CGFloat
        /// 400 regular, 500 medium, 600 semibold, 700 bold.
        var weight: CGFloat
        /// iPhone size (iPad uses `padSize`).
        var phoneSize: CGFloat
        var padSize: CGFloat
        /// nil: fixed size on iOS too.
        var relativeTo: Relative?
        /// Letter spacing in em.
        var tracking: CGFloat = 0
        var uppercase = false
        /// Fraunces optical size.
        var opticalSize: CGFloat = 0
    }

    var spec: Spec {
        switch self {
        case .displayXL: Spec(family: .display, size: 44, lineHeight: 46, weight: 700, phoneSize: 30, padSize: 44,
                              relativeTo: .largeTitle, tracking: -0.02, opticalSize: 72)
        case .displayL: Spec(family: .display, size: 32, lineHeight: 36, weight: 700, phoneSize: 30, padSize: 32,
                             relativeTo: .largeTitle, tracking: -0.015, opticalSize: 60)
        case .displayM: Spec(family: .display, size: 22, lineHeight: 26, weight: 600, phoneSize: 22, padSize: 22,
                             relativeTo: .title2, tracking: -0.01, opticalSize: 36)
        case .displayS: Spec(family: .display, size: 17, lineHeight: 22, weight: 600, phoneSize: 17, padSize: 17,
                             relativeTo: .headline, opticalSize: 24)
        case .headline: Spec(family: .text, size: 13, lineHeight: 16, weight: 600, phoneSize: 17, padSize: 17,
                             relativeTo: .headline)
        case .body: Spec(family: .text, size: 13, lineHeight: 18, weight: 400, phoneSize: 17, padSize: 17,
                         relativeTo: .body)
        case .label: Spec(family: .text, size: 12, lineHeight: 16, weight: 500, phoneSize: 15, padSize: 15,
                          relativeTo: .subheadline)
        case .caption: Spec(family: .text, size: 11, lineHeight: 14, weight: 500, phoneSize: 13, padSize: 13,
                            relativeTo: .footnote)
        case .timecode: Spec(family: .mono, size: 24, lineHeight: 28, weight: 500, phoneSize: 28, padSize: 28,
                             relativeTo: .title2)
        case .meta: Spec(family: .mono, size: 12, lineHeight: 16, weight: 500, phoneSize: 13, padSize: 13,
                         relativeTo: .caption, tracking: 0.06, uppercase: true)
        case .readout: Spec(family: .mono, size: 13, lineHeight: 16, weight: 500, phoneSize: 17, padSize: 17,
                            relativeTo: .body)
        case .ruler: Spec(family: .mono, size: 10, lineHeight: 12, weight: 500, phoneSize: 11, padSize: 11,
                          relativeTo: nil)
        }
    }

    /// Base size on a platform, before Dynamic Type.
    func baseSize(_ platform: SaudadePlatform = .current) -> CGFloat {
        switch platform {
        case .mac: spec.size
        case .pad: spec.padSize
        case .phone: spec.phoneSize
        }
    }

    /// The ruler hides at accessibility sizes; the transport shows the time instead.
    static func showsRuler(at size: DynamicTypeSize) -> Bool { !size.isAccessibilitySize }

    // MARK: Fonts

    /// The font at a given point size (already scaled for Dynamic Type).
    func font(size: CGFloat) -> Font {
        let s = spec
        switch s.family {
        case .display:
            if let ct = SaudadeFonts.fraunces(size: size, weight: s.weight, opticalSize: s.opticalSize) {
                return Font(ct)
            }
            return .system(size: size, weight: Self.fontWeight(s.weight), design: .serif)
        case .text:
            return .system(size: size, weight: Self.fontWeight(s.weight))
        case .mono:
            return .system(size: size, weight: Self.fontWeight(s.weight), design: .monospaced).monospacedDigit()
        }
    }

    /// The font for a Dynamic Type size (fixed on the Mac).
    func font(for dynamicTypeSize: DynamicTypeSize, platform: SaudadePlatform = .current) -> Font {
        #if os(iOS)
        // SF styles are the system text styles, so they follow Dynamic Type live.
        if platform != .mac, spec.family == .text, let style = spec.relativeTo {
            return Font.system(style.textStyle).weight(Self.fontWeight(spec.weight))
        }
        #endif
        return font(size: scaledSize(for: dynamicTypeSize, platform: platform))
    }

    /// The point size after Dynamic Type (the base size on the Mac or for fixed styles).
    func scaledSize(for dynamicTypeSize: DynamicTypeSize, platform: SaudadePlatform = .current) -> CGFloat {
        let base = baseSize(platform)
        #if os(iOS)
        guard platform != .mac, let style = spec.relativeTo else { return base }
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        return UIFontMetrics(forTextStyle: style.uiTextStyle).scaledValue(for: base, compatibleWith: traits)
        #else
        return base
        #endif
    }

    /// Extra line spacing so the line height matches the spec (scaled with the size).
    func lineSpacing(size: CGFloat) -> CGFloat {
        let s = spec
        let target = s.lineHeight * size / s.size
        return max(0, target - Self.naturalLineHeight(family: s.family, size: size, weight: s.weight, opticalSize: s.opticalSize))
    }

    private static func naturalLineHeight(family: Family, size: CGFloat, weight: CGFloat, opticalSize: CGFloat) -> CGFloat {
        let ct: CTFont
        switch family {
        case .display:
            ct = SaudadeFonts.fraunces(size: size, weight: weight, opticalSize: opticalSize)
                ?? CTFontCreateUIFontForLanguage(.system, size, nil)!
        case .text, .mono:
            ct = CTFontCreateUIFontForLanguage(.system, size, nil)!
        }
        return CTFontGetAscent(ct) + CTFontGetDescent(ct) + CTFontGetLeading(ct)
    }

    static func fontWeight(_ w: CGFloat) -> Font.Weight {
        switch w {
        case ..<450: .regular
        case ..<550: .medium
        case ..<650: .semibold
        default: .bold
        }
    }
}

#if os(iOS)
extension SaudadeTextStyle.Relative {
    var textStyle: Font.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title2: .title2
        case .headline: .headline
        case .body: .body
        case .subheadline: .subheadline
        case .footnote: .footnote
        case .caption: .caption
        }
    }

    var uiTextStyle: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title2: .title2
        case .headline: .headline
        case .body: .body
        case .subheadline: .subheadline
        case .footnote: .footnote
        case .caption: .caption1
        }
    }
}
#endif

extension Font {
    /// A Saudade text style at the default Dynamic Type size. Prefer `.saudadeFont(_:)`, which
    /// also follows the user's Dynamic Type size and applies tracking, case and line height.
    static func saudade(_ style: SaudadeTextStyle) -> Font {
        style.font(for: .large)
    }
}

private struct SaudadeFontModifier: ViewModifier {
    let style: SaudadeTextStyle
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        let spec = style.spec
        let size = style.scaledSize(for: dynamicTypeSize)
        content
            .font(style.font(for: dynamicTypeSize))
            .tracking(spec.tracking * size)
            .lineSpacing(style.lineSpacing(size: size))
            .textCase(spec.uppercase ? .uppercase : nil)
    }
}

extension View {
    /// Sets a Saudade text style: font (Dynamic Type on iOS), tracking, case and line height.
    func saudadeFont(_ style: SaudadeTextStyle) -> some View {
        modifier(SaudadeFontModifier(style: style))
    }
}
