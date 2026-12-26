import AVFoundation
import XCTest
@testable import LofiBossa

final class AudioEngineTests: XCTestCase {
    /// On macOS 27.2, changing an AVAudioSequencer that already had tracks (removeTrack, or
    /// clearEvents) never returns. That froze the app on the second version of any project and
    /// plausibly caused its random crashes. Loading must therefore build a fresh sequencer each
    /// time. The loads run off the main thread so a regression fails by timeout instead of
    /// hanging the test run.
    func testLoadingSeveralSongsInARowDoesNotHang() {
        let finished = expectation(description: "five loads")
        DispatchQueue.global().async {
            let audio = AudioEngine()
            var song = SongSnapshot.empty(style: .bossa, length: 20)
            for i in 0..<song.tracks.count {
                song.tracks[i].notes = (0..<8).map { Note(pitch: 48 + $0, start: Double($0), duration: 0.5, velocity: 90) }
            }
            for _ in 0..<5 { audio.load(song) }
            finished.fulfill()
        }
        wait(for: [finished], timeout: 20)
    }

    /// CoreAudio aborts the whole app (CAVerboseAbort) when two samplers load a sound bank at the
    /// same moment on different threads, as when the Radio renders a stretch while a song opens.
    /// A regression crashes the test run, usually within a few rounds.
    func testTwoEnginesCanLoadInstrumentsAtOnce() {
        let engines = [AudioEngine(), AudioEngine()]
        DispatchQueue.concurrentPerform(iterations: engines.count) { i in
            for round in 0..<60 {
                for id in TrackID.allCases {
                    let names = id.instruments
                    engines[i].setInstrument(id.program(for: names[(round + i) % names.count].name), for: id)
                }
            }
        }
    }

