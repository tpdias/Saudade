import XCTest
@testable import LofiBossa

final class NoteEditingTests: XCTestCase {
    private func note(_ start: Double, _ duration: Double = 0.5, pitch: Int = 60) -> Note {
        Note(pitch: pitch, start: start, duration: duration, velocity: 90)
    }
    private func starts(_ notes: [Note]) -> [Double] { notes.map(\.start) }

    // MARK: selecting

    func testSectionIsHalfOpen() {
        let notes = [note(1), note(2), note(3), note(4)]
        XCTAssertEqual(starts(NoteEditing.notes(notes, in: 2...4)), [2, 3], "a note starting at the end belongs to the next section")
    }

    // MARK: clearing

    func testRemovingClearsTheRangeAndKeepsTheRest() {
        let notes = [note(1), note(2.5), note(3.5), note(5)]
        XCTAssertEqual(starts(NoteEditing.removing(notes, range: 2...4)), [1, 5])
    }

    func testRemovingShortensANoteRingingIntoTheRange() {
        let result = NoteEditing.removing([note(1.8, 1.0)], range: 2...4)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].duration, 0.2, accuracy: 1e-9, "must stop where the cleared range begins")
    }

    func testRemovingDropsASliverLeftOverByTruncation() {
        XCTAssertTrue(NoteEditing.removing([note(1.995, 1.0)], range: 2...4).isEmpty)
    }

    func testNoteEndingExactlyAtTheRangeStartIsUntouched() {
        let result = NoteEditing.removing([note(1.5, 0.5)], range: 2...4)
        XCTAssertEqual(result.first?.duration, 0.5)
    }

    // MARK: copy

    func testCopyIsRelativeToTheSectionStartAndClipsLongNotes() {
        let clip = NoteEditing.copy([note(10.5, 0.5), note(11.5, 5.0), note(20)], range: 10...12)
        XCTAssertEqual(clip.length, 2)
        XCTAssertEqual(starts(clip.notes), [0.5, 1.5])
        XCTAssertEqual(clip.notes[1].duration, 0.5, accuracy: 1e-9, "a note running past the section is cut at its end")
    }

    func testCopyOfAnEmptySectionIsAClipOfSilence() {
        let clip = NoteEditing.copy([note(1)], range: 5...7)
        XCTAssertEqual(clip.length, 2)
        XCTAssertTrue(clip.notes.isEmpty)
    }

    // MARK: paste

    func testPasteOverwritesTheDestinationAndKeepsOutsideNotes() {
        let clip = SectionClip(length: 2, notes: [note(0.5, 0.5, pitch: 72)], source: nil)
        let existing = [note(1, 0.5, pitch: 40), note(4.5, 0.5, pitch: 41), note(5.5, 0.5, pitch: 42), note(9, 0.5, pitch: 43)]
        let result = NoteEditing.pasting(clip, into: existing, at: 4, songLength: 20)
        XCTAssertEqual(result.map(\.pitch), [40, 72, 43],
                       "41 (starts 4.5) and 42 (starts 5.5) are both inside the pasted stretch [4,6) and are replaced; 40 and 43 are outside and stay")
    }

    func testPastedNotesAreNewNotes() {
        let original = note(1)
        let clip = NoteEditing.copy([original], range: 0...2)
        let result = NoteEditing.pasting(clip, into: [original], at: 5, songLength: 20)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(Set(result.map(\.id)).count, 2, "ids must be unique")
    }

    func testPasteIsClampedAtTheEndOfTheSong() {
        let clip = SectionClip(length: 4, notes: [note(0.5), note(3.5, 2.0)], source: nil)
        let result = NoteEditing.pasting(clip, into: [], at: 8, songLength: 10)
        XCTAssertEqual(starts(result), [8.5], "the note at 11.5 would start after the song ends")
        let clipped = NoteEditing.pasting(SectionClip(length: 4, notes: [note(1.5, 2.0)], source: nil), into: [], at: 8, songLength: 10)
        XCTAssertEqual(clipped[0].duration, 0.5, accuracy: 1e-9, "and a note running past the end is cut at it")
    }

    func testPastingStartingPastTheEndDoesNothing() {
        let notes = [note(1)]
        XCTAssertEqual(NoteEditing.pasting(SectionClip(length: 2, notes: [note(0)], source: nil), into: notes, at: 30, songLength: 20), notes)
    }

    func testPasteShortensANoteRingingIntoTheDestination() {
        let clip = SectionClip(length: 1, notes: [], source: nil)
        let result = NoteEditing.pasting(clip, into: [note(3.5, 1.5)], at: 4, songLength: 20)
        XCTAssertEqual(result[0].duration, 0.5, accuracy: 1e-9)
    }

    // MARK: duplicate

    func testDuplicatePlacesACopyRightAfterAndKeepsTheOriginal() {
        let notes = [note(1, 0.5, pitch: 60), note(1.5, 0.5, pitch: 62)]
        let result = NoteEditing.duplicating(notes, range: 1...2, songLength: 20)
        XCTAssertEqual(starts(result), [1, 1.5, 2, 2.5])
        XCTAssertEqual(result.map(\.pitch), [60, 62, 60, 62])
    }

    // MARK: move

    func testMoveEmptiesTheOldPlaceAndFillsTheNew() {
        let notes = [note(1, 0.5, pitch: 60), note(1.5, 0.5, pitch: 62), note(9, 0.5, pitch: 70)]
        let moved = NoteEditing.moving(notes, range: 1...2, by: 4, songLength: 20)
        XCTAssertEqual(moved.range, 5...6)
        XCTAssertEqual(starts(moved.notes), [5, 5.5, 9])
        XCTAssertEqual(moved.notes.map(\.pitch), [60, 62, 70])
    }

    func testMoveOverwritesWhatWasAtTheDestination() {
        let notes = [note(1, 0.5, pitch: 60), note(5.2, 0.5, pitch: 99)]
        let moved = NoteEditing.moving(notes, range: 1...2, by: 4, songLength: 20)
        XCTAssertFalse(moved.notes.contains { $0.pitch == 99 })
    }

    func testMoveIsLimitedToStayInsideTheSong() {
        let notes = [note(1, 0.5)]
        let late = NoteEditing.moving(notes, range: 1...3, by: 100, songLength: 10)
        XCTAssertEqual(late.range, 8...10, "a 2 s section can start no later than song end minus its length")
        let early = NoteEditing.moving(notes, range: 1...3, by: -100, songLength: 10)
        XCTAssertEqual(early.range, 0...2)
        XCTAssertEqual(starts(early.notes), [0])
    }

    func testMovingByLessThanTheSectionLengthDoesNotLoseNotes() {
        let notes = [note(1, 0.5, pitch: 60), note(1.5, 0.5, pitch: 62)]
        let moved = NoteEditing.moving(notes, range: 1...2, by: 0.5, songLength: 20)
        XCTAssertEqual(moved.notes.map(\.pitch), [60, 62])
        XCTAssertEqual(starts(moved.notes), [1.5, 2.0])
    }
}

