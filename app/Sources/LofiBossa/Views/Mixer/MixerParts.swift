import SwiftUI

// What the Mixer is drawn with on every device: the lava lamps, the bead meters, the pan track and
// the small waves. They follow the window's appearance, as the stage does; the iPhone's rows force
// dark, as its track cards do.

// MARK: - Colours

extension SaudadeRGBA {
    /// `amount` of the way to another colour.
    func mixed(with other: SaudadeRGBA, _ amount: Double) -> SaudadeRGBA {
        var c = self
        c.red += (other.red - red) * amount
        c.green += (other.green - green) * amount
        c.blue += (other.blue - blue) * amount
        return c
    }
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
    static let white = SaudadeRGBA(hex: "#FFFFFF"), black = SaudadeRGBA(hex: "#000000")
}

/// The Mixer's grounds and the depth of its wax, in one style and appearance.
struct MixerPalette: Equatable {
    /// A channel's card, the sunk ground of a control, and the ground behind a wave.
    let card, sunk, picture: SaudadeRGBA
    /// What a wax colour deepens towards.
    let deep: SaudadeRGBA
    let appearance: SaudadeAppearance

    init(_ style: SaudadeStyle, scheme: ColorScheme, contrast: ColorSchemeContrast) {
        appearance = SaudadeAppearance(isDark: scheme == .dark, increasedContrast: contrast == .increased)
        let night = appearance.isDark, lofi = style == .lofi
        func pick(_ lofiNight: String, _ bossaNight: String, _ lofiDay: String, _ bossaDay: String) -> SaudadeRGBA {
            SaudadeRGBA(hex: night ? (lofi ? lofiNight : bossaNight) : (lofi ? lofiDay : bossaDay))
        }
        card = pick("#1D1836", "#0F3034", "#FFFFFF", "#FFFDF6")
        sunk = pick("#2D2650", "#17434A", "#DCD5F2", "#E9DEBF")
        picture = pick("#0D0A1B", "#05181B", "#ECE7FA", "#F5ECD5")
        deep = pick("#4A2BC0", "#0E6F62", "#2A1580", "#0A4A42")
    }

    /// A track's wax; nil: the song's.
    func wax(_ id: TrackID?, style: SaudadeStyle) -> SaudadeRGBA {
        (id?.sgNoteValue ?? style.stageGlowValue).resolved(in: appearance)
    }
}

/// Hands its content the Mixer's colours here.
struct MixerPaletteReader<Content: View>: View {
    @Environment(\.saudadeStyle) private var style
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewBuilder let content: (MixerPalette, SaudadeStyle) -> Content
    var body: some View { content(MixerPalette(style, scheme: scheme, contrast: contrast), style) }
}

/// The rounded card behind a channel or a row.
struct MixerCard: ViewModifier {
    var isSelected = false
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        MixerPaletteReader { palette, style in
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            content
                .background(palette.card.color, in: shape)
                .overlay {
                    shape.strokeBorder(isSelected ? style.stageGlow : contrast == .increased ? .sgLineStrong : .clear,
                                       lineWidth: isSelected ? 2 : 1)
                        .allowsHitTesting(false)
                }
        }
    }
}

// MARK: - What is heard

/// The levels the Mixer shows. They rise at once and fall slowly, so a meter can be read, and are
/// worked out once per frame however many views ask.
@MainActor final class MixerLevels {
    private let model: ProjectViewModel
    private var shown: [TrackID?: (level: Double, at: Date)] = [:]
    private var waves: [TrackID: [Double]] = [:]
    private var spectra: [TrackID: [Double]] = [:]

    init(_ model: ProjectViewModel) { self.model = model }

    /// 0...1 along the meter, for a track or (nil) the whole song.
    func level(_ id: TrackID?, at now: Date) -> Double {
        let last = shown[id]
        if let last, now <= last.at { return last.level }
        let fallen = max((last?.level ?? 0) - 1.5 * min(now.timeIntervalSince(last?.at ?? now), 1), 0)
        let level = max(Self.along(meter: model.isSounding ? model.audio.peak(of: id) : 0), fallen)
        shown[id] = (level, now)
        return level
    }

    /// Where a peak (1 is full scale) stands on a meter of 48 dB.
    nonisolated static func along(meter peak: Double) -> Double {
        guard peak > 0.0001 else { return 0 }
        return min(max(1 + 20 * log10(peak) / 48, 0), 1)
    }