    /// Live playback must actually make sound. A second sequencer on the engine (created before
    /// the first song was loaded) once left it silent while transport, position and offline
    /// renders all looked fine, so this listens to the output instead of trusting `isPlaying`.
    func testLivePlaybackIsAudible() throws {
        let audio = AudioEngine()
        var song = SongSnapshot.empty(style: .bossa, length: 20)
        for i in 0..<song.tracks.count {
            song.tracks[i].notes = (0..<8).map { Note(pitch: 48 + $0, start: Double($0) * 0.5, duration: 0.4, velocity: 90) }
        }
        audio.load(song)
        var peak: Float = 0
        audio.outputNode.installTap(onBus: 0, bufferSize: 2048, format: nil) { buffer, _ in
            guard let data = buffer.floatChannelData?[0] else { return }
            for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(data[i])) }
        }
        try audio.play()
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(audio.engine.deviceVolume, 0, "the tests are heard through the speakers")
        audio.stop()
        XCTAssertGreaterThan(peak, 0.01, "the song played but nothing came out")
    }

    func testPlayingAfterReloadingASongIsAudible() throws {
        let audio = AudioEngine()
        var song = SongSnapshot.empty(style: .bossa, length: 20)
        for i in 0..<song.tracks.count {
            song.tracks[i].notes = (0..<8).map { Note(pitch: 48 + $0, start: Double($0) * 0.5, duration: 0.4, velocity: 90) }
        }
        var peak: Float = 0
        audio.outputNode.installTap(onBus: 0, bufferSize: 2048, format: nil) { buffer, _ in
            guard let data = buffer.floatChannelData?[0] else { return }
            for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(data[i])) }
        }
        audio.load(song)
        for t in song.tracks { audio.setInstrument(t.id.program(for: t.instrument), for: t.id); audio.setVolume(0.7, for: t.id); audio.apply(t.effects, for: t.id) }
        try audio.play()
        Thread.sleep(forTimeInterval: 0.3)
        peak = 0
        Thread.sleep(forTimeInterval: 0.5)
        let first = peak
        audio.load(song)          // switching version while playing
        for t in song.tracks { audio.setInstrument(t.id.program(for: t.instrument), for: t.id); audio.setVolume(0.7, for: t.id); audio.apply(t.effects, for: t.id) }
        try audio.play()
        Thread.sleep(forTimeInterval: 0.3)
        peak = 0
        Thread.sleep(forTimeInterval: 1.5)
        audio.stop()
        // Compared with the same song before the reload, not with a fixed level: these low notes
        // on the real instruments are quiet, and this test once passed only because a reload
        // swapped them for the samplers' loud default tone (see testReloadingWhilePlayingKeepsTheInstrument).
        XCTAssertGreaterThan(first, 0.0005)
        XCTAssertGreaterThan(peak, first * 0.5, "silent after reloading a song")
    }

    /// The vinyl is part of the song: heard while it plays, silent when it is stopped.
    // MARK: Instruments survive an engine restart

    private func pianoSong() -> SongSnapshot {
        var song = SongSnapshot.empty(style: .lofi, length: 30)
        let i = song.tracks.firstIndex { $0.id == .piano }!
        song.tracks[i].notes = (0..<60).map { Note(pitch: 60 + $0 % 7, start: Double($0) * 0.5, duration: 0.4, velocity: 90) }
        return song
    }

    private func pianoEngine() -> AudioEngine {
        let audio = AudioEngine()
        audio.load(pianoSong())
        audio.setInstrument(TrackID.piano.program(for: "Electric Piano"), for: .piano)
        audio.setVolume(0.7, for: .piano)
        audio.apply(MixEffects(warmth: 0.6, reverb: 0.3, vinyl: 0))   // no vinyl: its random pops skew levels
        return audio
    }

    /// Loudness (the loudest 2048-frame RMS) of the output over `seconds`.
    private func level(_ audio: AudioEngine, _ seconds: Double) -> Float {
        var level: Float = 0
        audio.outputNode.installTap(onBus: 0, bufferSize: 2048, format: nil) { buffer, _ in
            guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += data[i] * data[i] }
            level = max(level, (sum / Float(buffer.frameLength)).squareRoot())
        }
        Thread.sleep(forTimeInterval: seconds)
        audio.outputNode.removeTap(onBus: 0)
        return level
    }

    /// Reloading the song while it plays (adding a track, a rewrite, undo, a version switch)
    /// restarts the engine, which reset every sampler to its default sine tone: the piano came
    /// back about three times louder and stayed that way until the app restarted.
    func testReloadingWhilePlayingKeepsTheInstrument() throws {
        let audio = pianoEngine()
        try audio.play()
        Thread.sleep(forTimeInterval: 0.3)
        let before = level(audio, 1.5)
        audio.load(pianoSong())
        try audio.play()
        Thread.sleep(forTimeInterval: 0.3)
        let after = level(audio, 1.5)
        audio.stop()
        XCTAssertGreaterThan(before, 0.005)
        XCTAssertEqual(after, before, accuracy: before * 0.25, "the piano changed after reloading the song")
    }

    /// Picking an instrument while the song plays loads the bank into a running sampler, which once
    /// left playback silent: the song must go on, in the new sound, now and after a reload.
    func testChangingTheInstrumentWhilePlayingIsHeard() throws {
        for name in ["Grand Piano", "Vibraphone"] {
            let program = TrackID.piano.program(for: name)
            XCTAssertNotEqual(program, TrackID.piano.program(for: "Electric Piano"), name)
            let reference = pianoEngine()
            reference.setInstrument(program, for: .piano)
            try reference.play()
            Thread.sleep(forTimeInterval: 0.3)
            let wanted = level(reference, 2)
            reference.stop()

            let audio = pianoEngine()
            try audio.play()
            Thread.sleep(forTimeInterval: 0.8)
            audio.setInstrument(program, for: .piano)
            Thread.sleep(forTimeInterval: 0.3)
            let changed = level(audio, 2)
            audio.stop()
            try audio.play()
            Thread.sleep(forTimeInterval: 0.3)
            let resumed = level(audio, 2)
            // A version with another instrument: the song reloads, then the bank does, then it plays.
            audio.setInstrument(TrackID.piano.program(for: "Electric Piano"), for: .piano)
            audio.load(pianoSong())
            audio.setInstrument(program, for: .piano)
            try audio.play()
            Thread.sleep(forTimeInterval: 0.3)
            let reloaded = level(audio, 2)
            audio.stop()
            let levels = "\(name): wanted \(wanted), changed \(changed), resumed \(resumed), reloaded \(reloaded)"
            XCTContext.runActivity(named: levels) { _ in }
            XCTAssertGreaterThan(wanted, 0.003, levels)
            XCTAssertEqual(changed, wanted, accuracy: wanted * 0.3, "picked while playing. \(levels)")
            XCTAssertEqual(resumed, wanted, accuracy: wanted * 0.3, "after pause and play. \(levels)")
            XCTAssertEqual(reloaded, wanted, accuracy: wanted * 0.3, "after a reload. \(levels)")
        }
    }

    /// The same reset hit exports: every export after the first (or after playing) was the sine.
    func testExportingTwiceSoundsTheSame() throws {
        let audio = pianoEngine()
        let dir = FileManager.default.temporaryDirectory
        let first = dir.appendingPathComponent("lfb-export-1-\(UUID()).wav")
        let second = dir.appendingPathComponent("lfb-export-2-\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: first); try? FileManager.default.removeItem(at: second) }
        try audio.export(to: first, format: .wav, range: 0...4)
        try audio.export(to: second, format: .wav, range: 0...4)
        func rms(_ url: URL) throws -> Float {
            let file = try AVAudioFile(forReading: url)
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
            try file.read(into: buffer)
            let data = buffer.floatChannelData![0]
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += data[i] * data[i] }
            return (sum / Float(max(buffer.frameLength, 1))).squareRoot()
        }
        let a = try rms(first), b = try rms(second)
        XCTAssertGreaterThan(a, 0.001)
        XCTAssertEqual(b, a, accuracy: a * 0.1, "the second export sounded different from the first")
    }

    func testVinylOnlyPlaysWhileTheSongPlays() throws {
        let audio = AudioEngine()
        audio.apply(MixEffects(warmth: 0, reverb: 0, vinyl: 1))
        audio.load(SongSnapshot.empty(style: .lofi, length: 10))   // no notes: only vinyl can make sound
        func peak(_ seconds: Double) -> Float {
            var peak: Float = 0
            audio.outputNode.installTap(onBus: 0, bufferSize: 2048, format: nil) { buffer, _ in
                guard let data = buffer.floatChannelData?[0] else { return }
                for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(data[i])) }
            }
            Thread.sleep(forTimeInterval: seconds)
            audio.outputNode.removeTap(onBus: 0)
            return peak
        }
        try audio.start()
        XCTAssertEqual(peak(0.6), 0, accuracy: 0.0001, "vinyl is audible before play")
        try audio.play()
        XCTAssertGreaterThan(peak(0.8), 0.001, "no vinyl while playing")
        audio.stop()
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertEqual(peak(0.6), 0, accuracy: 0.0001, "vinyl keeps playing after stop")
    }
}

