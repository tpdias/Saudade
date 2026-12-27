import Accelerate
import AVFoundation
import XCTest
@testable import LofiBossa

/// The part that shapes an instrument's sound, on its own: buffers in, buffers out.
final class SoundEngineTests: XCTestCase {
    private var mail: UnsafeMutablePointer<StripMailbox>!
    private var engine: SoundEngine!

    override func setUp() {
        mail = .allocate(capacity: 1)
        mail.initialize(to: StripMailbox())
        engine = SoundEngine(sampleRate: 44100, mail: mail)
    }

    override func tearDown() {
        engine.deallocate()
        mail.pointee.scope.deallocate()
        mail.deallocate()
    }

    private func aim(_ values: [SoundControl: Double], for id: TrackID = .piano) {
        mail.pointee.target = StripTarget(SoundValues(values), for: id, level: 0, synthLevel: 0, beat: 0.5)
    }

    /// `seconds` of a quiet 440 Hz tone (or silence) through the engine, 512 samples at a time.
    @discardableResult
    private func run(_ seconds: Double, tone: Float = 0, eachBuffer: (Int) -> Void = { _ in }) -> (left: [Float], right: [Float], changed: Bool) {
        var l: [Float] = [], r: [Float] = [], changed = false
        for b in 0..<Int(seconds * 44100 / 512) {
            eachBuffer(b)
            var x = (0..<512).map { tone * sin(2 * .pi * 440 * Float(b * 512 + $0) / 44100) }, y = x
            engine.readMail()
            changed = engine.render(&x, &y, 512) || changed
            l += x; r += y
        }
        return (l, r, changed)
    }

    private func rms(_ x: some Collection<Float>) -> Float { (x.reduce(0) { $0 + $1 * $1 } / Float(max(x.count, 1))).squareRoot() }
    private func steepest(_ x: [Float]) -> Float { zip(x, x.dropFirst()).reduce(0) { max($0, abs($1.0 - $1.1)) } }

    func testNothingShapedLeavesEverySampleAlone() {
        engine.midi(0x90, 60, 100)
        let out = run(0.5, tone: 0.3)
        XCTAssertFalse(out.changed)
        XCTAssertEqual(out.left, (0..<out.left.count).map { 0.3 * sin(2 * .pi * 440 * Float($0) / 44100) })
    }

    func testGoingBackToNeutralLeavesTheSoundAloneAgain() {
        aim([.blend: 0.5, .low: 6, .shimmer: 0.5, .tremble: 0.5, .width: 0.5, .punch: 0.5, .start: 0.5, .fade: -0.5])
        XCTAssertTrue(run(0.5, tone: 0.3).changed)
        aim([:])
        run(1, tone: 0.3)
        XCTAssertFalse(run(0.2, tone: 0.3).changed)
    }

    func testEveryControlIsHeard() {
        engine.midi(0x90, 60, 100)
        let plain = run(0.5, tone: 0.3)
        let settings: [SoundControl: [SoundControl: Double]] = [
            .blend: [.blend: 0.5], .shape: [.blend: 0.5, .shape: 1], .octave: [.blend: 0.5, .octave: 1],
            .thickness: [.blend: 0.5, .thickness: 1], .low: [.low: 9], .lowPlace: [.low: 9, .lowPlace: 1],
            .middle: [.middle: 9], .middlePlace: [.middle: 9, .middlePlace: 1], .high: [.high: 9], .highPlace: [.high: 9, .highPlace: 0],
            .start: [.start: 0.8], .fade: [.fade: 0.8], .punch: [.punch: 1], .shimmer: [.shimmer: 1], .tremble: [.tremble: 1],
            .speed: [.tremble: 1, .speed: 1], .onBeat: [.tremble: 1, .onBeat: 0], .width: [.width: 1]
        ]
        var seen: [[Float]] = [plain.left]
        for control in SoundControl.allCases {
            aim(settings[control]!)
            mail.pointee.restarts += 1
            engine.readMail()
            engine.midi(0x90, 60, 100)
            let out = run(0.5, tone: 0.3).left
            XCTAssertFalse(seen.contains(out), "\(control) changes nothing")
            XCTAssertTrue(out.allSatisfy(\.isFinite), "\(control)")
            seen.append(out)
        }
    }

