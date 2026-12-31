import MetalKit
import SwiftUI

/// The clay character, drawn live: it eases from one mood into the next, and keeps the song's time.
/// Decorative, like the pictures it stands in for: hidden from VoiceOver, never takes a tap.
struct ClayCharacterView: View {
    /// `-lfb.metalCharacter 0` at launch shows the recorded pictures instead, as does a device that can't draw it.
    nonisolated static let isOn = UserDefaults.standard.object(forKey: "lfb.metalCharacter").map { "\($0)" != "0" } ?? true
        && MTLCreateSystemDefaultDevice() != nil
    /// What Metal draws is missing from pictures the app takes of itself: there it is a still one.
    private static let isPictured = CommandLine.arguments.contains("--screenshot") || ProcessInfo.processInfo.environment["SAUDADE_RENDER_DIR"] != nil

    /// Where the song is, in beats, and how loud it is, 0...1.
    struct Pulse { var beat: Double; var level: Double }

    let mood: ClayMood
    var shot = ClayCharacterRenderer.Shot.head
    var isMoving = true
    var showsNotes = true
    /// Asked in every frame; without it, it hears a slow song of its own.
    var pulse: (@MainActor () -> Pulse?)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if Self.isPictured {
                if let still = ClayCharacterRenderer.still(mood, shot: shot, height: 600, notes: showsNotes) {
                    Image(decorative: still, scale: 1).resizable().interpolation(.high)
                }
            } else {
                ClayCharacterPicture(mood: mood, shot: shot, isMoving: isMoving && !reduceMotion, showsNotes: showsNotes, pulse: pulse)
            }
        }
            .aspectRatio(shot.aspectRatio, contentMode: .fit)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct ClayCharacterPicture {
    let mood: ClayMood
    let shot: ClayCharacterRenderer.Shot
    let isMoving, showsNotes: Bool
    let pulse: (@MainActor () -> ClayCharacterView.Pulse?)?

    @MainActor func makeCoordinator() -> ClayCharacterPainter { ClayCharacterPainter() }

    @MainActor func make(_ painter: ClayCharacterPainter) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = ClayCharacterRenderer.pixel
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.autoResizeDrawable = false
        // What is behind it shows around it.
        #if os(macOS)
        view.layer?.isOpaque = false
        #else
        view.isOpaque = false
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        #endif
        (view.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.delegate = painter
        painter.view = view
        update(painter)
        return view
    }

    @MainActor func update(_ painter: ClayCharacterPainter) {
        painter.show(mood, shot, isMoving: isMoving, notes: showsNotes, pulse: pulse)
    }
}

#if os(macOS)
extension ClayCharacterPicture: NSViewRepresentable {
    func makeNSView(context: Context) -> MTKView { make(context.coordinator) }
    func updateNSView(_ view: MTKView, context: Context) { update(context.coordinator) }
}
#else
extension ClayCharacterPicture: UIViewRepresentable {
    func makeUIView(context: Context) -> MTKView { make(context.coordinator) }
    func updateUIView(_ view: MTKView, context: Context) { update(context.coordinator) }
}
#endif

/// Works out the pose of every frame and draws it.
@MainActor private final class ClayCharacterPainter: NSObject, MTKViewDelegate {
    weak var view: MTKView?
    private var renderer: ClayCharacterRenderer?
    private var mood: ClayMood?
    private var shot = ClayCharacterRenderer.Shot.head
    private var isMoving = false, showsNotes = true
    private var pulse: (@MainActor () -> ClayCharacterView.Pulse?)?

    private var pose = ClayPose()
    /// What it was doing when the mood changed, and how far it is from there: 1 is all the way.
    private var from = ClayPose(), way = 1.0
    private var notes = 0.0, level = 0.0, time = Double.random(in: 0..<60), beat = 0.0
    private var last: CFTimeInterval?
    /// The best this device has kept up with; the same steps as the Mixer's clay.
    private static var best = WaxQuality.forThisDevice
    private var quality = WaxQuality.full, pace = WaxPace()

    override init() {
        super.init()
        Task { [weak self] in
            let renderer = await ClayCharacterRenderer.shared()
            self?.renderer = renderer
            self?.wake()
        }
    }

