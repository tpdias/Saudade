import XCTest
@testable import LofiBossa

/// What Talk reads from a song's notes: parts, chords and facts, on songs whose answers are known.
final class SongEarsTests: XCTestCase {
    /// 120 BPM in four: a bar lasts two seconds.
    private func song(_ notes: [TrackID: [Note]], bars: Int = 16) -> SongSnapshot {
        var s = SongSnapshot.empty(style: .lofi, length: Double(bars) * 2, tracks: Array(notes.keys))
        for i in s.tracks.indices { s.tracks[i].notes = notes[s.tracks[i].id] ?? [] }
        s.tempo = 120
        return s
    }

    private func note(_ pitch: Int, _ start: Double, _ duration: Double = 0.4) -> Note {
        Note(pitch: pitch, start: start, duration: duration, velocity: 80)
    }

    /// One held chord for each bar.
    private func held(_ pitches: [Int], bar: Int) -> [Note] { pitches.map { note($0, Double(bar) * 2, 1.9) } }

    /// The same four notes in every one of these bars.
    private func loop(_ pitch: Int, bars: Range<Int>) -> [Note] {
        bars.flatMap { b in (0..<4).map { note(pitch + $0, Double(b) * 2 + Double($0) * 0.5) } }
    }

    func testChordsAreNamedByTheirNotesAndTheBass() {
        let bars = [[57, 60, 64, 67], [53, 57, 60, 64], [48, 52, 55, 59], [55, 59, 62]]
        let ears = SongEars(song([
            .piano: (0..<16).flatMap { held(bars[$0 % 4], bar: $0) },
            .bass: (0..<16).flatMap { held([[45, 41, 36, 43][$0 % 4]], bar: $0) },
        ]))
        XCTAssertEqual(ears.mainChords().map(\.name), ["Am7", "Fmaj7", "Cmaj7", "G"])
        XCTAssertEqual(ears.chord(at: 3)?.name, "Fmaj7")
        XCTAssertEqual(ears.chords.first?.title(locale: Locale(identifier: "it")), "Lam7")
    }

    func testABarThatSpellsNoChordIsLeftOut() {
        let ears = SongEars(song([.piano: (0..<16).flatMap { held([60, 61, 62, 63, 66], bar: $0) }]))
        XCTAssertEqual(ears.chords, [])
        // One note alone is no chord either.
        XCTAssertEqual(SongEars(song([.piano: loop(60, bars: 0..<1) ])).chords, [])
    }

    func testAPartThatComesInLateLeavesEarlyAndRests() {
        let ears = SongEars(song([
            .drums: loop(35, bars: 0..<16),
            .guitar: loop(60, bars: 4..<7) + loop(60, bars: 10..<13),
        ]))
        let about = ears.facts(about: .guitar)
        XCTAssertTrue(about.contains(.entersLate(.guitar, at: 8)))
        XCTAssertTrue(about.contains { if case .leavesEarly(.guitar, let at) = $0 { abs(at - 25.9) < 0.01 } else { false } })
        XCTAssertTrue(about.contains { if case .rests(.guitar, let r) = $0 { abs(r.lowerBound - 13.9) < 0.01 && r.upperBound == 20 } else { false } })
        XCTAssertFalse(ears.facts.contains(.entersLate(.drums, at: 0)))
    }

    func testTheBusiestMomentAndWhetherAnyoneElseIsBusyThere() {
        let calm = loop(40, bars: 0..<16)
        let more: [Note] = (0..<32).map { note(45, 16.1 + Double($0) * 0.25, 0.1) }
        let alone = SongEars(song([.bass: calm + more, .drums: loop(35, bars: 0..<16)]))
        XCTAssertTrue(alone.facts.contains(.busiest(.bass, at: 16, alone: true)))
        let together = SongEars(song([.bass: calm + more, .drums: loop(35, bars: 0..<16) + more]))
        XCTAssertTrue(together.facts.contains(.busiest(.bass, at: 16, alone: false)))
        // An even part has no busiest moment.
        XCTAssertFalse(alone.facts.contains { if case .busiest(.drums, _, _) = $0 { true } else { false } })
    }

