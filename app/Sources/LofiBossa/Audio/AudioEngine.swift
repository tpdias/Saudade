import AVFoundation

/// Plays a SongSnapshot: one sampler per track -> its sound strip -> its effects -> track mix ->
/// tape EQ -> saturation -> reverb -> output, with vinyl noise and the background sound (rain,
/// waves, noise...) mixed in after the effects, and a limiter last so loud moments are rounded off
/// instead of clipping. The tape's wobble (pitch bends) and pump (CC11 dips) are written into the
/// song's MIDI by `swapSequencer`, so live playback, exports, stems and Radio renders all sound the
/// same.
final class AudioEngine {
    enum ExportFormat { case wav, m4a }

    /// Optional only so `deinit` can release it inside `AudioGraphLock`; it is never nil before.
    private var engineStorage: AVAudioEngine? = AVAudioEngine()
    /// (Not private for the tests, which stop it the way the system does.)
    var engine: AVAudioEngine { engineStorage! }
    private var samplers: [TrackID: AVAudioUnitSampler] = [:]
    private var strips: [TrackID: SoundStrip] = [:]
    private var chains: [TrackID: TrackChain] = [:]
    private var loadedPrograms: [TrackID: UInt8] = [:]
    /// How each instrument is shaped.
    private var sounds: [TrackID: TrackSound] = [:]
    /// The song that is loaded, and the length of its beat (echoes and movement follow it).
    private var song: SongSnapshot?
    private var beat = AudioEngine.beat(of: nil)
    private static func beat(of song: SongSnapshot?) -> Double { 60 / (song?.tempo ?? 90) }
    private let trackMix = AVAudioMixerNode()
    /// Always neutral, so it changes nothing: it is there for its level, the whole song's.
    private let songMeter = SoundStrip()
    /// The master tone: band 0 the tape's high-pass, 1 the Warmth low-pass, 2 the tape's low-mid
    /// bump. The tape bands are bypassed at `tape` 0, leaving exactly the old Warmth filter.
    private let masterEQ = AVAudioUnitEQ(numberOfBands: 3)
    /// Soft tape saturation, wet up to 25% with `tape`; bypassed at 0.
    private let saturation = AVAudioUnitDistortion()
    private let reverb = AVAudioUnitReverb()
    /// The song, the vinyl and the background together, into the limiter.
    private let masterMix = AVAudioMixerNode()
    private let limiter = PeakLimiter.make()
    private let vinyl = VinylNoise()
    private let background = BackgroundNoise()
    /// Created by `load` and nowhere else. It must not exist before the first song: a second
    /// sequencer on the same engine (the one a lazy property made just to be stopped, then
    /// replaced) left the real one silent in live playback while offline renders still worked.
    private var sequencer: AVAudioSequencer?

    /// The General MIDI bank every sampler loads its program from. macOS ships one (Apple's GS
    /// DLS); iOS has none, so the iOS app bundles GeneralUser GS (app/SoundBank, added only to
    /// the LofiBossaiOS target). Without a bank, a sampler plays its default sine-like tone.
    private let soundBank: URL?