/// The "Tape" knobs: wobble and pump are written into the song's MIDI, tape is the master EQ
/// and saturation.
final class TapeChainTests: XCTestCase {
    /// Four bars at 90 BPM: a kick on every beat and a held chord on the keys and bass.
    private func song(_ effects: MixEffects) -> SongSnapshot {
        var song = SongSnapshot.empty(style: .lofi, length: 8)
        song.tempo = 90
        song.effects = effects
        for i in song.tracks.indices {
            if song.tracks[i].id == .drums {
                song.tracks[i].notes = (0..<12).map { Note(pitch: 36, start: Double($0) * 2 / 3, duration: 0.1, velocity: 110) }
            } else {
                song.tracks[i].notes = [Note(pitch: 48 + 7 * i, start: 0, duration: 7.5, velocity: 100)]
            }
        }
        return song
    }

    private func engine(for song: SongSnapshot) -> AudioEngine {
        let audio = AudioEngine()
        for t in song.tracks {
            audio.setInstrument(t.id.program(for: t.instrument), for: t.id)
            audio.setVolume(0.8, for: t.id)
            audio.apply(t.effects, for: t.id)
        }
        audio.apply(song.effects)
        audio.load(song)
        return audio
    }

    func testBendsAndExpressionOnlyWhenTheirKnobIsUp() {
        let none = engine(for: song(MixEffects(wobble: 0, pump: 0, tape: 1))).tapeEventCounts()
        XCTAssertEqual(none.bends, 0)
        XCTAssertEqual(none.expression, 0)

        let wobble = engine(for: song(MixEffects(wobble: 0.5, pump: 0))).tapeEventCounts()
        XCTAssertGreaterThan(wobble.bends, 100)
        XCTAssertEqual(wobble.expression, 0)

        let pump = engine(for: song(MixEffects(wobble: 0, pump: 0.5))).tapeEventCounts()
        XCTAssertEqual(pump.bends, 0)
        XCTAssertGreaterThan(pump.expression, 12)
    }

    func testCurvesStayInRange() {
        let bends = AudioEngine.wobbleCurve(amount: 1, seconds: 30)
        let maxOffset = bends.map { abs($0.value - 8192) }.max() ?? 0
        XCTAssertGreaterThan(maxOffset, 400)                         // about 15 cents is ~614
        XCTAssertLessThanOrEqual(maxOffset, 620)
        XCTAssertEqual(bends.last?.value, 8192, "the bend ends back at centre")
        XCTAssertTrue(AudioEngine.wobbleCurve(amount: 0, seconds: 30).isEmpty)

        let pump = AudioEngine.pumpCurve(amount: 1, snapshot: song(MixEffects()))
        XCTAssertEqual(pump.map(\.value).min(), 64)                  // the deepest dip, half way
        XCTAssertTrue(pump.allSatisfy { (0...127).contains($0.value) })
        XCTAssertEqual(pump.first?.time, 0, "the first dip lands on the first kick")
    }