    func testTheSynthPlaysTheRightNoteAndStops() {
        aim([.blend: 1])
        engine.readMail()
        for (note, hz) in [(57, 220.0), (69, 440), (81, 880)] {
            mail.pointee.restarts += 1
            engine.readMail()
            engine.midi(0x90, UInt8(note), 100)
            let x = run(1).left
            let crossings = zip(x, x.dropFirst()).filter { $0.0 < 0 && $0.1 >= 0 }.count
            XCTAssertEqual(Double(crossings) * 44100 / Double(x.count), hz, accuracy: 3)
            engine.midi(0x80, UInt8(note), 0)
            run(1)
            XCTAssertEqual(rms(run(0.2).left), 0, "the note hangs")
        }
    }

    func testEveryWaveStaysClearOfFalseHighNotes() {
        // A sharp wave on a high note: any energy below the note itself is an overtone folded back.
        aim([.blend: 1, .shape: 1])
        mail.pointee.restarts += 1
        engine.readMail()
        engine.midi(0x90, 96, 100)      // 2093 Hz
        let x = Array(run(1.5).left.suffix(44100))
        func energy(_ hz: Double) -> Double {
            var re = 0.0, im = 0.0
            for (i, v) in x.enumerated() { let a = 2 * .pi * hz * Double(i) / 44100; re += Double(v) * cos(a); im += Double(v) * sin(a) }
            return (re * re + im * im).squareRoot()
        }
        let note = energy(2093)
        for hz in stride(from: 150.0, to: 1900, by: 50) { XCTAssertLessThan(energy(hz), note * 0.01, "\(hz) Hz") }
    }

    func testManyNotesAtOnceDontClip() {
        aim([.blend: 1, .shape: 0.6, .thickness: 1])
        mail.pointee.restarts += 1
        engine.readMail()
        for note in 48..<62 { engine.midi(0x90, UInt8(note), 100) }
        XCTAssertLessThan(run(1).left.map(abs).max()!, 1)
    }

    /// Dragging every control about as fast as a hand can must not click. A click is a jump between
    /// two samples far steeper than the sound itself.
    func testFastDragsDontClick() {
        let ends: [[SoundControl: Double]] = [
            [.blend: 1, .shape: 0], [.blend: 0], [.low: 8, .high: -8], [.width: 1], [.tremble: 1, .speed: 0], [.tremble: 1, .speed: 1],
            [.shimmer: 1], [.blend: 0.5, .thickness: 1], [.middle: 8, .middlePlace: 0], [.middle: 8, .middlePlace: 1], [.fade: 1], [:]
        ]
        engine.midi(0x90, 69, 90)
        var steady: Float = 0
        for values in ends { aim(values); run(0.3, tone: 0.2); steady = max(steady, steepest(run(0.3, tone: 0.2).left)) }
        // Whole runs start their tone at zero, so only what happens inside one is compared.
        let dragged = run(3, tone: 0.2) { b in if b % 4 == 0 { self.aim(ends[b / 4 % ends.count]) } }
        XCTAssertLessThan(steepest(dragged.left), steady * 1.6)
        XCTAssertLessThan(steepest(dragged.right), steady * 1.6)
    }

    func testAShortFadeClosesAfterTheNoteAndASlowStartSwells() {
        aim([.fade: -1])
        mail.pointee.restarts += 1
        engine.readMail()
        engine.midi(0x90, 60, 100)
        XCTAssertGreaterThan(rms(run(0.3, tone: 0.3).left), 0.2, "held notes are untouched")
        engine.midi(0x80, 60, 0)
        run(0.2, tone: 0.3)
        XCTAssertLessThan(rms(run(0.1, tone: 0.3).left), 0.001)

        aim([.start: 0.8])
        mail.pointee.restarts += 1
        engine.readMail()
        engine.midi(0x90, 60, 100)
        let first = rms(run(0.05, tone: 0.3).left)
        run(1.5, tone: 0.3)
        XCTAssertLessThan(first, rms(run(0.05, tone: 0.3).left) * 0.35)
        // A chord's notes come one after another at the same moment: they are one start.
        engine.midi(0x90, 64, 100); engine.midi(0x90, 67, 100)
        XCTAssertEqual(rms(run(0.03, tone: 0.3).left), 0.106, accuracy: 0.05, "the note already held dips by its share")
    }

