import MetalKit
import SwiftUI

/// Wax on its ground: one body that lives with the sound of a track and, on the Character pad, the
/// ready-made sounds around it as small ones. Only a picture: it takes no touches.
struct WaxView {
    let track: TrackID
    /// Middle of the body and its radius, in points of this view.
    let at: CGPoint
    let radius: CGFloat
    let sound: SoundValues
    var spots: [Spot] = []
    let ground, wax, deep: SaudadeRGBA
    let isPlaying: Bool
    var isAudible = true
    var isDragging = false
    /// One of many on the page: never the heaviest version.
    var isSmall = false
    /// A song is being written, which needs the device more.
    var isWriting = false
    /// How clearly the waves show that go out around it.
    var rings = 0.5
    let levels: MixerLevels
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(NoteEffectsMode.storageKey) private var effectsSetting = NoteEffectsMode.full.rawValue
    var effects: NoteEffectsMode { NoteEffectsMode(rawValue: effectsSetting) ?? .full }

    struct Spot: Equatable {
        let at: CGPoint
        let radius: CGFloat
        let sound: SoundValues
    }

    @MainActor func makeCoordinator() -> WaxPainter { WaxPainter(self) }

    @MainActor private func make(_ painter: WaxPainter) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = WaxRenderer.pixel
        view.depthStencilPixelFormat = WaxRenderer.depthPixel
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        (view.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.delegate = painter
        painter.view = view
        view.autoResizeDrawable = false   // the quality says how many pixels
        update(view, painter)
        return view
    }

    @MainActor private func update(_ view: MTKView, _ painter: WaxPainter) {
        view.clearColor = MTLClearColor(red: ground.red, green: ground.green, blue: ground.blue, alpha: 1)
        painter.show(self, isStill: reduceMotion)
    }
}

#if os(macOS)
extension WaxView: NSViewRepresentable {
    func makeNSView(context: Context) -> MTKView { make(context.coordinator) }
    func updateNSView(_ view: MTKView, context: Context) { update(view, context.coordinator) }
}
#else
extension WaxView: UIViewRepresentable {
    func makeUIView(context: Context) -> MTKView {
        let view = make(context.coordinator)
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: MTKView, context: Context) { update(view, context.coordinator) }
}
#endif

/// Moves the wax from what it was to what it should be, frame by frame, and draws it.
@MainActor final class WaxPainter: NSObject, MTKViewDelegate {
    weak var view: MTKView?
    private var wax: WaxView
    private var isStill = false
    private var effects = NoteEffectsMode.full
    private var renderer: WaxRenderer?
    /// The best this device has kept up with.
    private static var best = WaxQuality.forThisDevice
    private var quality: WaxQuality?
    private var pace = WaxPace()

    private var body: WaxBody
    private var middle: SIMD2<Double>
    private var speed = SIMD2<Double>.zero
    private var level = 0.0, average = 0.0, grown = 0.0
    private var turn = 0.0, time = Double.random(in: 0..<60)
    private var last: CFTimeInterval?
    /// The waves that went out, the newest first, and how far they are on their way to the next ring.
    private var waves: [[Double]]
    private var onTheWay = 0.0