    func testWobbleChangesTheRenderAndNothingClips() throws {
        let flat = try engine(for: song(MixEffects(warmth: 0.6, reverb: 0.3, vinyl: 0)))
            .renderPCM(tail: 0.5, includeVinyl: false)
        let taped = try engine(for: song(MixEffects(warmth: 0.6, reverb: 0.3, vinyl: 0, wobble: 1, pump: 1, tape: 1)))
            .renderPCM(tail: 0.5, includeVinyl: false)
        XCTAssertEqual(flat[0].count, taped[0].count)
        let peak = taped.flatMap { $0 }.map(abs).max() ?? 0
        XCTAssertGreaterThan(peak, 0.01, "the tape render is silent")
        XCTAssertLessThan(peak, 1, "the tape chain clips")
        var diff: Float = 0
        for i in stride(from: 0, to: flat[0].count, by: 7) { diff += abs(flat[0][i] - taped[0][i]) }
        XCTAssertGreaterThan(diff / Float(flat[0].count / 7), 0.001, "wobble, pump and tape changed nothing")

        let wobbleOnly = try engine(for: song(MixEffects(warmth: 0.6, reverb: 0.3, vinyl: 0, wobble: 1)))
            .renderPCM(tail: 0.5, includeVinyl: false)
        var wobbleDiff: Float = 0
        for i in stride(from: 0, to: flat[0].count, by: 7) { wobbleDiff += abs(flat[0][i] - wobbleOnly[0][i]) }
        XCTAssertGreaterThan(wobbleDiff, 0.5, "wobble alone changed nothing")
    }
}

/// Loud moments must not clip. GeneralUser GS (iPhone and iPad) once played a grand piano chord at
/// up to four times full scale, which was heard as a harsh burst.
final class LoudnessTests: XCTestCase {
    private static let phoneBank = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("SoundBank/GeneralUser-GS.sf2")

    private func peak(_ song: SongSnapshot, bank: URL?) throws -> Float {
        let audio = AudioEngine(soundBank: bank)
        audio.applyMix(of: song)
        audio.load(song)
        let channels = try audio.renderPCM(tail: 0.2, includeVinyl: true, restartsLiveEngine: false)
        return channels.joined().reduce(0) { max($0, abs($1)) }
    }

    /// Two seconds of one chord on `id`, on its own unless `band` (then every track plays).
    private func chord(_ id: TrackID, _ instrument: String, velocity: Int, volume: Double = 0.7, band: Bool = false) -> SongSnapshot {
        var song = SongSnapshot.empty(style: .bossa, length: 2)
        song.effects = MixEffects(warmth: 0, reverb: 0, vinyl: 0)
        if !song.tracks.contains(where: { $0.id == id }) { song.tracks.append(Track(id: id, instrument: instrument)) }
        for i in song.tracks.indices {
            guard band || song.tracks[i].id == id else { song.tracks[i].notes = []; continue }
            if song.tracks[i].id == id { song.tracks[i].instrument = instrument }
            song.tracks[i].volume = volume
            song.tracks[i].notes = [36, 48, 55, 60, 64, 67].map { Note(pitch: $0, start: 0.1, duration: 1.5, velocity: velocity) }
        }
        return song
    }

    func testTheLoudestChordsAndAFullBandDontClip() throws {
        for bank in [AudioEngine.defaultSoundBank, Self.phoneBank] {
            XCTAssertLessThanOrEqual(try peak(chord(.piano, "Grand Piano", velocity: 127, volume: 1), bank: bank), 1)
            XCTAssertLessThanOrEqual(try peak(chord(.piano, "Grand Piano", velocity: 127, volume: 1, band: true), bank: bank), 1)
        }
    }

    /// The limiter is for the rare peak: at an ordinary velocity these don't reach it.
    func testNoInstrumentOfThePhonesBankIsNearFullScaleByItself() throws {
        for (id, name) in [(TrackID.piano, "Grand Piano"), (.guitar, "Steel Guitar"), (.keys, "Warm Pad"), (.vibes, "Marimba")] {
            let level = try peak(chord(id, name, velocity: 90), bank: Self.phoneBank)
            XCTAssertGreaterThan(level, 0.1, name)
            XCTAssertLessThan(level, 0.9, name)
        }
    }

    /// Under full scale the limiter does nothing: half the volume is half the level.
    func testQuietMusicIsLeftAlone() throws {
        let full = try peak(chord(.piano, "Grand Piano", velocity: 70, volume: 0.8), bank: Self.phoneBank)
        let half = try peak(chord(.piano, "Grand Piano", velocity: 70, volume: 0.4), bank: Self.phoneBank)
        XCTAssertLessThan(full, 0.9)
        XCTAssertEqual(full, half * 2, accuracy: full * 0.02)
    }
}