/// Drawing, moving and stretching in the piano rolls.
final class RollEditingTests: XCTestCase {
    /// Snapping to beats at 120 BPM in a song whose first beat is at 0.3 s.
    private let beats = NoteSnap(step: 0.5, origin: 0.3)

    private func note(_ start: Double, _ duration: Double = 0.5, pitch: Int = 60) -> Note {
        Note(pitch: pitch, start: start, duration: duration, velocity: 90)
    }
    private func originals(_ notes: [Note]) -> [Note.ID: Note] { Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) }) }
    private func ends(_ notes: [Note]) -> [Double] { notes.map { $0.start + $0.duration } }
    private func assertEqual(_ a: [Double], _ b: [Double], _ message: String = "", line: UInt = #line) {
        XCTAssertEqual(a.count, b.count, message, line: line)
        for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: 1e-6, message, line: line) }
    }

    // MARK: stretching

    func testStretchingSnapsTheEndNotTheLength() {
        let n = note(0.8, 0.5)                                    // beat 2 to beat 3
        let longer = NoteEditing.stretching([n], from: originals([n]), by: 0.45, snap: beats, songLength: 20)
        assertEqual(longer.map(\.duration), [1.0], "one more beat, whatever the first beat's offset")
        let shorter = NoteEditing.stretching(longer, from: originals(longer), by: -0.55, snap: beats, songLength: 20)
        assertEqual(shorter.map(\.duration), [0.5])
    }

    func testStretchingANoteBetweenSnapPointsPutsItsEndOnOne() {
        let n = note(1.0, 0.2)
        let result = NoteEditing.stretching([n], from: originals([n]), by: 0.5, snap: beats, songLength: 20)
        assertEqual(ends(result), [1.8])
    }

    func testStretchingStopsAtTheEndOfTheSong() {
        let n = note(9, 0.5)
        for snap in [NoteSnap(step: 0), NoteSnap(step: 0.25), beats] {
            let result = NoteEditing.stretching([n], from: originals([n]), by: 30, snap: snap, songLength: 10)
            assertEqual(ends(result), [10])
        }
    }

    func testStretchingTheSelectionStretchesEveryNoteInIt() {
        let chord = [note(0.8, pitch: 60), note(0.8, pitch: 64), note(1.3, pitch: 67)], other = note(0.8, pitch: 72)
        let result = NoteEditing.stretching(chord + [other], from: originals(chord), by: 0.5, snap: beats, songLength: 20)
        assertEqual(result.map(\.duration), [1, 1, 1, 0.5])
    }

    func testShrinkingToNothingLeavesOneCell() {
        let onGrid = note(0.8, 2), offGrid = note(1.0, 2)
        let result = NoteEditing.stretching([onGrid, offGrid], from: originals([onGrid, offGrid]), by: -9, snap: beats, songLength: 20)
        assertEqual(ends(result), [1.3, 1.3])
        let free = NoteEditing.stretching([onGrid], from: originals([onGrid]), by: -9, snap: NoteSnap(step: 0), songLength: 20)
        assertEqual(free.map(\.duration), [NoteEditing.shortestDrawn])
    }

    // MARK: moving

    func testAChordKeepsItsIntervalsAtTheTopAndBottom() {
        let chord = [note(1, pitch: 100), note(1, pitch: 104), note(1, pitch: 107)]
        let up = NoteEditing.shifting(chord, from: originals(chord), by: 0, semitones: 12, songLength: 20)
        XCTAssertEqual(up.map(\.pitch), [101, 105, 108])
        let down = NoteEditing.shifting(chord, from: originals(chord), by: 0, semitones: -200, songLength: 20)
        XCTAssertEqual(down.map(\.pitch), [21, 25, 28])
    }

    func testAPhraseKeepsItsRhythmAtTheStartAndEnd() {
        let phrase = [note(0.5), note(1), note(2)]
        let early = NoteEditing.dragging(phrase, from: originals(phrase), anchor: phrase[2].id, by: -5, semitones: 0,
                                         snap: NoteSnap(step: 0.25), songLength: 10)
        assertEqual(early.map(\.start), [0, 0.5, 1.5])
        let late = NoteEditing.dragging(phrase, from: originals(phrase), anchor: phrase[0].id, by: 50, semitones: 0,
                                        snap: NoteSnap(step: 0.25), songLength: 10)
        assertEqual(late.map(\.start), [8, 8.5, 9.5])
        XCTAssertEqual(late.map(\.duration), [0.5, 0.5, 0.5])
    }

    func testDraggingSnapsTheHeldNoteAndLeavesTheOthersAlone() {
        let held = note(1.0), follows = note(1.1), other = note(3)
        let result = NoteEditing.dragging([held, follows, other], from: originals([held, follows]), anchor: held.id, by: 0.7,
                                          semitones: 2, snap: beats, songLength: 20)
        assertEqual(result.map(\.start), [1.8, 1.9, 3])
        XCTAssertEqual(result.map(\.pitch), [62, 62, 60])
    }

    func testANoteAlreadyRingingPastTheEndIsNotPulledBack() {
        let n = note(9.8, 1)
        let result = NoteEditing.shifting([n], from: originals([n]), by: 1, semitones: 1, songLength: 10)
        assertEqual(result.map(\.start), [9.8])
        XCTAssertEqual(result[0].pitch, 61)
    }

    // MARK: drawing

    func testANewNoteFillsTheClickedCell() {
        let late = NoteEditing.newNote(at: 1.25, pitch: 60, snap: beats, songLength: 20)   // nearer to 1.3
        assertEqual([late.start, late.duration], [0.8, 0.5])
        let short = NoteEditing.newNote(at: 1.3, pitch: 60, snap: NoteSnap(step: 0.125), songLength: 20)
        assertEqual([short.start, short.duration], [1.25, 0.125], "as short as the snap")
        let onLine = NoteEditing.newNote(at: 0.3 + 0.5 * 7, pitch: 60, snap: beats, songLength: 20)
        assertEqual([onLine.start], [3.8])
    }

    func testANewNoteBeforeTheFirstBeatEndsOnIt() {
        let n = NoteEditing.newNote(at: 0.1, pitch: 60, snap: beats, songLength: 20)
        assertEqual([n.start, n.duration], [0, 0.3])
    }

    func testANewNoteStaysInTheSong() {
        let snapped = NoteEditing.newNote(at: 10, pitch: 60, snap: NoteSnap(step: 4), songLength: 10)
        assertEqual([snapped.start, snapped.duration], [8, 2])
        let free = NoteEditing.newNote(at: 10, pitch: 60, snap: NoteSnap(step: 0), songLength: 10)
        assertEqual([free.start, free.duration], [9.95, 0.05])
    }

    func testANewNoteWithSnapOffStartsWhereClicked() {
        let n = NoteEditing.newNote(at: 1.23, pitch: 60, snap: NoteSnap(step: 0), songLength: 20)
        assertEqual([n.start, n.duration], [1.23, 0.25])
    }
}