    init(_ wax: WaxView) {
        self.wax = wax
        body = WaxBody(wax.sound)
        middle = SIMD2(Double(wax.at.x), Double(wax.at.y))
        waves = Array(repeating: MixerLevels.resting(wax.track, sound: wax.sound, points: WaxRenderer.wavePoints), count: WaxRenderer.rings)
        super.init()
        for name in [ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(conditionsChanged), name: name, object: nil)
        }
    }

    @objc nonisolated private func conditionsChanged() { Task { @MainActor in self.wake() } }

    /// Takes the version of the wax that suits the device as it is now.
    private func choose() {
        let info = ProcessInfo.processInfo
        let wanted = WaxQuality.now(best: wax.isSmall ? min(Self.best, .light) : Self.best, effects: effects,
                                    isHot: [.serious, .critical].contains(info.thermalState), savesPower: info.isLowPowerModeEnabled, isWriting: wax.isWriting)
        guard wanted != quality else { return }
        quality = wanted
        pace = WaxPace()
        Task { [weak self] in
            let new = await WaxRenderer.shared(wanted)
            guard let self, self.quality == wanted else { return }
            self.renderer = new
            if let new { self.view?.sampleCount = new.samples }
            self.wake()
        }
    }

    func show(_ new: WaxView, isStill: Bool) {
        // Another instrument, or the page got another size: there at once.
        if new.track != wax.track || new.radius != wax.radius { middle = SIMD2(Double(new.at.x), Double(new.at.y)); speed = .zero; body = WaxBody(new.sound) }
        wax = new
        self.isStill = isStill
        effects = new.effects
        wake()
    }

    private func wake() {
        choose()
        guard let view, let renderer else { return }
        // At rest the simplest one only finishes what it began.
        let runs = !isStill && (renderer.quality.movesAtRest || wax.isPlaying || wax.isDragging || !isSettled)
        // The small ones of a page of many breathe slowly while nothing plays.
        let frames = wax.isSmall && !wax.isPlaying ? min(15, renderer.quality.framesPerSecond) : renderer.quality.framesPerSecond
        if view.preferredFramesPerSecond != frames { view.preferredFramesPerSecond = frames }
        view.enableSetNeedsDisplay = !runs
        view.isPaused = !runs
        if !runs {
            #if os(macOS)
            view.needsDisplay = true
            #else
            view.setNeedsDisplay()
            #endif
        }
    }

    private var isSettled: Bool {
        simd_length(speed) < 2 && simd_distance(middle, SIMD2(Double(wax.at.x), Double(wax.at.y))) < 0.5 && body.isNear(WaxBody(wax.sound)) && level < 0.02
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    /// A step of `dt` seconds.
    private func move(_ dt: Double) {
        time += dt
        let now = Date(), aim = SIMD2(Double(wax.at.x), Double(wax.at.y)), wanted = WaxBody(wax.sound)
        let live = wax.isPlaying && wax.isAudible ? wax.levels.wave(wax.track, points: WaxRenderer.wavePoints) : nil
        let resting = MixerLevels.resting(wax.track, sound: wax.sound, points: WaxRenderer.wavePoints)
        body = body.mixed(with: wanted, Float(1 - exp(-9 * dt)))
        // Slow starts and long tails swell and sink; the rest jumps with every note.
        let heard = wax.isPlaying && wax.isAudible ? wax.levels.level(wax.track, at: now) : 0
        let calm = Double(body.calm), quick = heard > level ? 26 - 20 * calm : 9 - 6 * calm
        level += (heard - level) * (1 - exp(-quick * dt))
        average += (level - average) * (1 - exp(-2.5 * dt))
        grown += ((wax.isDragging ? 1 : 0) - grown) * (1 - exp(-14 * dt))
        turn += dt * (0.10 + 0.30 * level)
        // A spring to where it should be, stiffer in the hand; in small steps, so it can't run away.
        let stiff = wax.isDragging ? 34.0 : 15.0, damp = wax.isDragging ? 0.9 : 0.62
        for _ in 0..<4 {
            let pull = (aim - middle) * (stiff * stiff), drag = speed * (2 * damp * stiff)
            speed += (pull - drag) * (dt / 4)
            middle += speed * (dt / 4)
        }
        // The wave it wears, and the ones it sends out.
        let target = live ?? resting
        for i in target.indices { waves[0][i] += (target[i] - waves[0][i]) * (1 - exp(-20 * dt)) }
        onTheWay += dt * (live == nil ? 0.28 : 2.4)
        if onTheWay >= 1 {
            onTheWay = 0
            waves.insert(waves[0], at: 0)
            waves.removeLast()
        }
    }

    /// Everything where it should be, without a move.
    private func settle() {
        middle = SIMD2(Double(wax.at.x), Double(wax.at.y))
        speed = .zero
        body = WaxBody(wax.sound)
        (level, average, grown, turn, time, onTheWay) = (0, 0, 0, 0, 0, 0)
        waves = Array(repeating: MixerLevels.resting(wax.track, sound: wax.sound, points: WaxRenderer.wavePoints), count: WaxRenderer.rings)
    }

    func draw(in view: MTKView) {
        #if os(macOS)
        // Behind another window nobody sees it. A single still picture is drawn all the same: nothing asks again.
        guard view.isPaused || view.window?.occlusionState.contains(.visible) == true else { return }
        #endif
        let now = CACurrentMediaTime()
        if isStill { settle() } else { move(min(max(now - (last ?? now), 0), 0.1)) }
        last = now
        guard let renderer, view.sampleCount == renderer.samples, view.bounds.width > 1 else { return }
        #if os(macOS)
        let screen = view.window?.backingScaleFactor ?? 2
        #else
        let screen = view.traitCollection.displayScale
        #endif
        let scale = min(screen, renderer.quality.scale) * effects.resolution
        let pixels = CGSize(width: (view.bounds.width * scale).rounded(), height: (view.bounds.height * scale).rounded())
        if view.drawableSize != pixels { view.drawableSize = pixels }
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let buffer = renderer.queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let size = view.bounds.size, r = wax.radius
        let color = wax.isAudible ? wax.wax : wax.ground.mixed(with: wax.wax, 0.45)
        var scene = WaxRenderer.Scene()
        scene.size = SIMD4(Float(size.width), Float(size.height), Float(view.drawableSize.width / size.width), Float(onTheWay))
        scene.ground = Self.vector(wax.ground)
        scene.middle = SIMD4(Float(middle.x), Float(middle.y), Float(r), effects == .off ? 0 : Float(wax.rings))
        scene.ink = Self.vector(color)

        var all: [WaxRenderer.Body] = wax.spots.compactMap { spot in
            // The big one swallows a small one it comes over.
            let far = simd_distance(middle, SIMD2(Double(spot.at.x), Double(spot.at.y))) / Double(r), left = min(max((far - 0.85) / 0.55, 0), 1)
            guard left > 0.02 else { return nil }
            var small = Self.drawn(WaxBody(spot.sound), wave: MixerLevels.resting(wax.track, sound: spot.sound, points: WaxRenderer.wavePoints), time: time)
            small.place = SIMD4(Float(spot.at.x), Float(spot.at.y), Float(spot.radius), Float(time))
            small.life = SIMD4(0, 1, 0.75, Float(left * left * (3 - 2 * left)))
            small.pull.z = Float(time * 0.1)
            return small
        }
        let trembling = Double(body.tremble) * (0.35 + level) * sin(2 * .pi * Double(body.trembleRate) * time)
        let kick = Double(body.punch) * 0.5 * max(level - average, 0)
        var big = Self.drawn(body, wave: waves[0], time: time)
        big.place = SIMD4(Float(middle.x), Float(middle.y), Float(r), Float(time))
        big.life = SIMD4(Float(level), 1, 1, Float(1 + 0.09 * level + 0.05 * trembling + kick + 0.05 * grown))
        big.pull = SIMD4(Float(speed.x / 1100), Float(-speed.y / 1100), Float(turn), 0)
        all.append(big)
        for i in all.indices { all[i].wax = Self.vector(color); all[i].deep = Self.vector(wax.isAudible ? wax.deep : color.mixed(with: wax.ground, 0.5)) }
        renderer.draw(scene, rings: waves.flatMap { $0.map(Float.init) }, bodies: all, with: encoder)
        encoder.endEncoding()
        buffer.present(drawable)
        let quality = renderer.quality
        buffer.addCompletedHandler { [weak self] done in
            let took = (done.gpuEndTime - done.gpuStartTime) * 1000
            Task { @MainActor in self?.took(took, quality) }
        }
        buffer.commit()
        if !isStill, !quality.movesAtRest, !wax.isPlaying, !wax.isDragging, isSettled { wake() }
    }

    private func took(_ milliseconds: Double, _ drawn: WaxQuality) {
        guard drawn == quality, pace.isTooSlow(milliseconds, for: drawn) else { return }
        Self.best = min(Self.best, drawn.next)
        choose()
    }

    private static func drawn(_ body: WaxBody, wave: [Double], time: Double) -> WaxRenderer.Body {
        var drawn = WaxRenderer.Body()
        drawn.skin = SIMD4(body.spikes, body.point, body.grain, body.folds)
        drawn.form = SIMD4(body.sag, body.width, body.shimmer, body.dullness)
        drawn.setWave(wave)
        return drawn
    }
    private static func vector(_ c: SaudadeRGBA) -> SIMD4<Float> { SIMD4(Float(c.red), Float(c.green), Float(c.blue), 1) }
}