    /// `points` heights (-1...1) of the wave a track makes now. Between two notes the last one
    /// dies away. Ask once a frame; nil when nothing plays.
    func wave(_ id: TrackID, points: Int) -> [Double]? {
        guard model.isSounding, let samples = model.audio.wave(of: id, count: 2048) else { waves[id] = nil; return nil }
        let last = waves[id].flatMap { $0.count == points ? $0 : nil } ?? [Double](repeating: 0, count: points)
        let now = Self.picture(of: samples, points: points) ?? last.map { $0 * 0.93 }
        waves[id] = now
        return now
    }

    /// The end of `samples` as a picture, starting where it crosses zero on the way up so it
    /// stands still; nil when it is silent.
    nonisolated static func picture(of samples: [Float], points: Int, window: Int = 900) -> [Double]? {
        guard samples.count > window, points > 1 else { return nil }
        let loudest = Double(samples.reduce(0) { max($0, abs($1)) })
        guard loudest > 0.002 else { return nil }
        // The newest crossing that still leaves a whole window after it.
        let start = stride(from: samples.count - window - 1, to: 0, by: -1)
            .first { samples[$0 - 1] <= 0 && samples[$0] > 0 } ?? samples.count - window
        let step = Double(window) / Double(points)
        // Quiet passages are drawn larger than they are, but never as tall as loud ones.
        let size = pow(loudest, 0.3) / loudest
        return (0..<points).map { i in
            let from = start + Int(Double(i) * step), to = min(max(from + Int(step), from + 1), samples.count)
            let mean = samples[from..<to].reduce(0, +) / Float(to - from)
            return min(max(Double(mean) * size, -1), 1)
        }
    }

    /// How much there is of each pitch (0...1), low to high like the tone picture's width.
    func spectrum(_ id: TrackID) -> [Double]? {
        guard model.isSounding, let samples = model.audio.wave(of: id, count: 2048) else { spectra[id] = nil; return nil }
        let now = Self.spectrum(of: samples, bars: 24), last = spectra[id] ?? now
        let shown = zip(now, last).map { max($0, $1 - 0.04) }
        spectra[id] = shown
        return shown
    }

    /// One tuned filter per bar (Goertzel): far less work than a full transform for so few.
    nonisolated static func spectrum(of samples: [Float], bars: Int, sampleRate: Double = 44100) -> [Double] {
        guard samples.count > 1 else { return [Double](repeating: 0, count: bars) }
        let count = Double(samples.count)
        let faded = samples.enumerated().map { Double($1) * (0.5 - 0.5 * cos(2 * .pi * Double($0) / (count - 1))) }
        return (0..<bars).map { bar in
            let turn = 2 * cos(2 * .pi * ShapePicture.hertz(x: Double(bar) + 0.5, width: Double(bars)) / sampleRate)
            var a = 0.0, b = 0.0
            for s in faded { (a, b) = (s + turn * a - b, a) }
            let size = max(a * a + b * b - turn * a * b, 0).squareRoot() * 4 / count
            return min(max(1 + 20 * log10(max(size, 1e-6)) / 60, 0), 1)   // 60 dB from bottom to top
        }
    }

    /// The picture while nothing plays: a calm wave, a little different for each instrument, that
    /// takes on the blended wave and the tone of its sound.
    nonisolated static func resting(_ id: TrackID, sound: SoundValues? = nil, points: Int) -> [Double] {
        let kind = Double(TrackID.allCases.firstIndex(of: id) ?? 0), sound = sound ?? SoundValues()
        let blend = sound[.blend], shape = sound[.shape]
        func gain(_ band: SoundControl) -> Double { pow(10, sound[band] / 20) }
        let low = 0.5 * gain(.low), middle = 0.24 * gain(.middle), high = 0.12 * gain(.high)
        let size = min(0.86 / (low + middle + high), 1.4)
        return (0..<points).map { i in
            let a = Double(i) / Double(max(points - 1, 1)) * 2 * .pi * (id == .bass ? 1.5 : 2.5)
            let own = (low * sin(a) + middle * sin(2 * a + 0.7 + kind) + high * sin(3 * a + 1.9 * kind)) * size
            return own + (0.8 * synth(shape, at: a / (2 * .pi)) - own) * blend
        }
    }