/// Copy, paste and duplicate in the piano rolls, by keyboard and by touch.
final class RollCopyTests: XCTestCase {
    private func note(_ start: Double, _ duration: Double = 0.5, pitch: Int = 60) -> Note {
        Note(pitch: pitch, start: start, duration: duration, velocity: 90)
    }

    func testAClipStartsAtItsFirstNoteAndKeepsTheRhythm() {
        let clip = NoteEditing.clip(of: [note(5, pitch: 64), note(4), note(6)])
        XCTAssertEqual(clip.map(\.start), [1, 0, 2])
        XCTAssertEqual(clip.map(\.pitch), [64, 60, 60])
        XCTAssertTrue(NoteEditing.clip(of: []).isEmpty)
    }

    func testPastedNotesAreNewOnesAtThePlayhead() {
        let clip = NoteEditing.clip(of: [note(4), note(5)])
        let copies = NoteEditing.copies(of: clip, at: 10, songLength: 20)
        XCTAssertEqual(copies.map(\.start), [10, 11])
        XCTAssertEqual(copies.map(\.duration), [0.5, 0.5])
        XCTAssertTrue(Set(copies.map(\.id)).isDisjoint(with: clip.map(\.id)))
    }

    func testAPastedNoteIsTrimmedToTheSongAndOnlyLaterOnesAreDropped() {
        let clip = [note(0, 4), note(1.5, 1), note(2), note(3)]
        let copies = NoteEditing.copies(of: clip, at: 8, songLength: 10)
        XCTAssertEqual(copies.map(\.start), [8, 9.5], "a note starting at the end is not in the song")
        XCTAssertEqual(copies.map(\.duration), [2, 0.5])
    }

