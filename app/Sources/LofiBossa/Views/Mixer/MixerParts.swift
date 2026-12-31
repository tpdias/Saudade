import SwiftUI

// What the Mixer is drawn with on every device: thin rails for volume and pan, levels made of note
// bars, and the clay straight on its ground, so it looks like the rest of the song's screen. They follow the window's appearance, as the stage does; the iPhone's rows force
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

/// The Mixer's grounds and the depth of its clay, in one style and appearance.
struct MixerPalette: Equatable {
    /// The tray under the song, the same where a channel is selected, the sunk ground of a rail, and
    /// the stage itself, as behind the notes.
    let tray, selected, sunk, stage: SaudadeRGBA
    /// What a clay colour deepens towards.
    let deep: SaudadeRGBA
    let appearance: SaudadeAppearance

    init(_ style: SaudadeStyle, scheme: ColorScheme, contrast: ColorSchemeContrast) {
        appearance = SaudadeAppearance(isDark: scheme == .dark, increasedContrast: contrast == .increased)
        let night = appearance.isDark, lofi = style == .lofi
        func pick(_ lofiNight: String, _ bossaNight: String, _ lofiDay: String, _ bossaDay: String) -> SaudadeRGBA {
            SaudadeRGBA(hex: night ? (lofi ? lofiNight : bossaNight) : (lofi ? lofiDay : bossaDay))
        }
        tray = pick("#1D1836", "#0F3034", "#FFFFFF", "#FFFDF6")
        let wash = style.token(.wash).value.resolved(in: appearance)
        selected = tray.mixed(with: wash, wash.alpha)
        sunk = pick("#2D2650", "#17434A", "#DCD5F2", "#E9DEBF")
        stage = style.groundValue.resolved(in: appearance)
        deep = pick("#4A2BC0", "#0E6F62", "#2A1580", "#0A4A42")
    }

    /// The shade of a clay colour in its own hue, as thick clay has.
    func shade(_ wax: SaudadeRGBA) -> SaudadeRGBA {
        let grey = (wax.red + wax.green + wax.blue) / 3
        func richer(_ c: Double) -> Double { min(max(grey + (c - grey) * 2.4, 0), 1) * 0.55 }
        var c = wax
        (c.red, c.green, c.blue) = (richer(wax.red), richer(wax.green), richer(wax.blue))
        return c.mixed(with: deep, 0.1)
    }

    /// A track's clay; nil: the song's.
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

/// The card behind a row on the iPhone and the Duo, as behind a track there.
struct MixerCard: ViewModifier {
    var isSelected = false
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        MixerPaletteReader { palette, style in
            let shape = RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous)
            content
                .background(palette.stage.color, in: shape)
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
    private struct Asked: Hashable { let track: TrackID; let points: Int }
    private var waves: [Asked: (heights: [Double], at: TimeInterval)] = [:]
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
    /// dies away; nil when nothing plays.
    func wave(_ id: TrackID, points: Int) -> [Double]? {
        let asked = Asked(track: id, points: points), time = ProcessInfo.processInfo.systemUptime, last = waves[asked]
        guard model.isSounding else { waves[asked] = nil; return nil }
        // Another view asked for it in this frame.
        if let last, time - last.at < 0.012 { return last.heights }
        guard let samples = model.audio.wave(of: id, count: 2048) else { waves[asked] = nil; return nil }
        let now = Self.picture(of: samples, points: points) ?? last?.heights.map { $0 * 0.93 } ?? [Double](repeating: 0, count: points)
        waves[asked] = (now, time)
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

// MARK: - Rail

/// A thin rail with a white handle, up a channel or along a row, like the app's other sliders. The
/// colour runs from `origin` to the handle; where that is inside the rail, a tick marks it.
private struct MixerRail: View {
    let title: String
    let track: TrackID
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var origin = 0.0
    let axis: Axis
    let defaultValue: Double
    var snap: Double? = nil
    var isAudible = true
    let format: (Double) -> String
    let onGesture: (Bool) -> Void
    private var thumb: CGFloat { SaudadePlatform.current.isTouch ? 24 : 16 }
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { geo in
            let isUp = axis == .vertical, middle = isUp ? geo.size.width / 2 : geo.size.height / 2
            let length = max((isUp ? geo.size.height : geo.size.width) - thumb, 1)
            let at = place(value, length), from = place(origin, length)
            MixerPaletteReader { palette, style in
                let wax = palette.wax(track, style: style)
                ZStack {
                    Canvas { ctx, size in
                        func bar(_ a: CGFloat, _ b: CGFloat, _ thick: CGFloat = 4) -> Path {
                            let start = min(a, b), long = abs(b - a)
                            return Path(roundedRect: isUp ? CGRect(x: middle - thick / 2, y: start, width: thick, height: long)
                                            : CGRect(x: start, y: middle - thick / 2, width: long, height: thick), cornerRadius: 2)
                        }
                        ctx.fill(bar(thumb / 2 - 2, thumb / 2 + length + 2), with: .color(palette.sunk.color))
                        ctx.fill(bar(from, at), with: .color(isAudible ? wax.color : palette.sunk.mixed(with: wax, 0.4).color))
                        if origin > range.lowerBound { ctx.fill(bar(from - 0.5, from + 0.5, 12), with: .color(.sgInk2)) }
                    }
                    Circle().fill(.white)
                        .overlay(Circle().strokeBorder(contrast == .increased ? Color.controlStroke : .black.opacity(0.12),
                                                       lineWidth: contrast == .increased ? 1.5 : 0.5))
                        .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
                        .frame(width: thumb, height: thumb)
                        .position(x: isUp ? middle : at, y: isUp ? at : middle)
                }
            }
            .modifier(MixerControl(title: title, value: $value, range: range, axis: axis, length: length, defaultValue: defaultValue,
                                   snap: snap, format: format, handle: at, handleSize: CGSize(width: thumb, height: thumb), onGesture: onGesture))
        }
    }

    private func place(_ v: Double, _ length: CGFloat) -> CGFloat {
        let along = CGFloat((v - range.lowerBound) / (range.upperBound - range.lowerBound))
        return thumb / 2 + length * (axis == .vertical ? 1 - along : along)
    }
}

/// A track's volume. Muted, its colour is dull.
struct VolumeRail: View {
    let title: String
    let track: TrackID
    @Binding var volume: Double
    let axis: Axis
    let isAudible: Bool
    let onGesture: (Bool) -> Void

