import SwiftUI

/// The Character pad: one blob of wax between the ready-made sounds. Where it is, is how the
/// instrument sounds; its edge is the wave the instrument makes. A drag takes it along, a press
/// elsewhere calls it over, and near a ready-made sound it lands on it. Dark by day too.
struct CharacterPad: View {
    @Bindable var model: ProjectViewModel
    let id: TrackID
    let levels: MixerLevels
    @State private var isDragging = false
    /// From the finger to the middle of the blob, so taking hold of it doesn't move it.
    @State private var grip = CGSize.zero
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var place: TrackSound.Place { (model.shownSound(id) ?? TrackSound()).pad }
    private var sounds: [ReadyMadeSound] { ReadyMadeSound.all(for: id) }

    var body: some View {
        GeometryReader { geo in
            let field = Field(size: geo.size)
            let blob = field.point(place)
            let values = model.shownSound(id)?.values(for: id)
            MixerPaletteReader { palette, style in
                MixerFrames(isPlaying: model.isSounding && !reduceMotion) { now in
                    PadDrawing(x: place.x, y: place.y, track: id, spots: sounds.map(\.spot), palette: palette,
                               wax: palette.wax(id, style: style), field: field,
                               t: reduceMotion ? 0 : now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600),
                               level: reduceMotion ? 0 : levels.level(id, at: now),
                               wave: (reduceMotion ? nil : levels.wave(id, points: PadDrawing.points))
                                   ?? MixerLevels.resting(id, sound: values, points: PadDrawing.points),
                               isDragging: isDragging)
                        .animation(isDragging || reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.25), value: place)
                }
                .background(palette.picture.color)
            }
            .overlay { names(in: field, blob: blob) }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
            .modifier(PadPress { press, at in
                switch press {
                case .began:
                    let far = hypot(at.x - blob.x, at.y - blob.y) > field.radius * 1.3
                    grip = far ? .zero : CGSize(width: blob.x - at.x, height: blob.y - at.y)
                    isDragging = !far
                    model.beginMixGesture()
                    focused = true
                    if far { move(to: at, in: field) }
                case .moved:
                    isDragging = true
                    move(to: at, in: field)
                case .ended:
                    isDragging = false
                    model.endMixGesture()
                }
            })
            #if os(macOS)
            .overlay {
                Color.clear.frame(width: field.radius * 2.5, height: field.radius * 2.5)
                    .saudadeFocusRing(focused, in: Circle(), onStage: true)
                    .position(blob)
                    .animation(isDragging || reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.25), value: place)
                    .allowsHitTesting(false)
            }
            .focusable(interactions: .edit)
            .focused($focused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat]) { press in
                guard press.modifiers.isDisjoint(with: [.command, .option, .control]) else { return .ignored }
                // Longer than the reach of a ready-made sound, or a step could never leave one.
                let step = press.modifiers.contains(.shift) ? 0.12 : 0.04
                var to = place
                switch press.key {
                case .leftArrow: to.x -= step
                case .rightArrow: to.x += step
                case .upArrow: to.y += step
                default: to.y -= step
                }
                model.movePad(to: to, for: id)
                return .handled
            }
            #endif
        }
        .help("Drag the blob, or click where it should go; the arrow keys move it too")
        .accessibilityRepresentation {
            VStack {
                axis(L("Character, left to right"), \.x)
                axis(L("Character, bottom to top"), \.y)
            }
        }
        .accessibilityIdentifier("character-pad")
        // A lamp glows best in the dark: by day the wax colors would be inks.
        .environment(\.colorScheme, .dark)
    }

    private func move(to at: CGPoint, in field: Field) {
        model.movePad(to: field.place(CGPoint(x: at.x + grip.width, y: at.y + grip.height)), for: id)
    }

    private func axis(_ title: String, _ along: WritableKeyPath<TrackSound.Place, Double>) -> some View {
        Slider(value: Binding(get: { place[keyPath: along] }, set: { new in
            var to = place
            to[keyPath: along] = new
            model.movePad(to: to, for: id)
        }), in: 0...1, step: 0.1) { Text(verbatim: title) }
            .accessibilityValue(model.soundName(id))
    }

    /// Each ready-made sound's name under its spot; the one the blob is on is covered by it.
    private func names(in field: Field, blob: CGPoint) -> some View {
        ForEach(sounds, id: \.name) { sound in
            let at = field.point(sound.spot), isCovered = hypot(at.x - blob.x, at.y + 16 - blob.y) < field.radius * 1.25
            Text(verbatim: localizedName(sound.name)).saudadeFont(.caption).foregroundStyle(Color.sgInk2)
                .lineLimit(1).fixedSize().dynamicTypeSize(...DynamicTypeSize.xLarge)
                .position(x: at.x, y: at.y + 16)
                .opacity(isCovered ? 0 : 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Where the pad's places are on screen: inset, so the blob is whole even in a corner.
    struct Field: Equatable {
        let size: CGSize
        var radius: CGFloat { min(min(size.width, size.height) * 0.17, 64) }
        private var inset: CGSize { CGSize(width: radius * 1.45, height: radius * 1.45) }
        private var room: CGSize { CGSize(width: max(size.width - 2 * inset.width, 1), height: max(size.height - 2 * inset.height, 1)) }
        func point(_ place: TrackSound.Place) -> CGPoint {
            CGPoint(x: inset.width + place.x * room.width, y: inset.height + (1 - place.y) * room.height)
        }
        func place(_ point: CGPoint) -> TrackSound.Place {
            TrackSound.Place(x: Double((point.x - inset.width) / room.width), y: Double(1 - (point.y - inset.height) / room.height))
        }
    }
}

/// The picture on the pad. Animatable, so the blob flows to a sound that was picked.
private struct PadDrawing: View, Animatable {
    var x: Double
    var y: Double
    let track: TrackID
    let spots: [TrackSound.Place]
    let palette: MixerPalette
    let wax: SaudadeRGBA
    let field: CharacterPad.Field
    let t: Double
    let level: Double
    let wave: [Double]
    let isDragging: Bool

    static let points = 48

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(x, y) }
        set { x = newValue.first; y = newValue.second }
    }

    var body: some View {
        Canvas { ctx, size in
            let at = field.point(TrackSound.Place(x: x, y: y)), r = field.radius * (1 + 0.1 * level + (isDragging ? 0.06 : 0))
            // The ready-made sounds, to aim for.
            for spot in spots {
                let p = field.point(spot)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(palette.sunk.mixed(with: wax, 0.35).color))
            }
            // The wave runs across the pad at the blob's height, and its light around it.
            let line = Self.curve(wave.indices.map { i in
                CGPoint(x: size.width * Double(i) / Double(wave.count - 1), y: at.y - wave[i] * size.height * (0.05 + 0.08 * level))
            })
            ctx.stroke(line, with: .color(wax.color.opacity(0.35)), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .radialGradient(Gradient(colors: [wax.color.opacity(0.28 + 0.25 * level), wax.color.opacity(0)]),
                                           center: at, startRadius: r * 0.5, endRadius: r * 2.4))
            let body = blob(at: at, r: r), dark = wax.mixed(with: .black, 0.4).color
            ctx.fill(body.offsetBy(dx: 0, dy: r * 0.08), with: .color(dark))
            ctx.fill(body, with: .linearGradient(Gradient(stops: [.init(color: wax.mixed(with: .white, 0.65).color, location: 0),
                                                                  .init(color: wax.color, location: 0.35),
                                                                  .init(color: wax.mixed(with: palette.deep, 0.3).color, location: 1)]),
                                                 startPoint: CGPoint(x: at.x, y: at.y - r), endPoint: CGPoint(x: at.x, y: at.y + r)))
            ctx.translateBy(x: at.x - r * 0.36, y: at.y - r * 0.52)
            ctx.rotate(by: .degrees(-28))
            ctx.fill(Path(ellipseIn: CGRect(x: -r * 0.22, y: -r * 0.1, width: r * 0.44, height: r * 0.2)), with: .color(.white.opacity(0.75)))
        }
    }

    /// A drop whose edge is the wave, softened: there and back again, so it closes without a seam.
    private func blob(at c: CGPoint, r: CGFloat) -> Path {
        let reach = 4, last = wave.count - 1
        func softened(_ w: [Double]) -> [Double] {
            w.indices.map { i in
                let near = w[max(i - reach, 0)...min(i + reach, last)]
                return near.reduce(0, +) / Double(near.count)
            }
        }
        let soft = softened(softened(wave))
        let steps = 120
        let edge = (0..<steps).map { i -> CGPoint in
            let along = Double(i) / Double(steps), there = (1 - abs(2 * along - 1)) * Double(last)
            let k = min(Int(there), last - 1), w = soft[k] + (soft[k + 1] - soft[k]) * (there - Double(k))
            let a = along * 2 * .pi
            let q = r * (1 + 0.16 * w + 0.035 * sin(a * 2 + t * 1.7))
            return CGPoint(x: c.x + cos(a + t * 0.35) * q, y: c.y + sin(a + t * 0.35) * q)
        }
        return Self.curve(edge, isClosed: true)
    }

    /// Bends from the middle of one stretch to the middle of the next, so nothing has a corner.
    private static func curve(_ points: [CGPoint], isClosed: Bool = false) -> Path {
        func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        var p = Path()
        guard let first = points.first, let last = points.last, points.count > 2 else { return p }
        p.move(to: isClosed ? middle(last, first) : first)
        for i in points.indices.dropLast() { p.addQuadCurve(to: middle(points[i], points[i + 1]), control: points[i]) }
        if isClosed { p.addQuadCurve(to: middle(last, first), control: last); p.closeSubpath() } else { p.addLine(to: last) }
        return p
    }
}