    func testALongFadeRingsOnAndDiesAway() {
        aim([.fade: 1])
        mail.pointee.restarts += 1
        run(0.5, tone: 0.3)
        let ringing = rms(run(0.2).left)
        XCTAssertGreaterThan(ringing, 0.01)
        run(4)
        XCTAssertLessThan(rms(run(0.2).left), ringing * 0.02)
    }

    func testWidthVanishesInMono() {
        aim([.width: 1])
        mail.pointee.restarts += 1
        let out = run(0.5, tone: 0.3)
        XCTAssertGreaterThan(rms(zip(out.left, out.right).map { $0 - $1 }), 0.02, "no wider")
        let plain = (0..<out.left.count).map { 0.3 * sin(2 * .pi * 440 * Float($0) / 44100) }
        XCTAssertLessThan(rms(zip(zip(out.left, out.right), plain).map { ($0.0 + $0.1) / 2 - $1 }), 0.001)
    }

    func testEachDrumMakesASoundOfItsOwn() {
        aim([.blend: 1], for: .drums)
        var peaks: [UInt8: Float] = [:]
        for note: UInt8 in [36, 38, 42, 46, 49, 45, 37, 75] {
            mail.pointee.restarts += 1
            engine.readMail()
            engine.midi(0x90, note, 110)
            let x = run(1.5).left
            peaks[note] = x.map(abs).max()!
            XCTAssertGreaterThan(peaks[note]!, 0.02, "drum \(note)")
            XCTAssertLessThan(rms(x.suffix(2000)), 0.002, "drum \(note) rings on")
        }
        XCTAssertGreaterThan(peaks[36]!, peaks[42]!, "the kick is bigger than the hat")
    }

    func testTheMeterAndTheWaveFollowTheSoundOnlyWhenWatched() {
        run(0.2, tone: 0.3)
        XCTAssertEqual(mail.pointee.peak, 0)
        mail.pointee.isWatched = true
        run(0.2, tone: 0.3)
        XCTAssertEqual(mail.pointee.peak, 0.3, accuracy: 0.01)
        XCTAssertEqual(mail.pointee.latest(1024).map(abs).max()!, 0.3, accuracy: 0.01)
        run(1)
        XCTAssertLessThan(mail.pointee.peak, 0.001)
    }

    func testTheToneCurveIsWhatIsHeard() {
        XCTAssertEqual(ToneBand(0, gain: 6, hz: 200).gain(at: 20), 6, accuracy: 0.2)
        XCTAssertEqual(ToneBand(0, gain: 6, hz: 200).gain(at: 8000), 0, accuracy: 0.1)
        XCTAssertEqual(ToneBand(1, gain: -9, hz: 440).gain(at: 440), -9, accuracy: 0.05)
        XCTAssertEqual(ToneBand(2, gain: 6, hz: 4000).gain(at: 18000), 6, accuracy: 0.4)
        XCTAssertEqual(ToneBand(2, gain: 6, hz: 4000).gain(at: 100), 0, accuracy: 0.1)
        aim([.middle: -9, .middlePlace: log(440.0 / 300) / log(3400.0 / 300)])
        mail.pointee.restarts += 1
        run(0.3, tone: 0.3)
        XCTAssertEqual(20 * log10(rms(run(0.3, tone: 0.3).left) / (0.3 / Float(2).squareRoot())), -9, accuracy: 0.3)
    }

