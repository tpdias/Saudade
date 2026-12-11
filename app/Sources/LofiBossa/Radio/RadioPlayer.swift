import AVFoundation

/// Where the station's audio goes. `RadioPlayer` plays it; tests use a fake with a hand-moved clock.
@MainActor
protocol RadioOutput: AnyObject {
    var sampleRate: Double { get }
    /// Queues `segment` to play right after everything queued before it.
    func schedule(_ segment: RadioSegment)
    /// Seconds of queued audio played so far since the last `stop`.
    var playedSeconds: Double { get }
    /// Seconds of queued audio not yet fully played (each segment holds its PCM until then).
    var secondsInMemory: Double { get }
    func play() throws
    func pause()
    /// Stops and forgets everything queued; the clock goes back to 0.
    func stop()
    func setBackground(_ background: BackgroundSound)
    /// Fades what is playing down to silence (before a skip cuts it); stays silent until `play`.
    func fadeOut() async
}

extension RadioOutput {
    func fadeOut() async {}
}

/// Plays the station: an `AVAudioPlayerNode` with the rendered segments queued back to back
/// (each already carries the song's mix and master effects), and the background sound mixed in
/// live on top, so changing it is heard at once.
@MainActor
final class RadioPlayer: RadioOutput {
    let sampleRate = AudioEngine.renderRate
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let background = BackgroundNoise()
    private let format: AVAudioFormat
    private var backgroundLevel: Float = 0
    private var isPlaying = false
    private var lastPlayed: Double = 0
    private var framesInMemory = 0
    var secondsInMemory: Double { Double(framesInMemory) / sampleRate }
    /// Bumped by `stop`, so completions of buffers dropped by it don't count.
    private var generation = 0

    init() {
        format = AVAudioFormat(standardFormatWithSampleRate: AudioEngine.renderRate, channels: 2)!
        engine.attach(player)
        engine.attach(background.node)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.connect(background.node, to: engine.mainMixerNode, format: format)
    }

    func schedule(_ segment: RadioSegment) {
        let frames = segment.frameCount
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let data = buffer.floatChannelData else { return }
        for c in 0..<2 {
            segment.channels[c].withUnsafeBufferPointer { data[c].update(from: $0.baseAddress!, count: frames) }
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        framesInMemory += frames
        let generation = generation
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == generation else { return }
                self.framesInMemory = max(0, self.framesInMemory - frames)
            }
        }
    }

    var playedSeconds: Double {
        if isPlaying, let now = player.lastRenderTime, let time = player.playerTime(forNodeTime: now) {
            lastPlayed = max(lastPlayed, Double(time.sampleTime) / time.sampleRate)
        }
        return lastPlayed
    }

    func play() throws {
        try AudioGraphLock.run { if !engine.isRunning { try engine.start() } }
        player.volume = 1
        player.play()
        isPlaying = true
        background.level = backgroundLevel
    }

    func pause() {
        _ = playedSeconds
        player.pause()
        isPlaying = false
        background.level = 0
    }

    func stop() {
        generation += 1
        player.stop()
        AudioGraphLock.run { engine.stop() }
        isPlaying = false
        lastPlayed = 0
        framesInMemory = 0
        background.level = 0
    }

    func fadeOut() async {
        guard isPlaying else { return }
        for step in stride(from: 0.8, through: 0, by: -0.2) {
            player.volume = Float(step)
            try? await Task.sleep(for: .milliseconds(60))
        }
    }

    func setBackground(_ sound: BackgroundSound) {
        background.ambience = sound.ambience
        backgroundLevel = sound.isOn ? Float(sound.level) : 0
        if isPlaying { background.level = backgroundLevel }
    }
}