    /// The synth's wave at `turn` (1 is once round): round, triangle, saw, then square.
    nonisolated static func synth(_ shape: Double, at turn: Double) -> Double {
        let t = turn - turn.rounded(.down)
        let waves = [sin(2 * .pi * t), 1 - 4 * abs((t + 0.25).truncatingRemainder(dividingBy: 1) - 0.5), 1 - 2 * t, t < 0.5 ? 1 : -1]
        let at = min(max(shape, 0), 1) * 3, i = min(Int(at), 2), k = at - Double(i)
        return waves[i] * (1 - k) + waves[i + 1] * k
    }
}

/// Redraws its content about 30 times a second while the song plays and for a moment after, so the
/// meters come to rest, and not at all otherwise.
struct MixerFrames<Content: View>: View {
    let isPlaying: Bool
    @ViewBuilder let content: (Date) -> Content
    @State private var isMoving = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isPlaying && !isMoving)) { content($0.date) }
            .task(id: isPlaying) {
                if isPlaying { isMoving = true; return }
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { isMoving = false }
            }
    }
}

// MARK: - Dragging

/// A drag along one axis that starts from where the control is, so touching it never makes the
/// sound jump. On iOS it leaves the other direction to the list or the row of channels around it.
private struct MixerDrag: ViewModifier {
    let axis: Axis
    /// The press, where it is (Mac only: a click beside the handle moves it there).
    let onBegan: (CGPoint) -> Void
    let onMoved: (CGFloat) -> Void
    let onEnded: () -> Void
    @State private var isDragging = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        #if os(iOS)
        content.gesture(AxisPan(axis: axis, isEnabled: isEnabled, onBegan: onBegan, onMoved: onMoved, onEnded: onEnded))
        #else
        content.gesture(DragGesture(minimumDistance: 0)
            .onChanged { g in
                if !isDragging { isDragging = true; onBegan(g.startLocation) }
                onMoved(axis == .horizontal ? g.translation.width : g.translation.height)
            }
            .onEnded { _ in isDragging = false; onEnded() }, isEnabled: isEnabled)
        #endif
    }
}

#if os(iOS)
private struct AxisPan: UIGestureRecognizerRepresentable {
    let axis: Axis
    let isEnabled: Bool
    let onBegan: (CGPoint) -> Void
    let onMoved: (CGFloat) -> Void
    let onEnded: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var axis = Axis.horizontal
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let v = pan.velocity(in: pan.view)
            return axis == .horizontal ? abs(v.x) > abs(v.y) : abs(v.y) > abs(v.x)
        }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        context.coordinator.axis = axis
        pan.delegate = context.coordinator
        return pan
    }
    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) { pan.isEnabled = isEnabled }
    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let moved = pan.translation(in: pan.view), along = axis == .horizontal ? moved.x : moved.y
        switch pan.state {
        case .began: onBegan(context.converter.localLocation); onMoved(along)
        case .changed: onMoved(along)
        // The last stretch of a quick drag comes only with its end.
        case .ended: onMoved(along); onEnded()
        case .cancelled, .failed: onEnded()
        default: break
        }
    }
}
#endif

/// A number the Mixer's controls move: dragged along `length` points, stepped with the arrow keys,
/// put back with a double click, and a plain slider to VoiceOver.
private struct MixerControl: ViewModifier {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    let axis: Axis
    /// Points of travel from one end to the other.
    let length: CGFloat
    let defaultValue: Double
    /// Holds on to this value when a drag passes near it.
    var snap: Double? = nil
    let format: (Double) -> String
    /// Where the handle is now, and whether a press there grabs it (elsewhere a click moves it).
    let handle: CGFloat
    /// The handle's size: the focus ring goes around it, not around the whole control.
    let handleSize: CGSize
    let onDragging: (Bool) -> Void
    /// Wraps a drag into one undo step.
    let onGesture: (Bool) -> Void