    /// The engine packs its events tightly: the last note may be the last thing there is to read.
    func testANoteAtTheVeryEndOfMemoryIsReadNoFurther() throws {
        let page = Int(getpagesize()), size = MemoryLayout<AUMIDIEvent>.stride
        let memory = try XCTUnwrap(mmap(nil, 2 * page, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0))
        defer { munmap(memory, 2 * page) }
        XCTAssertEqual(mprotect(memory + page, page, PROT_NONE), 0)
        let note = (memory + page - size).bindMemory(to: AUMIDIEvent.self, capacity: 1)
        note.pointee.next = nil
        note.pointee.eventSampleTime = 100
        note.pointee.eventType = .MIDI
        note.pointee.length = 3
        note.pointee.data = (0x90, 69, 110)

        let strip = SoundStrip()
        strip.isWatched = true
        strip.target.blend = 1
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)), frameCapacity: 4096))
        buffer.frameLength = 4096
        var flags = AudioUnitRenderActionFlags(), time = AudioTimeStamp()
        time.mFlags = .sampleTimeValid
        let events = UnsafeRawPointer(note).assumingMemoryBound(to: AURenderEvent.self)
        let status = strip.node.auAudioUnit.internalRenderBlock(&flags, &time, 4096, 0, buffer.mutableAudioBufferList, events) { _, _, _, _, _ in noErr }
        XCTAssertEqual(status, noErr)
        let heard = (0..<4096).map { abs(buffer.floatChannelData![0][$0]) }
        XCTAssertEqual(heard[..<100].max(), 0)
        XCTAssertGreaterThan(heard[100...].max()!, 0.001)
    }
}

/// The saved settings, the Character pad and the ready-made sounds.
final class TrackSoundTests: XCTestCase {
    func testEachInstrumentHasSixSoundsAtTheirSpots() {
        for id in TrackID.allCases {
            let sounds = ReadyMadeSound.all(for: id)
            XCTAssertEqual(sounds.count, 6)
            XCTAssertEqual(Set(sounds.map(\.name)).count, 6)
            XCTAssertEqual(sounds[0].name, "Natural")
            XCTAssertEqual(sounds[0].values, SoundValues(), "Natural is the recording as it is")
            for sound in sounds {
                XCTAssertEqual(ReadyMadeSound.values(at: sound.spot, for: id), sound.values)
                XCTAssertEqual(TrackSound(sound).readyMade(for: id), sound)
            }
        }
    }

    func testEveryBandSoundHasASoundOfItsOwnForEachInstrument() {
        for id in TrackID.allCases {
            let names = BandSound.all.map { $0.parts[id] ?? "" }
            XCTAssertEqual(Set(names), Set(ReadyMadeSound.all(for: id).map(\.name)), "\(id): each of the six is used once")
            XCTAssertNil(BandSound.all[0].sound(for: id), "Natural is as recorded")
            for band in BandSound.all.dropFirst() { XCTAssertEqual(band.sound(for: id)?.readyMade(for: id)?.name, band.parts[id]) }
        }
    }

    func testThePadIsSmooth() {
        for id in TrackID.allCases {
            var last: SoundValues?
            for step in 0...200 {
                let values = ReadyMadeSound.values(at: .init(x: Double(step) / 200, y: 0.5), for: id)
                if let last {
                    for control in SoundControl.allCases {
                        let span = control.range.upperBound - control.range.lowerBound
                        XCTAssertLessThan(abs(values[control] - last[control]) / span, 0.05, "\(id) \(control) jumps")
                    }
                }
                last = values
            }
        }
    }

    func testAControlSetByHandStaysWhileThePadMoves() {
        var sound = TrackSound()
        sound[.blend] = 0.42
        sound.pad = .init(x: 0.8, y: 0.2)
        XCTAssertEqual(sound.values(for: .piano)[.blend], 0.42)
        XCTAssertNotEqual(sound.values(for: .piano)[.thickness], 0)
        XCTAssertNil(sound.readyMade(for: .piano))
        sound[.blend] = nil
        XCTAssertEqual(sound.values(for: .piano)[.blend], 0.85)
        XCTAssertEqual(sound.readyMade(for: .piano)?.name, "Soft Synth")
    }

    func testTonalInstrumentsMoveByWholeOctaves() {
        var sound = TrackSound()
        sound[.octave] = 0.6
        XCTAssertEqual(sound.values(for: .piano)[.octave], 1)
        XCTAssertEqual(sound.values(for: .drums)[.octave], 0.6)
    }

    func testImpossibleValuesAreCaught() {
        var values = SoundValues()
        values[.blend] = 7; values[.low] = -.infinity; values[.shape] = .nan
        XCTAssertEqual(values[.blend], 1)
        XCTAssertEqual(values[.low], 0)
        XCTAssertEqual(values[.shape], 0)
    }

