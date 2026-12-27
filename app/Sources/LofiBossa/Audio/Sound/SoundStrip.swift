import AVFoundation

/// The audio unit behind an instrument's sound: it hears the track's notes from the sequencer and
/// the recorded instrument from the sampler, and `SoundEngine` does the work. One unit instead of a
/// synth, a mixer and three effects per track keeps the graph light for an iPhone.
final class SoundStripUnit: AUAudioUnit {
    private static let description = AudioComponentDescription(
        componentType: kAudioUnitType_MusicEffect, componentSubType: 0x73747270 /* strp */,
        componentManufacturer: 0x53617564 /* Saud */, componentFlags: 0, componentFlagsMask: 0)
    /// Known only inside this app, once.
    private static let registered: Void = AUAudioUnit.registerSubclass(
        SoundStripUnit.self, as: description, name: "Saudade: Sound", version: 1)

    static func makeNode() -> AVAudioUnitEffect {
        _ = registered
        return AVAudioUnitEffect(audioComponentDescription: description)
    }

    /// Shared with the audio thread. The render block owns it, so it outlives this object for as
    /// long as the engine keeps pulling audio.
    fileprivate final class Core {
        let mail = UnsafeMutablePointer<StripMailbox>.allocate(capacity: 1)
        let engine = UnsafeMutablePointer<SoundEngine>.allocate(capacity: 1)
        init() {
            mail.initialize(to: StripMailbox())
            engine.initialize(to: SoundEngine(sampleRate: 44100, mail: mail))
        }
        deinit {
            engine.pointee.deallocate(); engine.deallocate()
            mail.pointee.scope.deallocate(); mail.deallocate()
        }
        func restart(at seconds: Double) { mail.pointee.place = seconds; mail.pointee.restarts += 1 }
    }
    fileprivate let core = Core()
    private var input: AUAudioUnitBus!
    private var output: AUAudioUnitBus!
    private lazy var inputs = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [input])
    private lazy var outputs = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [output])

    override init(componentDescription: AudioComponentDescription, options: AudioComponentInstantiationOptions = []) throws {
        try super.init(componentDescription: componentDescription, options: options)
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        input = try AUAudioUnitBus(format: format)
        output = try AUAudioUnitBus(format: format)
        maximumFramesToRender = 4096
    }

    override var inputBusses: AUAudioUnitBusArray { inputs }
    override var outputBusses: AUAudioUnitBusArray { outputs }
    override var canProcessInPlace: Bool { true }

    /// The engine is starting: nothing rings on from before.
    override func allocateRenderResources() throws {
        try super.allocateRenderResources()
        core.restart(at: 0)
    }

    override var internalRenderBlock: AUInternalRenderBlock {
        let core = core
        return { flags, time, frames, _, output, events, pull in
            guard let pull else { return kAudioUnitErr_NoConnection }
            let status = pull(flags, time, frames, 0, output)
            guard status == noErr else { return status }
            let buffers = UnsafeMutableAudioBufferListPointer(output)
            guard buffers.count > 1, let l = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let r = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return kAudioUnitErr_FormatNotSupported }
            let engine = core.engine, count = Int(frames), start = AUEventSampleTime(time.pointee.mSampleTime)
            engine.pointee.readMail()
            var at = 0, next = events, changed = false
            // Only as much of an event is read as it has: `event.pointee` would be the size of the
            // largest kind, and a note at the very end of the engine's memory is followed by nothing.
            while let event = next.map({ UnsafeRawPointer($0) }) {
                let head = event.assumingMemoryBound(to: AURenderEventHeader.self)
                if head.pointee.eventType == .MIDI {
                    let midi = event.assumingMemoryBound(to: AUMIDIEvent.self).pointee
                    let when = min(max(Int(midi.eventSampleTime - start), at), count)
                    if when > at { changed = engine.pointee.render(l + at, r + at, when - at) || changed; at = when }
                    engine.pointee.midi(midi.data.0, midi.data.1, midi.data.2)
                }
                next = UnsafePointer(head.pointee.next)
            }
            if count > at { changed = engine.pointee.render(l + at, r + at, count - at) || changed }
            // The sampler may say it is silent while the synth isn't.
            if changed { flags.pointee.remove(.unitRenderAction_OutputIsSilence) }
            return noErr
        }
    }
}

/// One instrument's strip, as `AudioEngine` uses it.
final class SoundStrip {
    let node = SoundStripUnit.makeNode()
    private var unit: SoundStripUnit { node.auAudioUnit as! SoundStripUnit }
    private let core: SoundStripUnit.Core
    /// Sends a note now. Nil until the engine has the node.
    private var send: AUScheduleMIDIEventBlock? { unit.scheduleMIDIEventBlock }

    init() { core = (node.auAudioUnit as! SoundStripUnit).core }

    var target: StripTarget {
        get { core.mail.pointee.target }
        set { core.mail.pointee.target = newValue }
    }

    /// The song starts from `seconds`: the movement goes with it, and no control is still gliding.
    func restart(at seconds: Double) { core.restart(at: max(seconds, 0)) }
    func releaseAll() { core.mail.pointee.releases += 1 }

    func startNote(_ note: UInt8, velocity: UInt8) { midi(0x90, note, velocity) }
    func stopNote(_ note: UInt8) { midi(0x80, note, 0) }
    private func midi(_ status: UInt8, _ a: UInt8, _ b: UInt8) {
        let bytes = [status, a, b]
        send?(AUEventSampleTimeImmediate, 0, bytes.count, bytes)
    }

    // MARK: For the screen

    /// Whether the level and the wave are kept up to date; off, they cost nothing.
    var isWatched: Bool {
        get { core.mail.pointee.isWatched }
        set { core.mail.pointee.isWatched = newValue }
    }
    /// How loud the instrument is right now, before its fader.
    var peak: Float { core.mail.pointee.peak }
    /// The latest samples, oldest first.
    func wave(_ count: Int) -> [Float] { core.mail.pointee.latest(count) }
}