    #if os(macOS)
    static let defaultSoundBank: URL? = URL(
        fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls")
    #else
    static let defaultSoundBank: URL? = bundledSoundBank(in: .main)
    #endif

    /// GeneralUser GS inside an app bundle. Its programs follow General MIDI and its drum kits
    /// sit in the percussion bank (128) at the GS kit numbers, so `TrackID.instruments` maps
    /// onto it unchanged.
    static func bundledSoundBank(in bundle: Bundle) -> URL? {
        bundle.url(forResource: "GeneralUser-GS", withExtension: "sf2")
    }
    /// The sequencer runs at 120 BPM, so one second is two beats.
    private static let beatsPerSecond = 2.0
    private(set) var seconds: Double = 0

    /// The vinyl noise is part of the song's sound, so it only plays while the song does (or while
    /// an export is rendering). `vinylLevel` is the user's setting; the gate decides if it's heard.
    /// The background sound follows the same gate.
    private var vinylLevel: Float = 0
    private var backgroundLevel: Float = 0
    private var vinylGate = false {
        didSet {
            vinyl.level = vinylGate ? vinylLevel : 0
            background.level = vinylGate ? backgroundLevel : 0
        }
    }

    /// One track's effects, in signal order after its sound strip: eq -> distortion -> delay ->
    /// reverb -> pan. The pan stage is a mixer node because pan belongs to a node's connection into a
    /// mixer (AVAudioMixing), and plain effect units don't carry it.
    private struct TrackChain {
        let eq = AVAudioUnitEQ(numberOfBands: 1)
        let distortion = AVAudioUnitDistortion()
        let delay = AVAudioUnitDelay()
        let reverb = AVAudioUnitReverb()
        let pan = AVAudioMixerNode()

        var nodes: [AVAudioNode] { [eq, distortion, delay, reverb, pan] }

        init() {
            eq.bands[0].filterType = .lowPass
            eq.bands[0].bypass = false
            distortion.loadFactoryPreset(.multiDecimated2)
            delay.delayTime = 0.375
            delay.feedback = 35
            delay.lowPassCutoff = 6000
            reverb.loadFactoryPreset(.mediumRoom)
        }
    }

    init(soundBank: URL? = AudioEngine.defaultSoundBank) {
        self.soundBank = soundBank
        AudioGraphLock.run { buildGraph() }
    }

    /// Stops and releases the engine and sequencer under `AudioGraphLock`. Without this they were
    /// released after `deinit`, and their dealloc (which stops and uninitializes the graph) could
    /// overlap the Radio renderer starting its own engine on another thread.
    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        AudioGraphLock.run {
            sequencer?.stop()
            sequencer = nil
            engineStorage?.stop()
            samplers = [:]
            strips = [:]
            chains = [:]
            engineStorage = nil
        }
    }

    private func buildGraph() {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        for node in [trackMix, masterEQ, saturation, reverb, vinyl.node, background.node, masterMix, limiter, songMeter.node] as [AVAudioNode] { engine.attach(node) }
        for id in TrackID.allCases {
            let sampler = AVAudioUnitSampler()
            let strip = SoundStrip(), chain = TrackChain()
            engine.attach(sampler)
            engine.attach(strip.node)
            for node in chain.nodes { engine.attach(node) }
            let path: [AVAudioNode] = [sampler, strip.node] + chain.nodes + [trackMix]
            for (from, to) in zip(path, path.dropFirst()) { engine.connect(from, to: to, format: format) }
            samplers[id] = sampler
            strips[id] = strip
            chains[id] = chain
            apply(TrackEffects(), for: id)
        }
        engine.connect(trackMix, to: masterEQ, format: format)
        engine.connect(masterEQ, to: saturation, format: format)
        engine.connect(saturation, to: reverb, format: format)
        for node in [reverb, vinyl.node, background.node] as [AVAudioNode] { engine.connect(node, to: masterMix, format: format) }
        engine.connect(masterMix, to: limiter, format: format)
        engine.connect(limiter, to: songMeter.node, format: format)
        engine.connect(songMeter.node, to: engine.mainMixerNode, format: format)

        let highPass = masterEQ.bands[0], lowPass = masterEQ.bands[1], bump = masterEQ.bands[2]
        highPass.filterType = .highPass
        highPass.bypass = true
        lowPass.filterType = .lowPass
        lowPass.bypass = false
        bump.filterType = .parametric
        bump.frequency = 220
        bump.bandwidth = 1.6
        bump.bypass = true
        saturation.loadFactoryPreset(.multiDistortedCubed)
        saturation.preGain = -6
        saturation.wetDryMix = 0
        saturation.bypass = true
        reverb.loadFactoryPreset(.mediumRoom)
    }

    /// For tests that listen to the output.
    var outputNode: AVAudioNode { engine.mainMixerNode }

    func start() throws {
        try AudioGraphLock.run {
            guard !engine.isRunning else { return }
            if let startFailure { throw startFailure }
            if vinylGate { needsRestart = true }
            if hasRun { reloadInstruments() }
            try engine.startLive()
            hasRun = true
        }
    }
    /// For tests: what `start` fails with.
    var startFailure: Error?

    // MARK: When the engine stops by itself