    func testTheMovementFollowsTheBeatOrIsFree() {
        XCTAssertEqual(SoundValues([.speed: 0]).movementRate(beat: 0.5), 0.5)       // once a bar at 120
        XCTAssertEqual(SoundValues([.speed: 1]).movementRate(beat: 0.5), 4)         // eighths
        XCTAssertEqual(SoundValues([.speed: 1, .onBeat: 0]).movementRate(beat: 0.5), 8, accuracy: 0.001)
    }

    func testTheSoundIsSavedAndOldSongsHaveNone() throws {
        var track = Track(id: .piano, instrument: "Grand Piano")
        XCTAssertNil(try JSONDecoder().decode(Track.self, from: JSONEncoder().encode(track)).sound)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(track), as: UTF8.self).contains("sound"), "an untouched track is saved as before")
        track.sound = TrackSound(pad: .init(x: 0.3, y: 0.4))
        track.sound?[.shape] = 0.7
        track.effects.echoBeats = 0.75
        XCTAssertEqual(try JSONDecoder().decode(Track.self, from: JSONEncoder().encode(track)), track)
        // A control this version doesn't know, from a later one, is kept and does nothing.
        let later = Data(#"{"id":"piano","instrument":"Grand Piano","sound":{"byHand":{"sparkle":1}}}"#.utf8)
        let sound = try XCTUnwrap(JSONDecoder().decode(Track.self, from: later).sound)
        XCTAssertEqual(sound.values(for: .piano), SoundValues())
    }

    func testTheEchoTimeIsNoEffectByItself() {
        XCTAssertTrue(TrackEffects(echoBeats: 1).isNeutral)
        XCTAssertFalse(TrackEffects(echo: 0.1).isNeutral)
    }
}

/// Shaped songs through the whole audio engine: playing, exports, stems, MIDI.
final class ShapedSongTests: XCTestCase {
    private func song(_ sounds: [TrackID: TrackSound] = [:]) -> SongSnapshot {
        var song = SongSnapshot.empty(style: .lofi, length: 3)
        song.tempo = 100
        song.effects = MixEffects(warmth: 0, reverb: 0, vinyl: 0)
        for i in song.tracks.indices {
            let id = song.tracks[i].id
            song.tracks[i].effects = TrackEffects()
            song.tracks[i].volume = 0.4
            song.tracks[i].sound = sounds[id]
            let pitch = [.piano: 64, .guitar: 57, .bass: 40][id] ?? 36
            song.tracks[i].notes = (0..<5).map { Note(pitch: pitch + (id == .drums ? 0 : $0), start: Double($0) * 0.5, duration: 0.4, velocity: 90) }
        }
        return song
    }

    private func render(_ song: SongSnapshot, on audio: AudioEngine = AudioEngine()) throws -> [[Float]] {
        audio.load(song)
        audio.applyMix(of: song)
        return try audio.renderPCM(tail: 0.3, includeVinyl: false, restartsLiveEngine: false)
    }

    private func difference(_ a: [[Float]], _ b: [[Float]]) -> Float {
        zip(a.joined(), b.joined()).reduce(0) { max($0, abs($1.0 - $1.1)) }
    }
    private func rms(_ x: some Collection<Float>) -> Float { (x.reduce(0) { $0 + $1 * $1 } / Float(max(x.count, 1))).squareRoot() }

    private func named(_ name: String, _ id: TrackID) throws -> TrackSound {
        TrackSound(try XCTUnwrap(ReadyMadeSound.all(for: id).first { $0.name == name }))
    }

    func testNaturalSoundsExactlyLikeASongFromBeforeTheMixer() throws {
        let plain = try render(song())
        let natural = try render(song(Dictionary(uniqueKeysWithValues: TrackID.core.map { ($0, TrackSound()) })))
        XCTAssertGreaterThan(rms(plain[0]), 0.005)
        XCTAssertEqual(plain, natural)
    }

