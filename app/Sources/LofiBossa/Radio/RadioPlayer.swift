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
    /// Called when the sound stopped by itself and won't carry on until `play`: the error, or nil
    /// when there is nothing to say about it.
    var onStop: ((Error?) -> Void)? { get set }
    /// What plays fades out over `seconds` and what was queued after it is dropped, while what is
    /// scheduled from now on fades in over it: the clock starts again at 0. Call `play` once
    /// something is scheduled.
    func changeOver(fade seconds: Double)
    /// How loud everything is, 0...1, the background sound included (the sleep timer's fade).
    var level: Float { get set }
}

/// Plays the station: an `AVAudioPlayerNode` with the rendered segments queued back to back
/// (each already carries the song's mix and master effects), and the background sound mixed in
/// live on top, so changing it is heard at once.
///
/// When the sound goes elsewhere (headphones, another output, a new sample rate) the engine stops
/// by itself and the player drops what it had queued. The segments not heard yet are kept here,
/// so they are queued again, from where the music was, and it carries on.
@MainActor
final class RadioPlayer: RadioOutput {
    let sampleRate = AudioEngine.renderRate
    /// (Not private for the tests, which stop it the way the system does.)
    private(set) var engine = AVAudioEngine()
    private var player = AVAudioPlayerNode()
    /// The other deck: plays the song before this one while it fades out (`changeOver`), else silent.
    private var outgoing = AVAudioPlayerNode()
    private var fade: Task<Void, Never>?
    private var background = BackgroundNoise()
    private let format: AVAudioFormat
    private var ambience = Ambience.none
    private var backgroundLevel: Float = 0
    private var isPlaying = false
    /// Turned back up while paused, it waits for `play`: the background sound is still dying away
    /// then, and would swell after the sleep timer's fade.
    var level: Float = 1 {
        didSet { if isPlaying || level < oldValue { engine.mainMixerNode.outputVolume = level } }
    }
    private var lastPlayed: Double = 0

    /// What is queued and not played to its end yet, oldest first, and where on the clock it starts.
    private var queued: [(start: Double, buffer: AVAudioPCMBuffer)] = []
    private var queueEnd: Double = 0
    /// Where on the clock the player node's own time began (it starts at 0 again after a restart).
    private var clockStart: Double = 0
    private var hasStarted = false
    /// The engine stopped by itself: the player node has to be given the queue again.
    private var needsRequeue = false
    private var recovery: Task<Void, Never>?
    private var configurationObserver: NSObjectProtocol?
    var onStop: ((Error?) -> Void)?

