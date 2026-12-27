import AVFoundation

/// The tutorial's first sound: the chosen place (rain, the sea, a fire) and vinyl crackle, from the
/// first choice until the song plays over it. Made on the spot like the songs' own (`BackgroundNoise`,
/// `VinylNoise`), with an engine of its own, as there is no song yet.
///
/// It is only atmosphere: if the audio can't start, the tutorial goes on in silence.
@MainActor
final class OpeningSound {
    static let vinylLevel: Float = 0.5
    /// Seconds to come in, and to go once the song plays.
    static let fadeIn = 1.5, fadeOut = 2.5

    /// Asked for and not yet told to stop.
    private(set) var isOn = false
    private var engine: AVAudioEngine?
    private let place = BackgroundNoise(), crackle = VinylNoise()
    private var fade: Task<Void, Never>?

    /// How the place sounds just now, for its picture.
    var motion: (strength: Double, event: Double) { engine == nil ? (0, 0) : place.motion }

    /// What is heard behind the crackle.
    var ambience: Ambience { place.ambience }

    /// Fades in, or changes to another place.
    func play(_ background: BackgroundSound, vinyl: Float) {
        place.ambience = background.ambience
        place.level = Float(background.level)
        crackle.level = vinyl
        guard !isOn else { return }
        isOn = true
        fade?.cancel()
        if engine == nil { engine = makeEngine() }
        guard let engine else { return }
        ramp(engine.mainMixerNode, to: 1, over: Self.fadeIn)
    }

    /// Fades it out, then lets the engine go.
    func stop() {
        guard isOn else { return }
        isOn = false
        fade?.cancel()
        guard let engine else { return }
        ramp(engine.mainMixerNode, to: 0, over: Self.fadeOut) { [weak self] in self?.tearDown() }
    }

    /// At once: a call came in, or the headphones came out.
    func cut() {
        isOn = false
        fade?.cancel()
        tearDown()
    }

    private func tearDown() {
        guard let engine else { return }
        self.engine = nil
        place.holdStill()
        AudioGraphLock.run { engine.stop() }
    }

    /// Running and silent, or nil if the audio can't start.
    private func makeEngine() -> AVAudioEngine? {
        #if os(iOS)
        guard (try? AudioSessionController.shared.reactivate()) != nil else { return nil }
        #endif
        return AudioGraphLock.run {
            let engine = AVAudioEngine()
            let format = AVAudioFormat(standardFormatWithSampleRate: Double(BackgroundNoise.sampleRate), channels: 2)!
            for node in [place.node, crackle.node] {
                engine.attach(node)
                engine.connect(node, to: engine.mainMixerNode, format: format)
            }
            engine.mainMixerNode.outputVolume = 0
            do { try engine.startLive() } catch { return nil }
            return engine
        }
    }

    private func ramp(_ mixer: AVAudioMixerNode, to target: Float, over seconds: Double, then: (() -> Void)? = nil) {
        let from = mixer.outputVolume, steps = 40
        fade = Task {
            for i in 1...steps {
                try? await Task.sleep(for: .seconds(seconds / Double(steps)))
                guard !Task.isCancelled else { return }
                mixer.outputVolume = from + (target - from) * Float(i) / Float(steps)
            }
            then?()
        }
    }
}