    @State private var from: Double?
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var isEnabled
    private var span: Double { range.upperBound - range.lowerBound }

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .modifier(MixerDrag(axis: axis) { place in
                onGesture(true)
                onDragging(true)
                from = value
                #if os(macOS)
                focused = true
                let press = axis == .horizontal ? place.x : place.y
                if abs(press - handle) > 14 {
                    let moved = Double((axis == .horizontal ? press - handle : handle - press) / max(length, 1)) * span
                    from = min(max(value + moved, range.lowerBound), range.upperBound)
                }
                #endif
            } onMoved: { points in
                var to = (from ?? value) + Double((axis == .horizontal ? points : -points) / max(length, 1)) * span * fine
                if let snap, abs(to - snap) < span * 0.02 { to = snap }
                set(to)
            } onEnded: {
                from = nil
                onDragging(false)
                onGesture(false)
            })
            .simultaneousGesture(TapGesture(count: 2).onEnded { set(defaultValue) }, isEnabled: isEnabled)
            .opacity(isEnabled ? 1 : 0.5)
            #if os(macOS)
            .overlay {
                GeometryReader { geo in
                    Color.clear.frame(width: handleSize.width, height: handleSize.height)
                        .saudadeFocusRing(focused, in: Capsule(), onStage: true)
                        .position(x: axis == .horizontal ? handle : geo.size.width / 2, y: axis == .horizontal ? geo.size.height / 2 : handle)
                }
                .allowsHitTesting(false)
            }
            .focusable(isEnabled, interactions: .edit)
            .focused($focused)
            .focusEffectDisabled()
            .onKeyPress(keys: axis == .horizontal ? [.leftArrow, .rightArrow] : [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
                guard press.modifiers.isDisjoint(with: [.command, .option, .control]) else { return .ignored }
                let up = press.key == .upArrow || press.key == .rightArrow
                set(value + (up ? 1 : -1) * span * (press.modifiers.contains(.shift) ? 0.1 : 0.01))
                return .handled
            }
            #endif
            .accessibilityRepresentation {
                Slider(value: Binding(get: { value }, set: set), in: range) { Text(verbatim: title) }
                    .accessibilityValue(format(value))
            }
    }

    private var fine: Double {
        #if os(macOS)
        NSEvent.modifierFlags.contains(.shift) ? 0.25 : 1
        #else
        1
        #endif
    }

    private func set(_ v: Double) {
        let to = min(max(v, range.lowerBound), range.upperBound)
        if to != value { value = to }
    }
}

// MARK: - Lava lamp fader