    func testADuplicateIsTrimmedToTheSong() {
        let copies = NoteEditing.duplicates(of: [note(6, 1), note(7, 2)], step: 0.25, songLength: 10)
        XCTAssertEqual(copies.map(\.start), [9], "three seconds on; the second would start at the end")
        XCTAssertEqual(copies.map(\.duration), [1])
        let long = NoteEditing.duplicates(of: [note(4, 4)], step: 0.25, songLength: 10)
        XCTAssertEqual(long.map(\.start), [8])
        XCTAssertEqual(long.map(\.duration), [2])
    }

    func testAShortNotesDuplicateIsOneStepOn() {
        XCTAssertEqual(NoteEditing.duplicates(of: [note(1, 0.1)], step: 0.5, songLength: 10).map(\.start), [1.5])
        XCTAssertTrue(NoteEditing.duplicates(of: [], step: 0.5, songLength: 10).isEmpty)
    }

    func testPasteIsOffWithNothingCopiedOrAtTheEnd() {
        XCTAssertFalse(NoteEditing.canPaste([], at: 0, songLength: 10))
        XCTAssertTrue(NoteEditing.canPaste([note(0)], at: 9.9, songLength: 10))
        XCTAssertFalse(NoteEditing.canPaste([note(0)], at: 10, songLength: 10))
    }
}