    func testRepetition() {
        let varied: [Note] = (0..<64).map { i in
            let pitch = 50 + (i / 4 * 5 + i % 4 * 3) % 17
            return note(pitch, Double(i) * 0.5)
        }
        let ears = SongEars(song([.drums: loop(35, bars: 0..<16), .piano: varied]))
        XCTAssertTrue(ears.facts.contains(.repeats(.drums)))
        XCTAssertFalse(ears.facts.contains(.repeats(.piano)))
    }

    func testClashesAndACrowdedRegister() {
        let ears = SongEars(song([.piano: loop(60, bars: 0..<16), .guitar: loop(60, bars: 0..<16) + [note(65, 20, 1), note(64, 20, 1)]]))
        XCTAssertTrue(ears.facts.contains(.crowded(.piano, .guitar)))
        let rub = SongEars(song([.piano: [note(60, 4, 1)], .lead: [note(61, 4.5, 1)]]))
        XCTAssertTrue(rub.facts.contains(.clash(.piano, .lead, at: 4.5)))
        let apart = SongEars(song([.piano: [note(60, 4, 1)], .lead: [note(61, 5, 1)]]))
        XCTAssertFalse(apart.facts.contains { if case .clash = $0 { true } else { false } })
    }

    func testAMutedPartIsNotHeard() {
        var s = song([.drums: loop(35, bars: 0..<16), .piano: loop(60, bars: 0..<16)])
        s.tracks[s.tracks.firstIndex { $0.id == .piano }!].isMuted = true
        let ears = SongEars(s)
        XCTAssertNil(ears.part(.piano))
        XCTAssertEqual(ears.facts(about: .piano), [])
    }

    func testAnEmptySongHasNothingToSay() {
        let ears = SongEars(.empty(style: .bossa, length: 30))
        XCTAssertEqual(ears.facts, [])
        XCTAssertEqual(ears.chords, [])
        XCTAssertNil(ears.key)
        XCTAssertEqual(SongEars(.empty(style: .bossa, length: 0)).bars, [])
    }

    /// The bundled songs, written by the app's own model: what is said of them must be true of their notes.
    func testFactsAboutRealSongsHoldInTheirNotes() throws {
        let songs = try [DemoSongs.song(for: .lofi), DemoSongs.song(for: .bossa), DemoSongs.tutorialSong].map { try XCTUnwrap($0) }
        for s in songs {
            let ears = SongEars(s)
            for fact in ears.facts {
                if let at = fact.moment { XCTAssertTrue((0...s.lengthSeconds).contains(at), "\(fact)") }
                switch fact {
                case .entersLate(let t, let at): XCTAssertFalse(s.track(t).notes.contains { $0.start < at })
                case .leavesEarly(let t, let at): XCTAssertFalse(s.track(t).notes.contains { $0.start > at })
                case .rests(let t, let r): XCTAssertFalse(s.track(t).notes.contains { $0.start > r.lowerBound && $0.start < r.upperBound })
                default: break
                }
            }
        }
    }

    // MARK: Glossary

    func testTheGlossaryFindsTheWordAsked() {
        XCTAssertEqual(GlossaryTerm.named(in: "What does wobble do?"), [.wobble])
        XCTAssertEqual(GlossaryTerm.named(in: "what key is this"), [.key])
        XCTAssertEqual(GlossaryTerm.named(in: "are the keys too loud"), [])
        XCTAssertEqual(GlossaryTerm.named(in: "what does the band think"), [])
        XCTAssertEqual(GlossaryTerm.named(in: "O que é reverberação? E o vinil?"), [.vinyl])
        XCTAssertEqual(GlossaryTerm.named(in: "¿Qué es un acorde?"), [.chord])
    }

    func testEveryTermIsExplainedInOnePlainSentenceOrTwo() {
        for term in GlossaryTerm.allCases {
            XCTAssertTrue(term.meaning.hasSuffix("."), term.rawValue)
            XCTAssertLessThan(term.meaning.count, 110, term.rawValue)
            XCTAssertFalse(term.meaning.contains("!"))
        }
    }
}