/// Volume as a lava lamp: the pool is how loud the track is set, and blobs break off and rise as
/// it plays. Muted, the wax is dull and still.
struct LavaLampFader: View {
    let title: String
    let track: TrackID
    @Binding var volume: Double
    let isAudible: Bool
    let isPlaying: Bool
    let levels: MixerLevels
    let onGesture: (Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDragging = false

    private static let top: CGFloat = 23, bottom: CGFloat = 20

    var body: some View {
        GeometryReader { geo in
            let length = max(geo.size.height - Self.top - Self.bottom, 1)
            let surface = Self.top + length * (1 - volume)
            MixerPaletteReader { palette, style in
                MixerFrames(isPlaying: isPlaying) { now in
                    Canvas { ctx, size in
                        let t = reduceMotion ? 0 : now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                        draw(&ctx, size: size, surface: surface, t: t, level: levels.level(track, at: now),
                             palette: palette, wax: palette.wax(track, style: style))
                    }
                }
            }
            .modifier(MixerControl(title: title, value: $volume, axis: .vertical, length: length,
                                   defaultValue: Track(id: track, instrument: "").volume,
                                   format: { $0.formatted(.percent.precision(.fractionLength(0))) },
                                   handle: surface, handleSize: CGSize(width: Self.grip(geo.size, surface: surface), height: 18),
                                   onDragging: { isDragging = $0 }, onGesture: onGesture))
        }
    }

    /// The grip's width: the glass's where it is, less a margin.
    private static func grip(_ size: CGSize, surface: CGFloat) -> CGFloat {
        let down = (surface - 5) / max(size.height - 11, 1)
        return max(size.width * 0.64 + (size.width * 0.36 - 6) * down - 14, 0)
    }

    /// A lamp's glass, narrower at the top.
    private func glass(_ size: CGSize) -> Path {
        let x = size.width / 2, top = size.width * 0.32, bottom = size.width / 2 - 3, y0: CGFloat = 5, y1 = size.height - 6
        var p = Path()
        p.move(to: CGPoint(x: x - top + 10, y: y0))
        p.addLine(to: CGPoint(x: x + top - 10, y: y0))
        p.addQuadCurve(to: CGPoint(x: x + top + 1, y: y0 + 12), control: CGPoint(x: x + top, y: y0))
        p.addLine(to: CGPoint(x: x + bottom, y: y1 - 14))
        p.addQuadCurve(to: CGPoint(x: x + bottom - 14, y: y1), control: CGPoint(x: x + bottom, y: y1))
        p.addLine(to: CGPoint(x: x - bottom + 14, y: y1))
        p.addQuadCurve(to: CGPoint(x: x - bottom, y: y1 - 14), control: CGPoint(x: x - bottom, y: y1))
        p.addLine(to: CGPoint(x: x - top - 1, y: y0 + 12))
        p.addQuadCurve(to: CGPoint(x: x - top + 10, y: y0), control: CGPoint(x: x - top, y: y0))
        p.closeSubpath()
        return p
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, surface: CGFloat, t: Double, level: Double,
                      palette: MixerPalette, wax: SaudadeRGBA) {
        let glass = glass(size), x = size.width / 2, dark = wax.mixed(with: palette.deep, 0.55)
        ctx.fill(glass, with: .color(palette.sunk.color))
        var inside = ctx
        inside.clip(to: glass)
        if isAudible && !reduceMotion && level > 0.02 {
            let room = surface - 13
            for i in 0..<5 {
                let q = (t * (0.13 + Double(i) * 0.021) + Double(i) * 0.23).truncatingRemainder(dividingBy: 1)
                let r = (3 + Double(i % 3) * 2.4) * (0.45 + 0.95 * level) * (1 - q * 0.5)
                guard room > 24, r > 1 else { continue }
                let y = surface - 11 - r - q * (room - 14) * (0.35 + 0.65 * level)
                guard y > 5 + r else { continue }
                var blob = inside
                blob.opacity = min((1 - q) * 3, 1) * min(level * 5, 1)
                let bx = x + (Double(i) - 2) * size.width * 0.09 + 4 * sin(t * 1.3 + Double(i) * 2)
                blob.fill(Path(ellipseIn: CGRect(x: bx - r, y: y - r + 1.5, width: r * 2, height: r * 2)), with: .color(dark.color))
                blob.fill(Path(ellipseIn: CGRect(x: bx - r, y: y - r, width: r * 2, height: r * 2)), with: .color(wax.color))
            }
        }
        let swell = reduceMotion || !isAudible ? 0 : 1.5 + 3 * level + (isDragging ? 1.5 : 0)
        func pool(_ lift: CGFloat) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: 0, y: size.height))
            for i in 0...24 {
                let px = size.width * CGFloat(i) / 24
                p.addLine(to: CGPoint(x: px, y: surface - lift + swell * sin(px * 0.13 + t * 2.6)))
            }
            p.addLine(to: CGPoint(x: size.width, y: size.height))
            p.closeSubpath()
            return p
        }
        if isAudible {
            inside.fill(pool(4), with: .color(wax.mixed(with: .white, 0.4).color))
            inside.fill(pool(0), with: .linearGradient(Gradient(colors: [wax.color, dark.color]), startPoint: CGPoint(x: 0, y: surface),
                                                       endPoint: CGPoint(x: 0, y: size.height)))
        } else {
            inside.fill(pool(0), with: .color(palette.sunk.mixed(with: wax, 0.3).color))
        }
        if palette.appearance == .darkHighContrast || palette.appearance == .lightHighContrast {
            ctx.stroke(glass, with: .color(.sgLineStrong), lineWidth: 1)
        }
        // The grip, as wide as the glass where it is.
        let grip = Self.grip(size, surface: surface)
        func bar(_ y: CGFloat) -> Path { Path(roundedRect: CGRect(x: x - grip / 2, y: y, width: grip, height: 15), cornerRadius: 7.5) }
        ctx.fill(bar(surface - 6), with: .color(SaudadeRGBA(hex: "#A9A2C4").color))
        ctx.fill(bar(surface - 9), with: .color(.white))
        for d in [-6.0, 0, 6] {
            ctx.fill(Path(roundedRect: CGRect(x: x + d - 1, y: surface - 5, width: 2, height: 7), cornerRadius: 1),
                     with: .color(wax.mixed(with: .black, 0.35).color))
        }
    }
}

// MARK: - Meter

/// The level as a string of beads, up a channel or along a row. The last ones turn white by night
/// and dark by day.
struct BeadMeter: View {
    /// nil: the whole song.
    let track: TrackID?
    let axis: Axis
    let isPlaying: Bool
    let levels: MixerLevels