/// The bar and beat lines, the snap choices and the key's rows, shared by both rolls.
final class RollGuidesTests: XCTestCase {
    private let grid = BeatGrid(bpm: 120, offset: 0.3)   // a beat is 0.5 s, a bar 2 s

    private func assertTimes(_ lines: [RollGuides.Line], _ times: [Double], line: UInt = #line) {
        XCTAssertEqual(lines.count, times.count, line: line)
        for (a, b) in zip(lines, times) { XCTAssertEqual(a.time, b, accuracy: 1e-6, line: line) }
    }

    func testLinesCountFromTheFirstBeat() throws {
        let lines = try XCTUnwrap(RollGuides.lines(grid: grid, from: 0, to: 2.5, pointsPerSecond: 40))
        assertTimes(lines, [0.3, 0.8, 1.3, 1.8, 2.3])
        XCTAssertEqual(lines.map(\.weight), [.bar, .beat, .beat, .beat, .bar])
    }

    func testBeatsBeforeTheFirstBarAreNotBars() throws {
        let late = BeatGrid(bpm: 120, offset: 1.2)
        let lines = try XCTUnwrap(RollGuides.lines(grid: late, from: 0, to: 1.3, pointsPerSecond: 40))
        assertTimes(lines, [0.2, 0.7, 1.2])
        XCTAssertEqual(lines.map(\.weight), [.beat, .beat, .bar])
    }

    func testFinerLinesOnlyWhenZoomedIn() throws {
        func weights(_ pps: Double) throws -> [RollGuides.Weight] {
            try XCTUnwrap(RollGuides.lines(grid: BeatGrid(bpm: 120), from: 0, to: 0.99, pointsPerSecond: pps)).map(\.weight)
        }
        XCTAssertEqual(try weights(10), [.bar], "bars only")
        XCTAssertEqual(try weights(40), [.bar, .beat])
        XCTAssertEqual(try weights(60), [.bar, .fine, .beat, .fine], "eighths")
        XCTAssertEqual(try weights(120), [.bar, .fine, .fine, .fine, .beat, .fine, .fine, .fine], "sixteenths")
    }

    func testFarOutLinesStayApart() throws {
        for pps in [0.1, 1, 2.5, 6, 20, 100, 320] {
            let lines = try XCTUnwrap(RollGuides.lines(grid: grid, from: 0, to: 600, pointsPerSecond: pps))
            for (a, b) in zip(lines, lines.dropFirst()) {
                XCTAssertGreaterThanOrEqual((b.time - a.time) * pps, RollGuides.minSpacing - 1e-6, "at \(pps) points a second")
            }
        }
    }