    var body: some View {
        MixerRail(title: title, track: track, value: $volume, axis: axis, defaultValue: Track(id: track, instrument: "").volume,
                  isAudible: isAudible, format: { $0.formatted(.percent.precision(.fractionLength(0))) }, onGesture: onGesture)
    }
}

/// Left to right, with a tick in the middle that holds the handle when it comes near.
struct PanTrack: View {
    let title: String
    let track: TrackID
    @Binding var pan: Double
    let onGesture: (Bool) -> Void

    var body: some View {
        MixerRail(title: title, track: track, value: $pan, range: -1...1, axis: .horizontal, defaultValue: 0, snap: 0,
                  format: Self.words, onGesture: onGesture)
    }

    static func words(_ pan: Double) -> String {
        let percent = Int((abs(pan) * 100).rounded())
        if percent == 0 { return L("Centre") }
        return pan < 0 ? L("Left \(percent)") : L("Right \(percent)")
    }
}

// MARK: - Meter

/// The level as note bars, stacked up a channel or in a line along a row. The last ones turn white
/// by night and dark by day.
struct LevelLadder: View {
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
                    // As thick as a note and as far apart as in a chord; in a line, short notes.
                    let up = axis == .vertical, length = up ? size.height : size.width, across = up ? size.width : size.height
                    let count = max(6, Int(length / (up ? 10 : 14))), step = length / CGFloat(count), thick = up ? SaudadeSize.note : step - 4
                    let lit = levels.level(track, at: now) * Double(count)
                    for i in 0..<count {
                        let on = lit > Double(i) + 0.3, along = (CGFloat(i) + 0.5) * step
                        let rect = up ? CGRect(x: 0, y: length - along - thick / 2, width: across, height: thick)
                            : CGRect(x: along - thick / 2, y: 0, width: thick, height: across)
                        let bar = Path(roundedRect: rect, cornerRadius: SaudadeRadius.note)
                        ctx.fill(bar, with: .color(!on ? .sgInk.opacity(0.1) : Double(i) >= Double(count) * 0.82 ? hot : wax.color))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Wave

/// What a track's sound looks like (see `WaxBody`), straight on the ground of its channel: it lives
/// with the music.
struct TrackBody: View {
    let model: ProjectViewModel
    let id: TrackID
    let isAudible: Bool
    let levels: MixerLevels
    /// nil: as large as there is room for.
    var radius: CGFloat?
    /// What it lies on.
    var ground: KeyPath<MixerPalette, SaudadeRGBA> = \.stage
    /// Kept free at either side, for the arrows.
    var sides: CGFloat = 0

    var body: some View {
        MixerPaletteReader { palette, style in
            let wax = palette.wax(id, style: style)
            GeometryReader { geo in
                let radius = radius ?? max(min(geo.size.width * 0.3, geo.size.height * 0.3, (geo.size.width / 2 - sides) * 0.85), 12)
                WaxView(track: id, at: CGPoint(x: geo.size.width / 2, y: geo.size.height / 2), radius: radius,
                        sound: model.shownSound(id)?.values(for: id) ?? SoundValues(),
                        ground: palette[keyPath: ground], wax: wax, deep: palette.shade(wax), isPlaying: model.isPlaying, isAudible: isAudible,
                        isSmall: true, isWriting: model.isGenerating, rings: 0.4, levels: levels)
                    .modifier(RingsSink(into: palette[keyPath: ground].color, edge: min(geo.size.width * 0.2, 28)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The waves that go out from the clay sink into its ground before they reach the edge.
struct RingsSink: ViewModifier {
    let ground: Color
    let edge: CGFloat
    init(into ground: Color, edge: CGFloat) {
        self.ground = ground
        self.edge = edge
    }
    func body(content: Content) -> some View {
        content.overlay {
            let clear = ground.opacity(0)
            HStack(spacing: 0) {
                LinearGradient(colors: [ground, clear], startPoint: .leading, endPoint: .trailing).frame(width: edge)
                Spacer(minLength: 0)
                LinearGradient(colors: [clear, ground], startPoint: .leading, endPoint: .trailing).frame(width: edge)
            }
            VStack(spacing: 0) {
                LinearGradient(colors: [ground, clear], startPoint: .top, endPoint: .bottom).frame(height: edge)
                Spacer(minLength: 0)
                LinearGradient(colors: [clear, ground], startPoint: .top, endPoint: .bottom).frame(height: edge)
            }
        }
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