    func show(_ new: ClayMood, _ shot: ClayCharacterRenderer.Shot, isMoving: Bool, notes: Bool, pulse: (@MainActor () -> ClayCharacterView.Pulse?)?) {
        if mood == nil { way = 1 } else if new != mood { from = pose; way = 0 }
        mood = new
        self.shot = shot
        self.isMoving = isMoving
        showsNotes = notes
        self.pulse = pulse
        wake()
    }

    /// Runs until a frame is on screen, and on while it moves.
    private func wake() {
        guard let view, renderer != nil else { return }
        choose()
        view.preferredFramesPerSecond = quality == .least || mood == .resting ? 20 : 30
        view.isPaused = false
    }

    /// Simpler while the device is hot, saves power or writes a song.
    private func choose() {
        let info = ProcessInfo.processInfo
        let wanted = WaxQuality.now(best: Self.best, isHot: [.serious, .critical].contains(info.thermalState),
                                    savesPower: info.isLowPowerModeEnabled, isWriting: mood == .writing)
        if wanted != quality { quality = wanted; pace = WaxPace() }
    }

    private func took(_ milliseconds: Double, _ drawn: WaxQuality) {
        guard drawn == quality else { return }
        if pace.isTooSlow(milliseconds, for: drawn) { Self.best = min(Self.best, drawn.next) }
        choose()
    }

    private func move(_ dt: Double) {
        guard let mood else { return }
        time += dt
        let heard = pulse?()
        beat = heard?.beat ?? beat + dt * 1.3
        level += ((heard?.level ?? 0.5) - level) * (1 - exp(-8 * dt))
        notes += ((showsNotes && mood != .resting ? 1 : 0) - notes) * (1 - exp(-5 * dt))
        way = min(way + dt / 0.55, 1)
        let eased = Float(way * way * (3 - 2 * way))
        pose = from.mixed(with: mood.pose(time: time, beat: beat, level: level), eased)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        #if os(macOS)
        // Behind another window nobody sees it.
        guard view.window?.occlusionState.contains(.visible) == true else { last = nil; return }
        let screen = view.window?.backingScaleFactor ?? 2
        #else
        let screen = min(view.traitCollection.displayScale, 2)
        #endif
        let now = CACurrentMediaTime()
        if isMoving {
            move(min(max(now - (last ?? now), 0), 0.1))
        } else if let mood {
            pose = mood.pose(time: 0, beat: 0)
            (way, notes) = (1, showsNotes && mood != .resting ? 1 : 0)
        }
        last = now
        guard let renderer, view.bounds.width > 1, view.bounds.height > 1 else { return }
        // Small ones are cheap, and need every pixel.
        let isSmall = view.bounds.width * view.bounds.height < 10_000
        let scale = isSmall ? screen : min(screen, quality == .full ? 2 : quality == .light ? 1.5 : 1)
        let pixels = CGSize(width: (view.bounds.width * scale).rounded(), height: (view.bounds.height * scale).rounded())
        if view.drawableSize != pixels { view.drawableSize = pixels }
        guard let drawable = view.currentDrawable, let buffer = renderer.queue.makeCommandBuffer() else { return }
        let size = SIMD2(Float(drawable.texture.width), Float(drawable.texture.height))
        renderer.draw(.init(pose, shot: shot, size: size, time: time, beat: beat, notes: Float(notes)), onto: drawable.texture, in: buffer)
        buffer.present(drawable)
        let quality = quality
        buffer.addCompletedHandler { [weak self] done in
            let took = (done.gpuEndTime - done.gpuStartTime) * 1000
            Task { @MainActor in self?.took(took, quality) }
        }
        buffer.commit()
        if !isMoving { view.isPaused = true; last = nil }
    }
}

#Preview("Moods") {
    @Previewable @State var mood = ClayMood.vibing
    VStack {
        ClayCharacterView(mood: mood, shot: mood == .djing ? .desk : .bust).frame(height: 420)
        Picker(selection: $mood) {
            ForEach(ClayMood.allCases, id: \.self) { Text(verbatim: "\($0)").tag($0) }
        } label: { Text(verbatim: "Mood") }
        .pickerStyle(.segmented)
    }
    .padding()
}
