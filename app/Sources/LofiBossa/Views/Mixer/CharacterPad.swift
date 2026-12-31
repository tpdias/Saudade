import SwiftUI

/// The Character pad: one body of clay between the ready-made sounds, which are small ones. Where it
/// is, is how the instrument sounds, and how it sounds is what it looks like (see `WaxBody`). A drag
/// takes it along, a press elsewhere calls it over, and near a ready-made sound it lands on it.
struct CharacterPad: View {
    @Bindable var model: ProjectViewModel
    let id: TrackID
    let levels: MixerLevels
    /// The blob leans to one side for a moment, to show it can move; the sound stays as it is.
    var isNudged = false
    /// 0 where it fills a column of the tray.
    var cornerRadius = SaudadeRadius.tile
    @State private var isDragging = false
    @State private var landings = 0
    /// From the finger to the middle of the blob, so taking hold of it doesn't move it.
    @State private var grip = CGSize.zero
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var place: TrackSound.Place { (model.shownSound(id) ?? TrackSound()).pad }
    private var sounds: [ReadyMadeSound] { ReadyMadeSound.all(for: id) }

    var body: some View {
        GeometryReader { geo in
            let field = Field(size: geo.size)
            let blob = field.point(place), lean: CGFloat = isNudged && !isDragging ? (blob.x > geo.size.width / 2 ? -34 : 34) : 0
            let values = model.shownSound(id)?.values(for: id)
            MixerPaletteReader { palette, style in
                let wax = palette.wax(id, style: style)
                WaxView(track: id, at: CGPoint(x: blob.x + lean, y: blob.y), radius: field.radius, sound: values ?? SoundValues(),
                        spots: sounds.map { WaxView.Spot(at: field.point($0.spot), radius: field.small, sound: $0.values) },
                        ground: palette.stage, wax: wax, deep: palette.shade(wax),
                        isPlaying: model.isSounding, isDragging: isDragging, landings: landings, isWriting: model.isGenerating, levels: levels)
                    // In a card of the same ground nothing else says where the pad ends.
                    .modifier(RingsSink(into: palette.stage.color, edge: cornerRadius > 0 ? 20 : 0))
                    .allowsHitTesting(false)
            }
            .overlay { names(in: field, blob: blob) }
            .overlay { directions }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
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
                Color.clear.frame(width: field.radius * 2.8, height: field.radius * 2.8)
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
                axis(L("From recorded to synth"), \.x)
                axis(ReadyMadeSound.getsBrighterUpward(id) ? L("From soft to bright") : L("Character, bottom to top"), \.y)
            }
        }
        .accessibilityIdentifier("character-pad")
    }

    private func move(to at: CGPoint, in field: Field) {
        let before = place
        model.movePad(to: field.place(CGPoint(x: at.x + grip.width, y: at.y + grip.height)), for: id)
        if place != before, sounds.contains(where: { $0.spot == place }) {
            landings += 1
            StageHaptics.landed()
        }
    }

    private func axis(_ title: String, _ along: WritableKeyPath<TrackSound.Place, Double>) -> some View {
        Slider(value: Binding(get: { place[keyPath: along] }, set: { new in
            var to = place
            to[keyPath: along] = new
            model.movePad(to: to, for: id)
        }), in: 0...1, step: 0.1) { Text(verbatim: title) }
            .accessibilityValue(model.soundDescription(id))
    }

    /// What lies each way, along the edges, where neither the blob nor a sound comes.
    private var directions: some View {
        ZStack {
            direction("Recorded").modifier(Sideways(clockwise: false)).frame(maxWidth: .infinity, alignment: .leading)
            direction("Synth").modifier(Sideways(clockwise: true)).frame(maxWidth: .infinity, alignment: .trailing)
            if ReadyMadeSound.getsBrighterUpward(id) {
                direction("Bright").frame(maxHeight: .infinity, alignment: .top)
                direction("Soft").frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .padding(5)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    private func direction(_ word: String) -> some View {
        Text(verbatim: localizedName(word)).saudadeFont(.caption).foregroundStyle(Color.sgInk2.opacity(0.75))
            .lineLimit(1).fixedSize().dynamicTypeSize(...DynamicTypeSize.large)
    }

    /// Each ready-made sound's name under its spot; the one the blob is on is covered by it.
    private func names(in field: Field, blob: CGPoint) -> some View {
        ForEach(sounds, id: \.name) { sound in
            let at = field.point(sound.spot), isCovered = hypot(at.x - blob.x, at.y + field.under - blob.y) < field.radius * 1.35
            Text(verbatim: sound.title).saudadeFont(.caption).foregroundStyle(Color.sgInk2)
                .lineLimit(1).fixedSize().dynamicTypeSize(...DynamicTypeSize.xLarge)
                .position(x: at.x, y: at.y + field.under)
                .opacity(isCovered ? 0 : 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Where the pad's places are on screen: inset, so the blob is whole even in a corner.
    struct Field: Equatable {
        let size: CGSize
        var radius: CGFloat { min(min(size.width, size.height) * 0.17, 64) }
        /// Of a ready-made sound.
        var small: CGFloat { radius * 0.27 }
        /// From its middle down to its name.
        var under: CGFloat { small * 1.35 + 9 }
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

/// Turned a quarter, and as wide as it then looks.
private struct Sideways: ViewModifier {
    let clockwise: Bool
    @State private var size = CGSize.zero
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .rotationEffect(.degrees(clockwise ? 90 : -90))
            .frame(width: size.height, height: size.width)
    }
}

/// Where the blob is, in words, under the pad.
struct PadDescription: View {
    let model: ProjectViewModel
    let id: TrackID
    var body: some View {
        Text(verbatim: model.soundDescription(id)).saudadeFont(.label).foregroundStyle(Color.sgInk)
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity)
            .contentTransition(.opacity)
            .accessibilityHidden(true)   // the pad says it
            .accessibilityIdentifier("pad-description")
    }
}

/// A press anywhere on the pad and wherever it goes. On iOS it is the pad's from the first touch:
/// the page around it doesn't scroll away under the finger.
struct PadPress: ViewModifier {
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