    init() {
        format = AVAudioFormat(standardFormatWithSampleRate: AudioEngine.renderRate, channels: 2)!
        AudioGraphLock.run { buildGraph() }
        #if os(iOS)
        // The system's audio service restarted: every audio object is dead and has to be made again.
        // Playing again is up to the person (the system's own rule).
        NotificationCenter.default.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        }
        #endif
    }

    private func buildGraph() {
        engine.attach(player)
        engine.attach(outgoing)
        engine.attach(background.node)
        // The songs come limited already; two of them crossing over the background can still add up.
        let mix = AVAudioMixerNode(), limiter = PeakLimiter.make()
        engine.attach(mix)
        engine.attach(limiter)
        for node in [player, outgoing, background.node] as [AVAudioNode] { engine.connect(node, to: mix, format: format) }
        engine.connect(mix, to: limiter, format: format)
        engine.connect(limiter, to: engine.mainMixerNode, format: format)
        // Posted on a thread of the engine's own, where it must not be touched.
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            Task { @MainActor in self?.recover() }
        }
    }

    // MARK: Queue

    func schedule(_ segment: RadioSegment) {
        let frames = segment.frameCount
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let data = buffer.floatChannelData else { return }
        for c in 0..<2 {
            segment.channels[c].withUnsafeBufferPointer { data[c].update(from: $0.baseAddress!, count: frames) }
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        queued.append((queueEnd, buffer))
        queueEnd += seconds(of: buffer)
        if !needsRequeue { player.scheduleBuffer(buffer) }
    }

    private func seconds(of buffer: AVAudioPCMBuffer) -> Double { Double(buffer.frameLength) / sampleRate }

    var playedSeconds: Double {
        if isPlaying, !needsRequeue, let now = player.lastRenderTime, let time = player.playerTime(forNodeTime: now) {
            lastPlayed = max(lastPlayed, clockStart + Double(time.sampleTime) / time.sampleRate)
        }
        queued.removeAll { $0.start + seconds(of: $0.buffer) <= lastPlayed }
        return lastPlayed
    }

    var secondsInMemory: Double {
        _ = playedSeconds
        return queued.reduce(0) { $0 + seconds(of: $1.buffer) }
    }

    /// Gives the player node everything not heard yet, from the moment the clock is at.
    private func requeue() {
        _ = playedSeconds
        player.stop()
        clockStart = lastPlayed
        if let first = queued.first, first.start < lastPlayed {
            queued.removeFirst()
            if let rest = tail(of: first.buffer, from: lastPlayed - first.start) { queued.insert((lastPlayed, rest), at: 0) }
        }
        for item in queued { player.scheduleBuffer(item.buffer) }
        needsRequeue = false
    }

    private func tail(of buffer: AVAudioPCMBuffer, from start: Double) -> AVAudioPCMBuffer? {
        let skipped = Int(start * sampleRate), frames = Int(buffer.frameLength) - skipped
        guard frames > 0, let rest = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let from = buffer.floatChannelData, let to = rest.floatChannelData else { return nil }
        for c in 0..<2 { to[c].update(from: from[c] + skipped, count: frames) }
        rest.frameLength = AVAudioFrameCount(frames)
        return rest
    }

    // MARK: Transport

    func play() throws {
        #if os(iOS)
        try AudioSessionController.shared.reactivate()   // a call or another app may have ended it
        #endif
        try AudioGraphLock.run {
            if needsRequeue || (hasStarted && !engine.isRunning) {
                endFade()   // the engine stopped underneath it
                requeue()
            }
            hasStarted = true
            if !engine.isRunning { try engine.startLive() }
            engine.mainMixerNode.outputVolume = level
            player.play()
        }
        isPlaying = true
        background.level = backgroundLevel
    }

    func pause() {
        _ = playedSeconds
        player.pause()
        endFade()
        isPlaying = false
        background.level = 0
    }

    func stop() {
        recovery?.cancel()
        AudioGraphLock.run {
            endFade()
            player.stop()
            engine.stop()
        }
        isPlaying = false
        lastPlayed = 0
        queued = []
        queueEnd = 0
        clockStart = 0
        hasStarted = false
        needsRequeue = false
        background.level = 0
    }

    func changeOver(fade seconds: Double) {
        endFade()   // an earlier one still under way
        lastPlayed = 0
        queued = []
        queueEnd = 0
        clockStart = 0
        guard isPlaying, !needsRequeue, engine.isRunning else {   // nothing sounds: nothing to fade
            AudioGraphLock.run { player.stop() }
            return
        }
        swap(&player, &outgoing)
        player.volume = 0
        let new = player, old = outgoing, began = ContinuousClock.now
        fade = Task { [weak self] in
            while true {
                // Equal power, like the mixer's crossfade between songs.
                let share = min((ContinuousClock.now - began).seconds / max(seconds, 0.01), 1)
                new.volume = Float(sin(share * .pi / 2))
                old.volume = Float(cos(share * .pi / 2))
                if share >= 1 { break }
                try? await Task.sleep(for: .milliseconds(15))
                if Task.isCancelled { return }
            }
            self?.endFade()
        }
    }

    /// Only the new song's deck from here on, at its full level.
    private func endFade() {
        guard let fade else { return }
        fade.cancel()
        self.fade = nil
        AudioGraphLock.run { outgoing.stop() }
        player.volume = 1
    }

    func setBackground(_ sound: BackgroundSound) {
        ambience = sound.ambience
        background.ambience = ambience
        backgroundLevel = sound.isOn ? Float(sound.level) : 0
        if isPlaying { background.level = backgroundLevel }
    }

    // MARK: When the engine stops by itself

    /// The output changed. A short wait first: a change often comes as several in a row, and when
    /// headphones come out on iPhone or iPad the Radio is about to be paused, not to go on aloud.
    private func recover() {
        guard hasStarted else { return }
        needsRequeue = true
        recovery?.cancel()
        recovery = Task {
            var failure: Error?
            for wait in [150, 500, 1000] {
                try? await Task.sleep(for: .milliseconds(wait))
                // (Paused meanwhile: Play queues it all again.)
                guard !Task.isCancelled, isPlaying, needsRequeue || !engine.isRunning else { return }
                do { return try play() } catch { failure = error }
            }
            isPlaying = false
            background.level = 0
            onStop?(failure)
        }
    }

    #if os(iOS)
    private func rebuild() {
        recovery?.cancel()
        _ = playedSeconds
        fade?.cancel()
        fade = nil
        isPlaying = false
        needsRequeue = true
        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
        AudioGraphLock.run {
            engine = AVAudioEngine()
            player = AVAudioPlayerNode()
            outgoing = AVAudioPlayerNode()
            background = BackgroundNoise()
            buildGraph()
        }
        background.ambience = ambience
        engine.mainMixerNode.outputVolume = level
        onStop?(nil)
    }
    #endif
}