    func testTheBlendGoesFromTheInstrumentToTheSynth() throws {
        let renders = try [0, 0.5, 1].map { blend -> [[Float]] in
            var sound = TrackSound()
            sound[.blend] = blend
            return try render(song([.piano: sound]))
        }
        XCTAssertEqual(renders[0], try render(song()))
        XCTAssertGreaterThan(difference(renders[0], renders[1]), 0.005)
        XCTAssertGreaterThan(difference(renders[1], renders[2]), 0.005)
    }

    func testNoBandSoundClips() throws {
        for band in BandSound.all {
            let sounds = Dictionary(uniqueKeysWithValues: TrackID.allCases.compactMap { id in band.sound(for: id).map { (id, $0) } })
            let peak = try render(song(sounds)).joined().reduce(0) { max($0, abs($1)) }
            XCTAssertGreaterThan(peak, 0.01, band.name)
            XCTAssertLessThan(peak, 1, band.name)
        }
    }

    /// The words on the pad's edges say what is heard.
    func testThePadGoesFromRecordedToSynthAndFromSoftToBright() throws {
        for id in TrackID.allCases {
            let sounds = ReadyMadeSound.all(for: id)
            for (left, right) in [(1, 4), (0, 5), (1, 3), (3, 4), (2, 5)] {
                XCTAssertLessThan(sounds[left].values[.blend], sounds[right].values[.blend] + 1e-9, "\(id): \(sounds[left].name), \(sounds[right].name)")
            }
            /// How fast the wave moves for its size: more with more highs.
            let bright = try sounds.map { sound -> Float in
                var song = SongSnapshot.empty(style: .lofi, length: 3, tracks: [id])
                song.effects = MixEffects(warmth: 0, reverb: 0, vinyl: 0)
                song.tracks[0].effects = TrackEffects()
                song.tracks[0].sound = TrackSound(sound)
                let pitches: [TrackID: [Int]] = [.drums: [36, 42, 38, 42], .bass: [33, 40, 38, 45], .lead: [69, 72, 76, 74]]
                song.tracks[0].notes = (pitches[id] ?? [57, 60, 64, 67]).enumerated().map { Note(pitch: $1, start: Double($0) * 0.6, duration: 0.5, velocity: 85) }
                let x = try render(song)[0]
                return rms(zip(x, x.dropFirst()).map { $1 - $0 }) / rms(x)
            }
            print("BRIGHT", id, zip(sounds, bright).map { "\($0.name) \($1)" })
            guard ReadyMadeSound.getsBrighterUpward(id) else { continue }
            for (up, down) in [(0, 1), (2, 3), (5, 4)] {
                XCTAssertGreaterThan(bright[up], bright[down], "\(id): \(sounds[up].name) over \(sounds[down].name)")
            }
        }
    }

    func testShapingIsTheSameEveryTime() throws {
        let shaped = song([.piano: try named("Retro", .piano), .drums: try named("Machine", .drums), .bass: try named("Growl", .bass)])
        let audio = AudioEngine()
        let first = try render(shaped, on: audio)
        XCTAssertEqual(first, try render(shaped, on: audio), "a second export of the same song differs")
        XCTAssertLessThan(first.joined().map(abs).max()!, 1)
        // And taking the sounds away brings the plain song back.
        XCTAssertEqual(try render(song(), on: audio), try render(song()))
    }

    func testPlayingSoundsLikeTheExport() throws {
        var shaped = song([.piano: try named("Soft Synth", .piano), .bass: try named("Deep Synth", .bass)])
        for i in shaped.tracks.indices where shaped.tracks[i].id == .drums || shaped.tracks[i].id == .guitar { shaped.tracks[i].notes = [] }
        /// Two seconds from the first note on: how long the engine takes to start doesn't count.
        func music(_ x: [Float]) -> ArraySlice<Float>? {
            guard let first = x.firstIndex(where: { abs($0) > 0.001 }), x.count - first >= 88200 else { return nil }
            return x[first..<first + 88200]
        }
        let export = rms(try XCTUnwrap(music(render(shaped)[0])))
        let audio = AudioEngine()
        audio.load(shaped)
        audio.applyMix(of: shaped)
        let lock = NSLock()
        var heard: [Float] = []
        audio.outputNode.installTap(onBus: 0, bufferSize: 2048, format: nil) { buffer, _ in
            guard let data = buffer.floatChannelData?[0] else { return }
            lock.withLock { heard += UnsafeBufferPointer(start: data, count: Int(buffer.frameLength)) }
        }
        try audio.play()
        let deadline = Date.now.addingTimeInterval(15)
        while lock.withLock({ music(heard) }) == nil, Date.now < deadline { Thread.sleep(forTimeInterval: 0.1) }
        audio.stop()
        audio.outputNode.removeTap(onBus: 0)
        let live = rms(try XCTUnwrap(lock.withLock { music(heard) }, "nothing was heard"))
        XCTAssertEqual(20 * log10(live / export), 0, accuracy: 1)
    }

