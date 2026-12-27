import simd

/// What a sound looks like as a body of wax: every control of the Mixer gives it something. Round
/// waves leave it smooth, sharp ones grow spikes, lows make it heavy, highs give it grain.
struct WaxBody: Equatable {
    /// 0 none, 1 long ones.
    var spikes: Float = 0
    /// 0 soft bumps, 1 needles.
    var point: Float = 0
    /// Small points all over.
    var grain: Float = 0
    /// Below 0 it is light and drawn up, above it hangs.
    var sag: Float = 0
    /// The thickness of the wave: folds that turn around it.
    var folds: Float = 0
    var shimmer: Float = 0
    /// -1 narrow, 1 wide.
    var width: Float = 0
    /// 0 polished, 1 dull.
    var dullness: Float = 0.35
    var tremble: Float = 0
    /// Hertz.
    var trembleRate: Float = 0
    /// How calm it stays while it plays: a slow start and a long tail.
    var calm: Float = 0
    var punch: Float = 0

    init() {}

    init(_ sound: SoundValues) {
        func unit(_ control: SoundControl) -> Float { Float(sound[control]) }
        func band(_ control: SoundControl) -> Float { Float(sound[control] / 12) }
        // The blend is how much of the synth's wave there is to be round or sharp.
        let sharp = unit(.shape) * min(unit(.blend) * 1.3, 1)
        spikes = simd_clamp(sharp * 1.05 + max(band(.high), 0) * 0.22 + max(band(.middle), 0) * 0.16 + unit(.punch) * 0.1, 0, 1)
        point = simd_clamp(0.15 + sharp, 0, 1)
        grain = simd_clamp(max(band(.high), 0) * 0.8 + sharp * 0.15, 0, 1)
        sag = simd_clamp(band(.low) * 0.8 - unit(.octave) * 0.5, -1, 1)
        folds = unit(.thickness) * min(unit(.blend) * 1.2, 1)
        shimmer = unit(.shimmer)
        width = unit(.width)
        dullness = simd_clamp(0.32 - band(.high) * 0.5, 0.08, 0.85)
        tremble = unit(.tremble)
        trembleRate = 0.6 + 3 * unit(.speed)
        calm = simd_clamp(unit(.start) * 0.8 + max(unit(.fade), 0) * 0.3, 0, 1)
        punch = unit(.punch)
    }

    /// Part of the way to another one, so a new sound grows out of the last.
    func mixed(with other: WaxBody, _ amount: Float) -> WaxBody {
        var b = self
        func go(_ path: WritableKeyPath<WaxBody, Float>) { b[keyPath: path] += (other[keyPath: path] - self[keyPath: path]) * amount }
        for path in [\WaxBody.spikes, \.point, \.grain, \.sag, \.folds, \.shimmer, \.width, \.dullness, \.tremble, \.trembleRate, \.calm, \.punch] { go(path) }
        return b
    }

    /// Nothing left to see between the two.
    func isNear(_ other: WaxBody) -> Bool {
        [\WaxBody.spikes, \.point, \.grain, \.sag, \.folds, \.shimmer, \.width, \.dullness, \.tremble, \.calm, \.punch]
            .allSatisfy { abs(self[keyPath: $0] - other[keyPath: $0]) < 0.003 }
    }
}