    func testWithoutABeatTheTimeGridStays() {
        XCTAssertNil(RollGuides.lines(grid: nil, from: 0, to: 10, pointsPerSecond: 40))
        XCTAssertNil(RollGuides.lines(grid: BeatGrid(bpm: 0), from: 0, to: 10, pointsPerSecond: 40))
    }

    func testBeatSnapsLandOnTheLines() throws {
        let snap = NoteSnap(choice: "b:1.0", grid: grid)
        XCTAssertEqual(snap, NoteSnap(step: 0.5, origin: 0.3))
        for line in try XCTUnwrap(RollGuides.lines(grid: grid, from: 0, to: 8, pointsPerSecond: 40)) {
            XCTAssertEqual(snap.nearest(line.time + 0.1), line.time, accuracy: 1e-6)
        }
    }

    func testSnapChoices() {
        XCTAssertEqual(NoteSnap(choice: "s:0.0", grid: grid), NoteSnap(step: 0))
        XCTAssertEqual(NoteSnap(choice: "s:0.25", grid: grid), NoteSnap(step: 0.25), "seconds count from 0:00")
        XCTAssertEqual(NoteSnap(choice: "b:0.25", grid: grid), NoteSnap(step: 0.125, origin: 0.3))
        XCTAssertEqual(NoteSnap(choice: "b:0.25", grid: nil), NoteSnap(step: 0.25))
    }

    func testTheRowsOfAKey() throws {
        let key = try XCTUnwrap(RollGuides.KeyRows(key: "A minor", track: .piano))
        XCTAssertEqual(key.row(57), .root)
        XCTAssertEqual(key.row(60), .inKey)
        XCTAssertNil(key.row(61))
        let sharp = try XCTUnwrap(RollGuides.KeyRows(key: "F# major", track: .bass))
        XCTAssertEqual(sharp.row(42), .root)
        XCTAssertNil(sharp.row(43))
    }

    func testNoKeyRowsForDrumsOrAnUnknownKey() {
        XCTAssertNil(RollGuides.KeyRows(key: "A minor", track: .drums))
        XCTAssertNil(RollGuides.KeyRows(key: nil, track: .piano))
        XCTAssertNil(RollGuides.KeyRows(key: "auto", track: .piano))
    }
}

final class NoteAccessibilityTests: XCTestCase {
    private let grid = BeatGrid(bpm: 120)   // a beat is 0.5 s, a bar 2 s

    func testDescriptionReadsPitchPositionLengthAndLoudness() {
        let note = Note(pitch: 64, start: 4.5, duration: 0.25, velocity: 80)    // bar 3, beat 2
        XCTAssertEqual(NoteDescription.text(note, grid: grid), "E 4, bar 3 beat 2, eighth note, medium loud")
    }

    func testDescriptionWithoutATempoUsesSeconds() {
        let note = Note(pitch: 61, start: 3, duration: 1, velocity: 20)
        XCTAssertEqual(NoteDescription.text(note, grid: nil), "C sharp 4, at 0:03, 1.0 seconds, very soft")
    }

    func testTransposeStaysInThePianoRange() {
        let n = Note(pitch: 108, start: 0, duration: 1, velocity: 90)
        XCTAssertEqual(NoteEditing.transposing([n], id: n.id, by: 1)[0].pitch, 108)
        XCTAssertEqual(NoteEditing.transposing([n], id: n.id, by: -12)[0].pitch, 96)
    }

    func testResizeIsClampedToTheSongAndAMinimum() {
        let n = Note(pitch: 60, start: 9, duration: 0.5, velocity: 90)
        XCTAssertEqual(NoteEditing.resizing([n], id: n.id, by: 5, songLength: 10)[0].duration, 1, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(NoteEditing.resizing([n], id: n.id, by: -5, songLength: 10)[0].duration, 0.02)
    }

    func testRemovingOneNote() {
        let a = Note(pitch: 60, start: 0, duration: 1, velocity: 90), b = Note(pitch: 62, start: 1, duration: 1, velocity: 90)
        XCTAssertEqual(NoteEditing.removing([a, b], id: a.id), [b])
    }
}