    func testStemsAddUpToTheSong() throws {
        let shaped = song([.piano: try named("Glass", .piano), .guitar: try named("Muted", .guitar), .drums: try named("Thump", .drums)])
        let mix = try render(shaped)
        var sum = [[Float]](repeating: [Float](repeating: 0, count: mix[0].count), count: 2)
        for track in shaped.tracks {
            var alone = shaped
            for i in alone.tracks.indices { alone.tracks[i].isMuted = alone.tracks[i].id != track.id }
            let stem = try render(alone)
            XCTAssertGreaterThan(rms(stem[0]), 0.0005, "\(track.id) is silent")
            for c in 0..<2 { for i in sum[c].indices { sum[c][i] += stem[c][i] } }
        }
        XCTAssertLessThan(difference(mix, sum), 0.002)
    }

    func testTheMIDIFileHasEachNoteOnce() throws {
        let shaped = song([.piano: try named("Retro", .piano)])
        let audio = AudioEngine()
        audio.load(shaped)
        let file = AVAudioSequencer()
        try file.load(from: audio.midiData(), options: [])
        var notes = 0
        for track in file.tracks {
            track.enumerateEvents(in: AVMakeBeatRange(0, AVMusicTimeStampEndOfTrack)) { event, _, _ in
                if event is AVMIDINoteEvent { notes += 1 }
            }
        }
        XCTAssertEqual(notes, shaped.tracks.reduce(0) { $0 + $1.notes.count })
    }

    func testAPreviewedNoteIsHeardInTheShapedSound() throws {
        var shaped = song()
        for i in shaped.tracks.indices { shaped.tracks[i].notes = [] }
        shaped.tracks[0].sound = TrackSound()
        shaped.tracks[0].sound?[.blend] = 1
        let audio = AudioEngine()
        audio.load(shaped)
        audio.applyMix(of: shaped)
        let strip = try XCTUnwrap(audio.strip(for: .piano))
        strip.isWatched = true
        try audio.start()
        audio.preview(pitch: 69, velocity: 100, track: .piano)
        Thread.sleep(forTimeInterval: 0.25)
        XCTAssertGreaterThan(strip.peak, 0.01)
    }

    func testTheRadioKeepsAShapedSound() async throws {
        let plain = try await RadioRenderer().render(song(), tail: 0.2)
        let shaped = try await RadioRenderer().render(song([.piano: try named("Retro", .piano)]), tail: 0.2)
        XCTAssertGreaterThan(difference(plain, shaped), 0.005)
    }
}

/// Picking a ready-made sound changes the character, not the loudness, on the Mac's bank and on
/// the iPhone's. Loudness is measured the way broadcasters do (ITU-R BS.1770 weighting).
final class SoundLevelTests: XCTestCase {
    func testEveryInstrumentOfBothBanksWasMeasured() {
        for bank in [AudioEngine.defaultSoundBank, BundledSoundBankTests.bank] {
            for id in TrackID.allCases {
                for option in id.instruments {
                    XCTAssertEqual(SoundLevels.readyMade(id, program: option.program, in: bank).count, 6, "\(id) \(option.name)")
                }
            }
        }
    }

    func testReadyMadeSoundsAreAsLoudAsNaturalOnTheMac() throws { try check(AudioEngine.defaultSoundBank) }
    func testReadyMadeSoundsAreAsLoudAsNaturalOnThePhone() throws { try check(BundledSoundBankTests.bank) }

