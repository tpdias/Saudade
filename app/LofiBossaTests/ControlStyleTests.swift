import AppKit
import SwiftUI
import XCTest
@testable import LofiBossa

/// The shared controls as they are drawn: the stage's colours in the light appearance, the focus
/// rings, the disabled looks and the app's own accent on the Mac's controls.
@MainActor
final class ControlStyleTests: XCTestCase {
    private let schemes: [ColorScheme] = [.light, .dark]

    // MARK: Drawing

    /// The view as drawn at 2x, on `ground`.
    private func draw<V: View>(_ view: V, on ground: Color, style: SaudadeStyle, scheme: ColorScheme) throws -> Picture {
        let renderer = ImageRenderer(content: view.background(ground).saudadeStyle(style).environment(\.colorScheme, scheme))
        renderer.scale = 2
        return try Picture(try XCTUnwrap(renderer.cgImage))
    }

    /// Pixels in sRGB, read at a point given as a fraction of the size.
    private struct Picture {
        let width: Int, height: Int
        private var bytes: [UInt8]

        init(_ image: CGImage) throws {
            width = image.width; height = image.height
            bytes = [UInt8](repeating: 0, count: width * height * 4)
            let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
            let (w, h) = (width, height)
            try bytes.withUnsafeMutableBytes { buffer in
                let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
        }

        func colour(_ x: Double, _ y: Double) -> SaudadeRGBA {
            let i = (Int(y * Double(height - 1)) * width + Int(x * Double(width - 1))) * 4
            return SaudadeRGBA(hex: String(format: "#%02X%02X%02X", Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2])))
        }
    }

    private func contrast(_ a: SaudadeRGBA, _ b: SaudadeRGBA) -> Double {
        func luminance(_ c: SaudadeRGBA) -> Double {
            func f(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * f(c.red) + 0.7152 * f(c.green) + 0.0722 * f(c.blue)
        }
        let l = [luminance(a), luminance(b)].sorted()
        return (l[1] + 0.05) / (l[0] + 0.05)
    }

    private func eachLook(_ body: (SaudadeStyle, ColorScheme) throws -> Void) rethrows {
        for style in SaudadeStyle.allCases { for scheme in schemes { try body(style, scheme) } }
    }

    // MARK: The stage

    func testThePlayDiscStandsOutOnTheTransport() throws {
        try eachLook { style, scheme in
            let disc = Button {} label: { Color.clear }.buttonStyle(.saudadePlayDisc).padding(6)
            let image = try draw(disc, on: style.transportGround, style: style, scheme: scheme)
            XCTAssertGreaterThanOrEqual(contrast(image.colour(0.5, 0.5), image.colour(0.01, 0.01)), 3, "\(style) \(scheme)")
        }
    }

    func testADisabledPlayDiscLooksDisabled() throws {
        try eachLook { style, scheme in
            let disc = Button {} label: { Color.clear }.buttonStyle(.saudadePlayDisc)
            let on = try draw(disc, on: style.transportGround, style: style, scheme: scheme)
            let off = try draw(disc.disabled(true), on: style.transportGround, style: style, scheme: scheme)
            XCTAssertNotEqual(on.colour(0.5, 0.5), off.colour(0.5, 0.5), "\(style) \(scheme)")
        }
    }

    func testTheSoloKeyStandsOutWhenOn() throws {
        try eachLook { style, scheme in
            let key = Toggle(isOn: .constant(true)) { Text("Solo") }
                .toggleStyle(StageKeyToggleStyle(kind: .solo, size: CGSize(width: 40, height: 40))).padding(6)
            let image = try draw(key, on: style.ground, style: style, scheme: scheme)
            XCTAssertGreaterThanOrEqual(contrast(image.colour(0.25, 0.5), image.colour(0.01, 0.01)), 3, "\(style) \(scheme)")
        }
    }

    func testTheTrackShapesStandOutOnTheStage() throws {
        try eachLook { style, scheme in
            for track in [TrackID.piano, .bass, .guitar, .drums] {   // filled in the middle
                let image = try draw(TrackGlyph(id: track, size: 100, onStage: true), on: style.ground, style: style, scheme: scheme)
                let x = 23.0 / (Double(image.width) / 2)
                XCTAssertGreaterThanOrEqual(contrast(image.colour(x, 0.5), image.colour(0, 0)), 3, "\(track) \(style) \(scheme)")
            }
        }
    }

    func testTheEmptyLanesWriteButtonReads() throws {
        try eachLook { style, scheme in
            let image = try draw(EmptyLane(trackName: "Piano") {}, on: style.ground, style: style, scheme: scheme)
            let ground = image.colour(0, 0)
            // The strongest pixel of the button's own half: the inside of a letter's stroke.
            var best = 1.0
            for x in stride(from: 0.55, through: 0.95, by: 0.002) {
                for y in stride(from: 0.2, through: 0.8, by: 0.02) { best = max(best, contrast(image.colour(x, y), ground)) }
            }
            XCTAssertGreaterThanOrEqual(best, 4.5, "\(style) \(scheme)")
        }
    }

    func testTheFocusRingShowsOnTheStage() throws {
        try eachLook { style, scheme in
            let ring = Color.clear.frame(width: 40, height: 40).saudadeFocusRing(true, in: Rectangle(), onStage: true).padding(10)
            let image = try draw(ring, on: style.ground, style: style, scheme: scheme)
            XCTAssertGreaterThanOrEqual(contrast(image.colour(0.5, 6.5 / 60), image.colour(0, 0)), 3, "\(style) \(scheme)")
        }
    }

    /// Every pair on the light-aware stage, the transport and the band, from the tokens: text
    /// 4.5:1, shapes, fills and focus rings 3:1, with and without Increase Contrast.
    func testStageColoursHaveEnoughContrastInEveryAppearance() {
        for style in SaudadeStyle.allCases {
            for look in SaudadeAppearance.allCases {
                func check(_ a: SaudadeColorValue, on b: SaudadeColorValue, atLeast least: Double, _ what: String) {
                    let ratio = contrast(a.resolved(in: look), b.resolved(in: look))
                    XCTAssertGreaterThanOrEqual(ratio, least, "\(what), \(style) \(look)")
                }
                let ground = style.groundValue, transport = style.transportGroundValue
                check(style.stageGlowValue, on: ground, atLeast: 4.5, "Write Piano")
                check(style.stageGlowValue, on: transport, atLeast: 4.5, "loop range")
                check(style.onStageGlowValue, on: style.stageGlowValue, atLeast: 4.5, "play and Solo glyph")
                for track in TrackID.allCases { check(track.sgNoteValue, on: ground, atLeast: 3, "\(track) shape") }
                check(Color.sgFocusValue, on: ground, atLeast: 3, "focus on the stage")
                check(Color.sgFocusValue, on: transport, atLeast: 3, "focus on the transport")
                check(style.bandFocusValue, on: style.token(.band).value, atLeast: 3, "focus on the band")
                check(style.onBandActionValue, on: style.bandActionValue, atLeast: 4.5, "band primary")
            }
        }
    }

    /// At night, and on the surfaces that are always dark, nothing changed.
    func testTheStageKeepsItsGlowInTheDark() {
        for style in SaudadeStyle.allCases {
            for look in [SaudadeAppearance.dark, .darkHighContrast] {
                XCTAssertEqual(style.stageGlowValue.resolved(in: look), style.token(.glow).value.resolved(in: look))
                XCTAssertEqual(style.onStageGlowValue.resolved(in: look), style.token(.onGlow).value.resolved(in: look))
                XCTAssertEqual(Color.sgFocusValue.resolved(in: look), SaudadeColorToken.focusStage.value.resolved(in: look))
            }
        }
    }

    // MARK: The Mac's own controls, redrawn

    /// The checkbox is filled with the style's accent, whatever the Mac's, and its check reads.
    func testTheCheckboxUsesTheAppsAccent() throws {
        try eachLook { style, scheme in
            let box = Toggle(isOn: .constant(true)) { Color.clear.frame(width: 60, height: 14) }.checkboxToggleStyle()
            let image = try draw(box, on: .surface, style: style, scheme: scheme)
            let look = SaudadeAppearance(scheme, NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? .increased : .standard)
            let accent = style.token(.accent).value.resolved(in: look), fill = image.colour(2 / 80, 0.5)
            XCTAssertLessThan(abs(fill.red - accent.red) + abs(fill.green - accent.green) + abs(fill.blue - accent.blue), 0.03,
                              "\(style) \(scheme): \(fill), not \(accent)")
            XCTAssertGreaterThanOrEqual(contrast(style.token(.onAccent).value.resolved(in: look), accent), 4.5)
        }
    }

    func testTheArrowKeysMoveAPickersChoice() {
        XCTAssertEqual(SaudadePicker.neighbour(of: 1, in: [1, 2, 3], step: 1), 2)
        XCTAssertEqual(SaudadePicker.neighbour(of: 3, in: [1, 2, 3], step: -1), 2)
        XCTAssertNil(SaudadePicker.neighbour(of: 3, in: [1, 2, 3], step: 1), "stops at the end")
        XCTAssertNil(SaudadePicker.neighbour(of: 1, in: [1, 2, 3], step: -1))
        XCTAssertEqual(SaudadePicker.neighbour(of: 1, in: [1, 2, 3], step: 1, isDisabled: { $0 == 2 }), 3, "skips what can't be chosen")
        XCTAssertNil(SaudadePicker.neighbour(of: 1, in: [1, 2], step: 1, isDisabled: { $0 == 2 }))
    }

    /// The inspector's three tabs in every language, in its narrowest column (240 pt).
    func testTheInspectorsTabsFitItsNarrowestColumn() throws {
        let tabs = InspectorTab.allCases.map(\.rawValue)
        let gap = SaudadePickerMetrics.gap, count = CGFloat(tabs.count)
        let room = (240 - 2 * SaudadeSpace.s16 - 2 * gap - (count - 1) * gap) / count - 2 * SaudadePickerMetrics.padding
        let font = NSFont.systemFont(ofSize: SaudadePickerMetrics.fontSize, weight: .semibold)
        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertTrue(languages.contains("de"), "\(languages)")
        for language in languages {
            let bundle = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)))
            for tab in tabs {
                let word = bundle.localizedString(forKey: tab, value: nil, table: nil)
                let width = (word as NSString).size(withAttributes: [.font: font]).width
                XCTAssertLessThanOrEqual(width * SaudadePickerMetrics.minimumScale, room, "\(word) (\(language))")
            }
        }
    }

    // MARK: Fingers

    func testASmallControlGetsAFingersRoomToHit() {
        let small = SaudadeHitShape(drawn: Circle(), minimum: CGSize(width: 44, height: 44))
        XCTAssertEqual(small.path(in: CGRect(x: 0, y: 0, width: 28, height: 20)).boundingRect, CGRect(x: -8, y: -12, width: 44, height: 44))
        XCTAssertEqual(small.path(in: CGRect(x: 0, y: 0, width: 80, height: 28)).boundingRect, CGRect(x: 0, y: -8, width: 80, height: 44))
        let big = CGRect(x: 0, y: 0, width: 50, height: 50)
        XCTAssertEqual(small.path(in: big), Circle().path(in: big))
        let mac = SaudadeHitShape(drawn: Circle(), minimum: .zero), tiny = CGRect(x: 0, y: 0, width: 10, height: 10)
        XCTAssertEqual(mac.path(in: tiny), Circle().path(in: tiny))
    }

    // MARK: The mini player

    func testTheMiniPlayerSaysPausedWhenPaused() {
        for style in MusicStyle.allCases {
            XCTAssertNotEqual(MiniPlayer.status(isPlaying: true, style: style), MiniPlayer.status(isPlaying: false, style: style))
        }
        XCTAssertNotEqual(MiniPlayer.status(isPlaying: false, style: .lofi), MiniPlayer.status(isPlaying: false, style: .bossa))
    }

    // MARK: Pictures

    /// The controls as the Mac draws them, for review. Skipped unless `SAUDADE_RENDER_DIR` is set.
    func testRenderTheControls() throws {
        guard let dir = ProcessInfo.processInfo.environment["SAUDADE_RENDER_DIR"] else { throw XCTSkip("SAUDADE_RENDER_DIR not set") }
        for scheme in schemes {
            let view = HStack(alignment: .top, spacing: 0) { ForEach(SaudadeStyle.allCases, id: \.self) { Self.sheet($0) } }
                .environment(\.controlActiveState, .key).environment(\.colorScheme, scheme)
            let host = NSHostingView(rootView: view)
            host.frame = CGRect(x: 0, y: 0, width: 640, height: 470)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now + 0.3)
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/controls-\(scheme).png"))
        }
    }

    private static func sheet(_ style: SaudadeStyle) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                SaudadePicker("Inspector", selection: .constant("Versions"), options: ["Sound", "Versions", "Talk"]) { Text(verbatim: $0) }
                SaudadePicker("Inspector", selection: .constant("Versionen"), options: ["Sound", "Versionen", "Sprechen"]) { Text(verbatim: $0) }
                SaudadePicker("Tool", selection: .constant(1), options: [1, 2], symbol: { $0 == 1 ? "cursorarrow" : "pencil.tip" }) {
                    Text(verbatim: "\($0)")
                }
                .fixedSize()
                HStack {
                    Toggle("On", isOn: .constant(true)).checkboxToggleStyle()
                    Toggle("Off", isOn: .constant(false)).checkboxToggleStyle()
                    Toggle("Off", isOn: .constant(true)).checkboxToggleStyle().disabled(true)
                }
                Toggle("Follow", isOn: .constant(true)).toggleStyle(.button).controlSize(.small)
            }
            .frame(width: 208).padding(16)
            HStack(spacing: 12) {
                Button("Extend") {}.buttonStyle(.saudadeBand())
                Button("Generate") {}.buttonStyle(.saudadeBand(primary: true))
                    .saudadeFocusRing(true, in: RoundedRectangle(cornerRadius: 10), color: style.bandFocus)
            }
            .padding(16).frame(width: 320, alignment: .leading).background(style.band)
            VStack(alignment: .leading) {
                HStack { ForEach(TrackID.allCases) { TrackGlyph(id: $0, size: 18, onStage: true) } }
                EmptyLane(trackName: "Piano") {}
                HStack {
                    Toggle(isOn: .constant(true)) { Text("Solo") }.toggleStyle(StageKeyToggleStyle(kind: .solo))
                    Toggle(isOn: .constant(false)) { Text("Solo") }.toggleStyle(StageKeyToggleStyle(kind: .solo))
                        .saudadeFocusRing(true, cornerRadius: 4, onStage: true)
                }
            }
            .padding(16).frame(width: 320, alignment: .leading).background(style.ground)
            HStack(spacing: 16) {
                Button {} label: { Image(systemName: "play.fill") }.buttonStyle(.saudadePlayDisc)
                Button {} label: { Image(systemName: "play.fill") }.buttonStyle(.saudadePlayDisc).disabled(true)
                Button {} label: { Image(systemName: "play.fill") }.buttonStyle(.saudadePlayDisc)
                    .saudadeFocusRing(true, in: Circle(), onStage: true)
            }
            .padding(16).frame(width: 320, alignment: .leading).background(style.transportGround)
        }
        .frame(width: 320)
        .background(Color.surface)
        .saudadeStyle(style)
    }
}