/// A press anywhere on the pad and wherever it goes. On iOS it is the pad's from the first touch:
/// the page around it doesn't scroll away under the finger.
private struct PadPress: ViewModifier {
    enum Phase { case began, moved, ended }
    let onPress: (Phase, CGPoint) -> Void
    @State private var isPressed = false
    @Environment(\.isEnabled) private var isEnabled

    init(_ onPress: @escaping (Phase, CGPoint) -> Void) { self.onPress = onPress }

    func body(content: Content) -> some View {
        #if os(iOS)
        content.gesture(PadTouch(isEnabled: isEnabled, onPress: onPress))
        #else
        content.gesture(DragGesture(minimumDistance: 0)
            .onChanged { g in
                if !isPressed { isPressed = true; onPress(.began, g.startLocation) }
                if g.translation != .zero { onPress(.moved, g.location) }
            }
            .onEnded { g in isPressed = false; onPress(.ended, g.location) }, isEnabled: isEnabled)
        #endif
    }
}

#if os(iOS)
private struct PadTouch: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let onPress: (PadPress.Phase, CGPoint) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = 0
        press.allowableMovement = .greatestFiniteMagnitude
        return press
    }
    func updateUIGestureRecognizer(_ press: UILongPressGestureRecognizer, context: Context) { press.isEnabled = isEnabled }
    func handleUIGestureRecognizerAction(_ press: UILongPressGestureRecognizer, context: Context) {
        let at = context.converter.localLocation
        switch press.state {
        case .began: onPress(.began, at)
        case .changed: onPress(.moved, at)
        case .ended, .cancelled, .failed: onPress(.ended, at)
        default: break
        }
    }
}
#endif