    /// The instruments the two styles start with; the others come from the same measurement.
    /// Each instrument is rendered on an engine of its own, several at once. With that many at once
    /// Apple's sampler now and then starts a note late, even with no sound set, so a level that is
    /// off is measured again with nothing else rendering, and that one counts.
    private func check(_ bank: URL?) throws {
        let parts = TrackID.allCases.flatMap { id in
            Set(MusicStyle.allCases.compactMap { $0.defaultInstruments[id] }).map { (id: id, instrument: $0) }
        }
        var levels = [Result<[Double], Error>](repeating: .success([]), count: parts.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: parts.count) { i in
            let audio = AudioEngine(soundBank: bank)
            let measured = Result {
                try ReadyMadeSound.all(for: parts[i].id).map { try loudness(parts[i].id, parts[i].instrument, TrackSound($0), audio) }
            }
            lock.withLock { levels[i] = measured }
        }
        for (part, measured) in zip(parts, levels) {
            let measured = try measured.get()
            let sounds = ReadyMadeSound.all(for: part.id)
            for (sound, level) in zip(sounds, measured) {
                var level = level, natural = measured[0]
                if abs(level - natural) > 1.5 {
                    let audio = AudioEngine(soundBank: bank)
                    natural = try loudness(part.id, part.instrument, TrackSound(sounds[0]), audio)
                    level = try loudness(part.id, part.instrument, TrackSound(sound), audio)
                }
                XCTAssertEqual(level, natural, accuracy: 1.5, "\(part.instrument): \(sound.name)")
            }
        }
    }

    private func loudness(_ id: TrackID, _ instrument: String, _ sound: TrackSound, _ audio: AudioEngine) throws -> Double {
        var song = SongSnapshot.empty(style: .lofi, length: 2.5, tracks: [id])
        song.tempo = 90
        song.effects = MixEffects(warmth: 0, reverb: 0, vinyl: 0)
        song.tracks[0].effects = TrackEffects()
        song.tracks[0].instrument = instrument
        song.tracks[0].volume = 0.25
        song.tracks[0].notes = phrase(id)
        song.tracks[0].sound = sound
        audio.load(song)
        audio.applyMix(of: song)
        let channels = try audio.renderPCM(tail: 0.5, includeVinyl: false, restartsLiveEngine: false)
        var weighting = try XCTUnwrap(vDSP.Biquad(
            coefficients: [1.5308412300498355, -2.6509799951536985, 1.1690790799210682, -1.6636551132560204, 0.7125954280732254,
                           1, -2, 1, -1.9891696736297957, 0.9891990357870394],
            channelCount: 1, sectionCount: 2, ofType: Float.self))
        var sum = 0.0
        for channel in channels { sum += Double(vDSP.meanSquare(weighting.apply(input: channel + [Float](repeating: 0, count: 100)))) }
        return 10 * log10(sum + 1e-12)
    }

    /// Four beats in the instrument's own range.
    private func phrase(_ id: TrackID) -> [Note] {
        func line(_ chords: [[Int]], _ velocity: Int) -> [Note] {
            chords.enumerated().flatMap { i, chord in
                chord.map { Note(pitch: $0, start: Double(i) * 0.6, duration: 0.5, velocity: velocity) }
            }
        }
        switch id {
        case .drums:
            return line([[36, 42], [38, 42], [36, 42], [38, 42]], 95)
                + (0..<4).map { Note(pitch: 42, start: Double($0) * 0.6 + 0.3, duration: 0.1, velocity: 70) }
        case .bass: return line([[33], [40], [38], [45]], 90)
        case .lead: return line([[69], [72], [76], [74]], 85)
        case .vibes: return line([[69, 64], [72, 67], [76, 71], [79, 74]], 80)
        // A pad needs a moment to swell.
        case .keys: return [[57, 60, 64, 67], [50, 57, 60, 65]].enumerated().flatMap { i, chord in
                chord.map { Note(pitch: $0, start: Double(i) * 1.2, duration: 1, velocity: 75) }
            }
        default: return line([[57, 60, 64, 67], [50, 57, 60, 65], [55, 59, 62, 65], [48, 55, 59, 64]], 75)
        }
    }
}