    private var observers: [NSObjectProtocol] = []
    /// The engine ran since the instruments were last loaded: once it stops, for whatever reason,
    /// the samplers have lost them (see `reloadInstruments`), so the next start loads them first.
    private var hasRun = false
    /// The engine stopped under a playing song and something else (a previewed note) started it
    /// again: the sequencer still has to be.
    private var needsRestart = false
    /// The song should be sounding and isn't.
    var hasStoppedByItself: Bool { vinylGate && (needsRestart || !engine.isRunning) }

    /// `onStop`: the output changed (headphones, another speaker, a new sample rate), so the system
    /// stopped the engine. `onReset`: the system's audio service restarted, so this whole object is
    /// dead and has to be made again. Both can come on a thread of the engine's own, where it must
    /// not be touched. Only live playback listens; exports and the Radio's renderer don't.
    func observe(onStop: @escaping @Sendable () -> Void, onReset: @escaping @Sendable () -> Void) {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                            queue: nil) { _ in onStop() })
        #if os(iOS)
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil,
                                            queue: nil) { _ in onReset() })
        #endif
    }

    /// Plays on from `place` after the engine stopped by itself.
    func restart(at place: Double) throws {
        sequencer?.stop()
        position = place
        try play()
    }

    // MARK: Sound

    /// Plays one note on a track's own sound and effects for a moment (auditioning a note while
    /// editing). Works whether or not the song is playing.
    func preview(pitch: Int, velocity: Int, track id: TrackID, length: Double = 0.35) {
        guard (0...127).contains(pitch), let sampler = samplers[id], let strip = strips[id] else { return }
        try? start()
        let note = UInt8(pitch)
        previewCount += 1
        let count = previewCount
        latestPreview[id, default: [:]][note] = count
        let loudness = UInt8(min(max(velocity, 1), 127))
        sampler.startNote(note, withVelocity: loudness, onChannel: 0)
        strip.startNote(note, velocity: loudness)
        DispatchQueue.main.asyncAfter(deadline: .now() + length) { [weak self] in
            // The same note sounded again since then stops at its own time, not at this one's.
            guard let self, self.latestPreview[id]?[note] == count else { return }
            self.latestPreview[id]?[note] = nil
            sampler.stopNote(note, onChannel: 0)
            strip.stopNote(note)
        }
    }
    private var previewCount = 0
    private var latestPreview: [TrackID: [UInt8: Int]] = [:]

    /// Loads a track's instrument, unless it already has it. Reloading the sound bank on a
    /// sampler whose engine is running (which every version switch used to do) left the new
    /// sequencer's notes silent and playback dead until the app was restarted.
    ///
    /// Loads run one at a time in the whole app (`AudioGraphLock`): two samplers loading a bank at
    /// the same moment, even in separate engines (the Radio's renderer and an open song), make
    /// CoreAudio abort the app from inside `loadSoundBankInstrument`.
    func setInstrument(_ program: UInt8, for id: TrackID) {
        guard loadedPrograms[id] != program, let soundBank else { return }
        loadedPrograms[id] = program
        let bank = id == .drums ? kAUSampler_DefaultPercussionBankMSB : kAUSampler_DefaultMelodicBankMSB
        AudioGraphLock.run {
            try? samplers[id]?.loadSoundBankInstrument(
                at: soundBank, program: program, bankMSB: UInt8(bank), bankLSB: 0)
            samplers[id]?.overallGain = id == .drums ? 0 : Self.trim(program, in: soundBank)
        }
        aimStrip(for: id)
    }

    /// How the instrument itself sounds: the synth blended in, tone, shape, movement and width.
    /// nil: as recorded, and then the strip passes the sampler's sound on untouched.
    ///
    /// The strip does all of it. How a note begins and ends could also be changed in the sampler's
    /// own saved state (`fullState`), but on macOS and iOS 27.2 giving a state to a sampler that
    /// holds an instrument makes CoreAudio abort the app when the sampler is released.
    func apply(_ sound: TrackSound?, for id: TrackID) {
        guard sounds[id] != sound else { return }
        sounds[id] = sound
        aimStrip(for: id)
    }

    private func aimStrip(for id: TrackID) {
        guard let strip = strips[id] else { return }
        guard let sound = sounds[id] else { strip.target = StripTarget(); return }
        let program = loadedPrograms[id] ?? 0
        strip.target = StripTarget(
            sound.values(for: id), for: id, level: sound.level(for: id, program: program, in: soundBank),
            synthLevel: SoundLevels.synth(id, program: program, in: soundBank), beat: beat)
    }

    func strip(for id: TrackID) -> SoundStrip? { strips[id] }

    /// Whether the Mixer's meters are on screen; off, they cost nothing.
    var isMetering = false {
        didSet { for strip in strips.values { strip.isWatched = isMetering }; songMeter.isWatched = isMetering }
    }
    /// The latest `count` samples of a track, oldest first; nil when nothing plays.
    func wave(of id: TrackID, count: Int) -> [Float]? {
        guard let engine = engineStorage, engine.isRunning else { return nil }
        return strips[id]?.wave(count)
    }
    /// How loud a track is right now, after its fader (0...1, full scale); nil: the whole song.
    func peak(of id: TrackID?) -> Double {
        guard let engine = engineStorage, engine.isRunning else { return 0 }
        guard let id else { return Double(songMeter.peak) }
        return Double((strips[id]?.peak ?? 0) * (samplers[id]?.volume ?? 0))
    }

    /// Decibels to turn a program down by. GeneralUser GS (iPhone and iPad) has a few that are far
    /// louder than the rest: a grand piano chord came out over full scale by itself. These bring
    /// them level with the other instruments of their track. Apple's bank (Mac) needs none.
    static func trim(_ program: UInt8, in soundBank: URL) -> Float {
        guard soundBank.pathExtension == "sf2" else { return 0 }
        return switch program {
        case 0: -8      // Grand Piano
        case 12: -14    // Marimba
        case 25: -4     // Steel Guitar
        case 89: -6     // Warm Pad
        default: 0
        }
    }

    /// Stopping the engine resets every sampler to its built-in default tone (a loud, plain
    /// sine), and `setInstrument` skips programs it believes are loaded. Without this, adding a
    /// track, rewriting, undoing or switching versions while playing (each reloads the song,
    /// which stops and restarts the engine) and any export after the first turned every track
    /// into that sine, about 3x louder, until the app restarted. Call it while the engine is
    /// stopped: loading a bank into a running sampler leaves playback silent (see above).
    private func reloadInstruments() {
        let programs = loadedPrograms
        loadedPrograms = [:]
        for (id, program) in programs { setInstrument(program, for: id) }
        hasRun = false
    }

    func setVolume(_ volume: Double, for id: TrackID) {
        samplers[id]?.volume = Float(volume)
    }

    /// Sets one track's effects. A stage at zero is bypassed, so an untouched track is
    /// exactly the unprocessed sampler (and costs nothing).
    func apply(_ effects: TrackEffects, for id: TrackID) {
        guard let chain = chains[id] else { return }
        chain.eq.bypass = effects.warmth <= 0
        chain.eq.bands[0].frequency = Float(18000 * pow(900.0 / 18000.0, effects.warmth))
        chain.distortion.bypass = effects.grit <= 0
        chain.distortion.wetDryMix = Float(effects.grit * 100)
        chain.delay.bypass = effects.echo <= 0
        chain.delay.wetDryMix = Float(effects.echo * 60)
        chain.delay.delayTime = min(effects.echoBeats.map { max($0, 0.05) * beat } ?? 0.375, 2)
        chain.reverb.bypass = effects.reverb <= 0
        chain.reverb.wetDryMix = Float(effects.reverb * 60)
        chain.pan.pan = Float(min(max(effects.pan, -1), 1))
    }

    func apply(_ effects: MixEffects) {
        // warmth 0 -> 18 kHz (open), 1 -> 900 Hz (muffled), on a log scale
        masterEQ.bands[1].frequency = Float(18000 * pow(900.0 / 18000.0, effects.warmth))
        // Tape: the lows thin out (high-pass 40 -> 120 Hz), the low mids fill in (up to +3 dB
        // around 220 Hz) and a little soft saturation rounds the peaks (wet up to 25%).
        let tape = min(max(effects.tape, 0), 1)
        masterEQ.bands[0].bypass = tape <= 0
        masterEQ.bands[0].frequency = Float(40 + 80 * tape)
        masterEQ.bands[2].bypass = tape <= 0
        masterEQ.bands[2].gain = Float(3 * tape)
        saturation.bypass = tape <= 0
        saturation.wetDryMix = Float(25 * tape)
        reverb.wetDryMix = Float(effects.reverb * 60)
        vinylLevel = Float(effects.vinyl)
        vinyl.level = vinylGate ? vinylLevel : 0
        background.ambience = effects.background.ambience
        backgroundLevel = effects.background.isOn ? Float(effects.background.level) : 0
        background.level = vinylGate ? backgroundLevel : 0
    }

    /// The song's whole mix: every track's instrument, volume (muted and soloed as set), effects
    /// and sound, then the master effects.
    func applyMix(of snapshot: SongSnapshot) {
        beat = Self.beat(of: snapshot)
        let anySolo = snapshot.tracks.contains { $0.isSoloed }
        for track in snapshot.tracks {
            let audible = anySolo ? track.isSoloed : !track.isMuted
            setInstrument(track.id.program(for: track.instrument), for: track.id)
            setVolume(audible ? track.volume : 0, for: track.id)
            apply(track.effects, for: track.id)
            apply(track.sound, for: track.id)
        }
        apply(snapshot.effects)
    }

    // MARK: Song and transport

    func load(_ snapshot: SongSnapshot) {
        AudioGraphLock.run { swapSequencer(for: snapshot) }
    }

    private func swapSequencer(for snapshot: SongSnapshot) {
        if let old = sequencer {
            old.stop()
            for track in old.tracks { track.destinationAudioUnit = nil }
        }
        sequencer = nil   // release the old one before making the new one
        // The engine must be stopped while the sequencer is swapped: replacing it on a running
        // engine (every version switch, undo or edit while playing) left the new sequencer
        // silent, with only the vinyl noise audible, until the app restarted.
        let wasRunning = engine.isRunning
        engine.stop()
        // Every song gets a brand-new sequencer, never an edited one. On macOS 27.2.1, changing
        // a sequencer that already has tracks is unreliable: removeTrack raised an NSRangeException
        // from inside AVAudioSequencer ("range {2, 1} extends beyond bounds [0 .. 1]", even when
        // iterating a copy of the tracks), and clearing the tempo track never returned. The app
        // hit this on the second song loaded into a project, as a freeze or a crash. Building a
        // sequencer from scratch is the path that works; the old one is simply released.
        let sequencer = AVAudioSequencer(audioEngine: engine)
        self.sequencer = sequencer
        // A sequencer track plays one instrument, so the strip's synth has its own copy of the notes.
        Self.write(snapshot, into: sequencer) { id in [samplers[id], strips[id]?.node] }
        song = snapshot
        beat = Self.beat(of: snapshot)
        for id in TrackID.allCases { aimStrip(for: id) }
        seconds = snapshot.lengthSeconds
        sequencer.currentPositionInSeconds = 0
        if wasRunning { try? start() }   // loads the instruments again first
    }

    /// The song as sequencer tracks: one per track and destination.
    private static func write(_ snapshot: SongSnapshot, into sequencer: AVAudioSequencer,
                              to destinations: (TrackID) -> [AVAudioUnit?]) {
        sequencer.tempoTrack.addEvent(AVExtendedTempoEvent(tempo: 60 * beatsPerSecond), at: 0)
        let bends = wobbleCurve(amount: snapshot.effects.wobble, seconds: snapshot.lengthSeconds)
        let pumpCurve = pumpCurve(amount: snapshot.effects.pump, snapshot: snapshot)
        for id in TrackID.allCases {
            for destination in destinations(id) {
                let track = sequencer.createAndAppendTrack()
                if let destination { track.destinationAudioUnit = destination }
                for note in snapshot.track(id).notes {
                    let event = AVMIDINoteEvent(
                        channel: 0, key: UInt32(note.pitch), velocity: UInt32(note.velocity),
                        duration: note.duration * beatsPerSecond)
                    track.addEvent(event, at: note.start * beatsPerSecond)
                }
                guard id != .drums, !snapshot.track(id).notes.isEmpty else { continue }
                for (time, value) in bends {
                    track.addEvent(AVMIDIPitchBendEvent(channel: 0, value: UInt32(value)), at: time * beatsPerSecond)
                }
                for (time, value) in pumpCurve {
                    track.addEvent(AVMIDIControlChangeEvent(channel: 0, messageType: .expression, value: UInt32(value)),
                                   at: time * beatsPerSecond)
                }
            }
        }
    }

    var isPlaying: Bool { sequencer?.isPlaying ?? false }

    var position: Double {
        get { sequencer?.currentPositionInSeconds ?? 0 }
        set { sequencer?.currentPositionInSeconds = max(0, min(newValue, seconds)) }
    }

    func play() throws {
        guard let sequencer else { return }
        try start()
        if position >= seconds { position = 0 }
        sequencer.prepareToPlay()
        resetControllers()
        for strip in strips.values { strip.restart(at: position) }
        try sequencer.start()
        vinylGate = true
        needsRestart = false
    }

    /// Pitch bend back to centre and expression full on every sampler (a strip does it itself when
    /// it restarts). The wobble and pump curves leave these wherever the song stopped, and a song
    /// without them writes no events to put them back.
    private func resetControllers() {
        for sampler in samplers.values {
            sampler.sendPitchBend(8192, onChannel: 0)
            sampler.sendController(11, withValue: 127, onChannel: 0)
        }
    }

    // MARK: Tape curves

    /// Seconds between two points of a tape curve.
    static let curveStep = 0.04
    /// The deepest wobble, in cents either way (at `wobble` 1).
    static let maxWobbleCents = 15.0
    /// The deepest pump dip, as a share of full expression (at `pump` 1).
    static let maxPumpDip = 0.5

    /// Wow and flutter as 14-bit pitch-bend values (8192 = centre, ±2 semitones full scale),
    /// one point every `curveStep` seconds, skipping repeats. One LFO for the whole song so every
    /// track drifts together, like one tape. Empty at `amount` 0.
    static func wobbleCurve(amount: Double, seconds: Double) -> [(time: Double, value: Int)] {
        let amount = min(max(amount, 0), 1)
        guard amount > 0, seconds > 0 else { return [] }
        var out: [(Double, Int)] = []
        var last = -1
        var t = 0.0
        while t <= seconds + curveStep {
            let wow = sin(2 * .pi * 0.5 * t)                    // slow, ~0.5 Hz
            let flutter = sin(2 * .pi * 6.0 * t + 1.3)          // quick and small, ~6 Hz
            let cents = maxWobbleCents * amount * (0.8 * wow + 0.2 * flutter)
            let value = min(max(Int((8192 + cents / 200 * 8192).rounded()), 0), 16383)
            if value != last { out.append((t, value)); last = value }
            t += curveStep
        }
        if last != 8192 { out.append((seconds + curveStep * 2, 8192)) }
        return out
    }

    /// Sidechain-style ducking as CC11 (expression) values: a dip at each kick (GM 35 / 36 on
    /// the drums), swelling back to full over half a beat. Empty at `amount` 0 or with no kicks.
    static func pumpCurve(amount: Double, snapshot: SongSnapshot) -> [(time: Double, value: Int)] {
        let amount = min(max(amount, 0), 1)
        guard amount > 0 else { return [] }
        let kicks = Array(Set(snapshot.track(.drums).notes
            .filter { $0.pitch == 35 || $0.pitch == 36 }.map(\.start))).sorted()
        guard !kicks.isEmpty else { return [] }
        let recovery = 0.5 * 60 / (snapshot.tempo ?? 90)
        let dip = maxPumpDip * amount
        var out: [(Double, Int)] = []
        for (i, kick) in kicks.enumerated() {
            let end = min(kick + recovery, i + 1 < kicks.count ? kicks[i + 1] : .infinity)
            var t = kick
            while t < end {
                let x = (t - kick) / recovery
                let value = Int((127 * (1 - dip * (1 - x) * (1 - x))).rounded())
                if out.last?.1 != value { out.append((t, value)) }
                t += curveStep
            }
            if end == kick + recovery, out.last?.1 != 127 { out.append((end, 127)) }
        }
        return out
    }

    func stop() {
        sequencer?.stop()
        for strip in strips.values { strip.releaseAll() }
        vinylGate = false
    }

    // MARK: Export

    /// Renders `range` (default: the whole song) through the current mix and effects, faster
    /// than real time. `options` adds fades or folds the tail into the head for a seamless loop.
    /// `restartsLiveEngine` and `onProgress` are `renderPCM`'s.
    func export(to url: URL, format: ExportFormat, range: ClosedRange<Double>? = nil, tail: Double = 2.5,
                options: ExportOptions = ExportOptions(), restartsLiveEngine: Bool = true,
                onProgress: ((Double) throws -> Void)? = nil) throws {
        guard sequencer != nil else { return }
        let pcm = try renderPCM(range: range, tail: tail, includeVinyl: true, options: options,
                                restartsLiveEngine: restartsLiveEngine, onProgress: onProgress)
        try Self.write(pcm, to: url, format: format)
    }

    /// One WAV (or M4A) per track that has notes, plus the song's MIDI, written into `folder`.
    /// Each stem is the track alone through its own effects and the master chain, at the
    /// track's own volume whether or not it is muted in the mix, without the vinyl noise or the
    /// background sound.
    /// Returns the audio files written.
    @discardableResult
    func exportStems(_ snapshot: SongSnapshot, to folder: URL, format: ExportFormat = .wav,
                     range: ClosedRange<Double>? = nil, tail: Double = 2.5,
                     options: ExportOptions = ExportOptions(), restartsLiveEngine: Bool = true,
                     onProgress: ((Double) throws -> Void)? = nil) throws -> [URL] {
        guard sequencer != nil else { return [] }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let saved = samplers.mapValues { $0.volume }
        defer { for (id, volume) in saved { samplers[id]?.volume = volume } }
        var written: [URL] = []
        let ext = format == .wav ? "wav" : "m4a"
        let stems = Double(snapshot.tracks.filter { !$0.notes.isEmpty }.count)
        for (index, track) in snapshot.tracks.enumerated() where !track.notes.isEmpty {
            for (id, sampler) in samplers { sampler.volume = id == track.id ? Float(track.volume) : 0 }
            let done = Double(written.count)
            let pcm = try renderPCM(range: range, tail: tail, includeVinyl: false, options: options,
                                    restartsLiveEngine: restartsLiveEngine,
                                    onProgress: onProgress.map { report in { try report((done + $0) / stems) } })
            let url = folder.appendingPathComponent("\(index + 1)-\(track.id.title).\(ext)")
            try Self.write(pcm, to: url, format: format)
            written.append(url)
        }
        try midiData().write(to: folder.appendingPathComponent("song.mid"))
        return written
    }

    static let renderRate = 44100.0

    /// Renders the loaded song offline and returns it as one array per channel, with the options
    /// applied. The result is `range` long (plus `tail`, unless the options fold it away).
    /// Exports use it, and so does the Radio's private render engine, which passes
    /// `restartsLiveEngine: false` because nothing ever plays live through it. `onProgress` gets
    /// 0...1 as it goes; throwing from it stops the render.
    func renderPCM(range: ClosedRange<Double>? = nil, tail: Double, includeVinyl: Bool,
                   options: ExportOptions = ExportOptions(), restartsLiveEngine: Bool = true,
                   onProgress: ((Double) throws -> Void)? = nil) throws -> [[Float]] {
        guard let sequencer else { return [] }
        stop()
        vinylGate = includeVinyl   // the file should have the vinyl, even though nothing plays live
        let renderFormat = AVAudioFormat(standardFormatWithSampleRate: Self.renderRate, channels: 2)!
        try AudioGraphLock.run {
            engine.stop()
            try engine.enableManualRenderingMode(.offline, format: renderFormat, maximumFrameCount: 4096)
        }
        reloadInstruments()
        defer {
            vinylGate = false
            sequencer.stop()
            AudioGraphLock.run {
                engine.stop()
                engine.disableManualRenderingMode()
            }
            sequencer.currentPositionInSeconds = 0
            reloadInstruments()
            if restartsLiveEngine { try? start() }
        }
        // The lock covers the start, not the render loop below, which runs unlocked.
        try AudioGraphLock.run { try engine.start() }
        resetControllers()
        let start = range?.lowerBound ?? 0
        let end = range?.upperBound ?? seconds
        sequencer.currentPositionInSeconds = start
        for strip in strips.values { strip.restart(at: start) }
        sequencer.prepareToPlay()
        try sequencer.start()

        let buffer = AVAudioPCMBuffer(
            pcmFormat: engine.manualRenderingFormat, frameCapacity: engine.manualRenderingMaximumFrameCount)!
        let bodyFrames = Int(max(end - start, 0) * Self.renderRate)
        let total = AVAudioFramePosition(bodyFrames) + AVAudioFramePosition(max(tail, 0) * Self.renderRate)
        var channels = [[Float]](repeating: [], count: 2)
        for i in 0..<2 { channels[i].reserveCapacity(Int(total)) }

        while engine.manualRenderingSampleTime < total {
            let frames = AVAudioFrameCount(
                min(Int64(buffer.frameCapacity), total - engine.manualRenderingSampleTime))
            switch try engine.renderOffline(frames, to: buffer) {
            case .success:
                guard let data = buffer.floatChannelData else { throw CocoaError(.fileWriteUnknown) }
                for c in 0..<2 {
                    channels[c].append(contentsOf: UnsafeBufferPointer(start: data[c], count: Int(buffer.frameLength)))
                }
            case .error: throw CocoaError(.fileWriteUnknown)
            default: break
            }
            try onProgress?(Double(engine.manualRenderingSampleTime) / Double(max(total, 1)))
        }
        return ExportProcessing.finish(channels, bodyFrames: bodyFrames, sampleRate: Self.renderRate, options: options)
    }

    private static func write(_ channels: [[Float]], to url: URL, format: ExportFormat) throws {
        var settings: [String: Any] = [AVSampleRateKey: renderRate, AVNumberOfChannelsKey: 2]
        switch format {
        case .wav:
            settings[AVFormatIDKey] = kAudioFormatLinearPCM
            settings[AVLinearPCMBitDepthKey] = 16
            settings[AVLinearPCMIsFloatKey] = false
        case .m4a:
            settings[AVFormatIDKey] = kAudioFormatMPEG4AAC
            settings[AVEncoderBitRateKey] = 256_000
        }
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let chunk = 16384
        let pcmFormat = AVAudioFormat(standardFormatWithSampleRate: renderRate, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(chunk))!
        let count = channels.first?.count ?? 0
        var offset = 0
        while offset < count {
            let n = min(chunk, count - offset)
            for c in 0..<2 {
                channels[c].withUnsafeBufferPointer { src in
                    buffer.floatChannelData![c].update(from: src.baseAddress! + offset, count: n)
                }
            }
            buffer.frameLength = AVAudioFrameCount(n)
            try file.write(from: buffer)
            offset += n
        }
    }

    /// How many pitch-bend and expression (CC11) events the loaded song carries, for tests.
    func tapeEventCounts() -> (bends: Int, expression: Int) {
        var bends = 0, expression = 0
        for track in sequencer?.tracks ?? [] where track.destinationAudioUnit is AVAudioUnitSampler {
            track.enumerateEvents(in: AVMakeBeatRange(0, AVMusicTimeStampEndOfTrack)) { event, _, _ in
                if event is AVMIDIPitchBendEvent { bends += 1 }
                if let cc = event as? AVMIDIControlChangeEvent, cc.messageType == .expression { expression += 1 }
            }
        }
        return (bends, expression)
    }

    /// The loaded song as a MIDI file. Written from a sequencer of its own, which belongs to no
    /// engine: the one that plays has every note twice (sampler and strip).
    func midiData() throws -> Data {
        guard let song else { return Data() }
        let sequencer = AVAudioSequencer()
        Self.write(song, into: sequencer) { _ in [nil] }
        var error: NSError?
        let data = sequencer.data(withSMPTEResolution: 0, error: &error)
        if let error { throw error }
        return data
    }
}