    var body: some View {
        MixerPaletteReader { palette, style in
            let wax = palette.wax(track, style: style)
            let hot = (palette.appearance.isDark ? SaudadeRGBA.white : palette.deep).color
            MixerFrames(isPlaying: isPlaying) { now in
                Canvas { ctx, size in
                    let up = axis == .vertical, length = up ? size.height : size.width, across = up ? size.width : size.height
                    let count = max(6, Int(length / 13)), step = length / CGFloat(count)
                    let lit = levels.level(track, at: now) * Double(count)
                    for i in 0..<count {
                        let on = lit > Double(i) + 0.3, along = (CGFloat(i) + 0.5) * step, long = step - 4
                        let rect = up ? CGRect(x: 0.5, y: length - along - min(across, long) / 2, width: across - 1, height: min(across, long))
                            : CGRect(x: along - long / 2, y: 0.5, width: long, height: across - 1)
                        let bead = up ? Path(ellipseIn: rect) : Path(roundedRect: rect, cornerRadius: across / 2)
                        ctx.fill(bead, with: .color(!on ? palette.sunk.color : Double(i) >= Double(count) * 0.82 ? hot : wax.color))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Wave

/// The sound of a track as a rope of wax: what it plays now, or a calm wave when nothing does.
struct SoundWaveView: View {
    let track: TrackID
    let isAudible: Bool
    let isPlaying: Bool
    let levels: MixerLevels
    /// What the picture shows while nothing plays; nil: the instrument as recorded.
    var sound: SoundValues? = nil
    var thickness: CGFloat = 5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        MixerPaletteReader { palette, style in
            let wax = palette.wax(track, style: style)
            let color = isAudible ? wax : palette.picture.mixed(with: wax, 0.35)
            MixerFrames(isPlaying: isPlaying && !reduceMotion) { _ in
                Canvas { ctx, size in
                    let points = max(Int(size.width / 3), 12)
                    let live = reduceMotion || !isAudible ? nil : levels.wave(track, points: points)
                    let heights = live ?? (isPlaying && !reduceMotion ? [Double](repeating: 0, count: points)
                                                                      : MixerLevels.resting(track, sound: sound, points: points))
                    let left: CGFloat = 9, reach = size.height / 2 - thickness - 1, width = size.width - 2 * left
                    func rope(_ dy: CGFloat) -> Path {
                        let at = heights.enumerated().map { i, h -> CGPoint in
                            let along = Double(i) / Double(points - 1)
                            return CGPoint(x: left + width * along, y: size.height / 2 + dy - reach * h * min(1, sin(.pi * along) * 1.7))
                        }
                        // Through the middles, so the corners are round.
                        var p = Path()
                        p.move(to: at[0])
                        for i in 1..<at.count {
                            let a = at[i - 1], b = at[i]
                            p.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
                        }
                        p.addLine(to: at[at.count - 1])
                        return p
                    }
                    let line = StrokeStyle(lineWidth: thickness, lineCap: .round, lineJoin: .round)
                    ctx.stroke(rope(thickness * 0.28), with: .color(color.mixed(with: .black, 0.45).color), style: line)
                    ctx.stroke(rope(0), with: .color(color.color), style: line)
                }
            }
            .background(palette.picture.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .accessibilityHidden(true)
    }
}

/// A sound's wave as a small still picture, on the button that opens its page.
struct SoundPicture: View {
    let track: TrackID
    let sound: TrackSound?
    var lineWidth: CGFloat = 2

    var body: some View {
        MixerPaletteReader { palette, style in
            Canvas { ctx, size in
                let points = 30, heights = MixerLevels.resting(track, sound: sound?.values(for: track), points: points)
                let reach = size.height / 2 - lineWidth / 2, width = size.width - lineWidth
                var p = Path()
                for i in 0..<points {
                    let at = CGPoint(x: lineWidth / 2 + width * CGFloat(i) / CGFloat(points - 1), y: size.height / 2 - reach * heights[i])
                    if i == 0 { p.move(to: at) } else { p.addLine(to: at) }
                }
                ctx.stroke(p, with: .color(palette.wax(track, style: style).color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Pan

/// Left to right, with a tick in the middle that holds the ball when it comes near.
struct PanTrack: View {
    let title: String
    let track: TrackID
    @Binding var pan: Double
    let onGesture: (Bool) -> Void
    private let radius: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            let length = max(geo.size.width - 2 * radius - 4, 1)
            let x = radius + 2 + length * (pan + 1) / 2
            MixerPaletteReader { palette, style in
                let wax = palette.wax(track, style: style)
                Canvas { ctx, size in
                    let m = size.height / 2, middle = size.width / 2
                    ctx.fill(Path(roundedRect: CGRect(x: 1, y: m - 5, width: size.width - 2, height: 10), cornerRadius: 5), with: .color(palette.sunk.color))
                    if abs(x - middle) > 3 {
                        ctx.fill(Path(CGRect(x: min(x, middle), y: m - 5, width: abs(x - middle), height: 10)),
                                 with: .color(wax.mixed(with: palette.deep, 0.35).color))
                    }
                    ctx.fill(Path(roundedRect: CGRect(x: middle - 1, y: m - 12, width: 2, height: 24), cornerRadius: 1), with: .color(.sgInk2.opacity(0.6)))
                    let ball = CGRect(x: x - radius, y: m - radius, width: 2 * radius, height: 2 * radius)
                    ctx.fill(Path(ellipseIn: ball.offsetBy(dx: 0, dy: 2)), with: .color(wax.mixed(with: .black, 0.45).color))
                    ctx.fill(Path(ellipseIn: ball), with: .color(wax.color))
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 5, y: m - 7, width: 6, height: 4)), with: .color(.white.opacity(0.55)))
                }
            }
            .modifier(MixerControl(title: title, value: $pan, range: -1...1, axis: .horizontal, length: length,
                                   defaultValue: 0, snap: 0, format: Self.words, handle: x, handleSize: CGSize(width: 2 * radius, height: 2 * radius),
                                   onDragging: { _ in }, onGesture: onGesture))
        }
    }

    static func words(_ pan: Double) -> String {
        let percent = Int((abs(pan) * 100).rounded())
        if percent == 0 { return L("Centre") }
        return pan < 0 ? L("Left \(percent)") : L("Right \(percent)")
    }
}

// MARK: - Volume along a row

/// The iPhone's volume: a tube of wax with its name and value inside.
struct WaxVolumeSlider: View {
    let title: String
    let track: TrackID
    @Binding var volume: Double
    let isAudible: Bool
    let onGesture: (Bool) -> Void

    private func percent(_ v: Double) -> String { v.formatted(.percent.precision(.fractionLength(0))) }

    var body: some View {
        GeometryReader { geo in
            let length = max(geo.size.width - 20, 1), x = 10 + length * volume
            let tube = RoundedRectangle(cornerRadius: 12, style: .continuous)
            MixerPaletteReader { palette, style in
                let wax = palette.wax(track, style: style)
                let fill = isAudible ? wax : palette.sunk.mixed(with: wax, 0.3)
                ZStack(alignment: .leading) {
                    tube.fill(palette.sunk.color)
                    words.foregroundStyle(Color.sgInk)
                    ZStack(alignment: .leading) {
                        LinearGradient(colors: [fill.color, fill.mixed(with: palette.deep, isAudible ? 0.35 : 0).color],
                                       startPoint: .top, endPoint: .bottom)
                        words.foregroundStyle(isAudible ? SaudadeRGBA(hex: palette.appearance.isDark ? "#150D30" : "#FFFFFF").color : .sgInk)
                    }
                    .mask(alignment: .leading) { Rectangle().frame(width: x) }
                    Capsule().fill(.white).frame(width: 5, height: geo.size.height - 14)
                        .shadow(color: .black.opacity(0.35), radius: 1, y: 1)
                        .offset(x: x - 2.5)
                }
                .clipShape(tube)
            }
            .modifier(MixerControl(title: title, value: $volume, axis: .horizontal, length: length,
                                   defaultValue: Track(id: track, instrument: "").volume, format: percent,
                                   handle: x, handleSize: CGSize(width: 5, height: geo.size.height - 14), onDragging: { _ in }, onGesture: onGesture))
        }
    }

    private var words: some View {
        HStack {
            Text("Volume")
            Spacer(minLength: 4)
            Text(verbatim: percent(volume)).monospacedDigit()
        }
        .saudadeFont(.label)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 14)
    }
}
