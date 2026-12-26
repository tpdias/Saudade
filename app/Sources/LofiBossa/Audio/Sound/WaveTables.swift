import Accelerate

/// One turn of each wave the synth blends between: sine, triangle, saw, square. Each is kept ten
/// times with fewer and fewer overtones, because an overtone above what the sound card can play
/// comes back as a harsh wrong note. Made once, then only read, so the audio thread can use it.
enum WaveTables {
    static let size = 2048
    static let shapes = 4
    static let levels = 10
    private static let stride = size + 1   // the first sample again at the end, to read across it

    static let samples: UnsafePointer<Float> = {
        let all = UnsafeMutablePointer<Float>.allocate(capacity: shapes * levels * stride)
        all.initialize(repeating: 0, count: shapes * levels * stride)
        var angles = [Float](repeating: 0, count: size), wave = angles
        for harmonic in 1...harmonics(at: 0) {
            // The angle is wrapped in whole steps, so high overtones stay as exact as low ones.
            for i in 0..<size { angles[i] = Float(harmonic * i % size) * 2 * .pi / Float(size) }
            vForce.sin(angles, result: &wave)
            for shape in 0..<shapes {
                var gain = amount(of: harmonic, in: shape)
                guard gain != 0 else { continue }
                for level in 0..<levels where harmonic <= harmonics(at: level) {
                    let table = all + (shape * levels + level) * stride
                    vDSP_vsma(wave, 1, &gain, table, 1, table, 1, vDSP_Length(size))
                }
            }
        }
        for table in 0..<shapes * levels { all[table * stride + size] = all[table * stride] }
        return UnsafePointer(all)
    }()

    static func harmonics(at level: Int) -> Int { 512 >> level }

    /// The table for a note: the most overtones that stay below what can be played.
    static func level(cyclesPerSample: Float) -> Int {
        var level = 0
        while level < levels - 1, Float(harmonics(at: level)) * cyclesPerSample > 0.55 { level += 1 }
        return level
    }

    static func table(shape: Int, level: Int) -> UnsafePointer<Float> { samples + (shape * levels + level) * stride }

    /// Each wave's recipe, evened out in loudness: a square is far louder than a sine of its height.
    private static func amount(of n: Int, in shape: Int) -> Float {
        let odd = n % 2 == 1, x = Float(n)
        switch shape {
        case 0: return n == 1 ? 1 : 0
        case 1: return odd ? (n / 2 % 2 == 0 ? 1 : -1) * 1.0 / (x * x) : 0
        case 2: return 0.6 / x
        default: return odd ? 0.75 / x : 0
        }
    }
}
