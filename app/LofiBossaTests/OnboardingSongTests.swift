import SwiftUI
import XCTest
@testable import LofiBossa

/// The tutorial up to the person's song: what they miss, how it becomes a song, and what stands in
/// for it when it is late or can't be written.
@MainActor
final class OnboardingSongTests: XCTestCase {
    private var folder: URL!
    private var store: ProjectStore!
    private var wasDone = false

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-onb-\(UUID().uuidString)")
        store = ProjectStore(root: folder)
        wasDone = Onboarding.isDone
        Onboarding.isDone = false
    }

    override func tearDown() async throws {
        Onboarding.isDone = wasDone
        try? FileManager.default.removeItem(at: folder)
    }

    private func waitUntil(_ condition: () -> Bool, timeout: Double = 4, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<Int(timeout * 50) where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), "timed out", file: file, line: line)
    }

    private func start(_ fake: FakeGeneratorClient) -> AppSession {
        let session = AppSession(store: store, generator: fake)
        session.onboarding.startIfFirstLaunch(session)
        XCTAssertEqual(session.onboarding.step, .feeling)
        session.onboarding.inspire.offlineOnly = true
        session.onboarding.hearsFirst = false
        return session
    }

    // MARK: What do you miss?

    func testEveryAnswerIsASong() {
        for place in Feeling.Place.allCases {
            for energy in IdeaEnergy.allCases {
                for light in IdeaBrightness.allCases {
                    var feeling = Feeling()
                    feeling.choose(place); feeling.choose(energy); feeling.choose(light)
                    let draft = feeling.draft()
                    XCTAssertNotNil(draft.key, "\(place) \(energy) \(light)")
                    XCTAssertNotNil(draft.tempo)
                    XCTAssertEqual(draft.length, Feeling.songSeconds)
                    XCTAssertEqual(draft.style, feeling.style)
                    XCTAssertFalse(draft.name.isEmpty)
                }
            }
        }
    }

    func testTheSlidersAreHeard() throws {
        var slow = Feeling(), fast = Feeling()
        slow.choose(IdeaEnergy.veryCalm); fast.choose(IdeaEnergy.lively)
        XCTAssertLessThan(try XCTUnwrap(slow.draft().tempo), try XCTUnwrap(fast.draft().tempo))
        var dark = Feeling(), bright = Feeling()
        dark.choose(IdeaBrightness.dark); bright.choose(IdeaBrightness.bright)
        XCTAssertTrue(try XCTUnwrap(dark.draft().key).hasSuffix("minor"))
        XCTAssertTrue(try XCTUnwrap(bright.draft().key).hasSuffix("major"))
    }

    func testWordsMoveOnlyWhatWasntTouched() {
        var feeling = Feeling()
        feeling.follow(words: OfflineIdeas.idea(from: "the sea in July"), picture: nil)
        XCTAssertEqual(feeling.place, .sea)
        feeling.choose(Feeling.Place.fire)
        feeling.follow(words: OfflineIdeas.idea(from: "the sea in July"), picture: nil)
        XCTAssertEqual(feeling.place, .fire, "set by hand")
        feeling.follow(words: nil, picture: nil)
        XCTAssertEqual(feeling.place, .fire)
    }

    func testTheExamplesInTheFieldAreUnderstood() {
        for (words, place) in [("the sea in July", Feeling.Place.sea), ("my grandmother's kitchen", .kitchen)] {
            var feeling = Feeling()
            feeling.follow(words: OfflineIdeas.idea(from: words), picture: nil)
            XCTAssertEqual(feeling.place, place, words)
        }
    }

    func testSurpriseIsAlwaysAnotherPlace() {
        var feeling = Feeling(), rng = SystemRandomNumberGenerator()
        for _ in 0..<30 {
            let before = feeling.place
            feeling.surprise(using: &rng)
            XCTAssertNotEqual(feeling.place, before)
            XCTAssertEqual(feeling.style, feeling.place.style)
        }
    }

    func testTypingMovesTheControlsAtOnce() async {
        let session = start(FakeGeneratorClient())
        session.onboarding.words = "the sea in July"
        XCTAssertEqual(session.onboarding.feeling.place, .sea, "before the model reads it")
        XCTAssertEqual(session.onboarding.openingSound.ambience, .ocean)
        session.onboarding.skip()
    }

    func testWordsThatAreDeclinedAreLeftOutAndSaidSo() async {
        struct Declines: SongIdeaInterpreting {
            func idea(temperature: Double) async throws -> SongIdea { throw InterpretProblem.declined }
        }
        let fake = FakeGeneratorClient()
        let session = AppSession(store: store, generator: fake)
        session.onboarding.startIfFirstLaunch(session)
        session.onboarding.inspire.makeWordsReader = { _ in Declines() }
        session.onboarding.words = "zzz"
        await waitUntil({ session.onboarding.readingNote != nil })
        XCTAssertFalse(session.onboarding.isReading)
        session.onboarding.next()
        XCTAssertEqual(session.onboarding.step, .shape, "Write It works all the same")
        session.onboarding.skip()
    }

    func testEveryPlaceHasItsOwnSound() {
        let sounds = Feeling.Place.allCases.map(\.sound.background.ambience)
        XCTAssertEqual(Set(sounds).count, sounds.count)
        XCTAssertFalse(sounds.contains(.none), "none of them is silent")
        for (words, sound) in [("my grandmother's kitchen", Ambience.kitchen), ("a long night drive", .road), ("the fireplace in winter", .fire),
                               ("coffee while it rains", .rain)] {
            XCTAssertEqual(OfflineIdeas.idea(from: words)?.place.background.ambience, sound, words)
        }
        XCTAssertEqual(OfflineIdeas.idea(from: "coffee, no sound")?.place, IdeaPlace.none)
    }

    func testThePlacesSoundPlaysFromTheFirstChoiceUntilTheSong() async {
        let session = start(FakeGeneratorClient())
        let onboarding = session.onboarding
        XCTAssertFalse(onboarding.openingSound.isOn, "nothing plays before the first click")
        onboarding.choose(.fire)
        XCTAssertTrue(onboarding.openingSound.isOn)
        XCTAssertEqual(onboarding.openingSound.ambience, IdeaPlace.fireplace.background.ambience)
        onboarding.choose(.sea)
        XCTAssertEqual(onboarding.openingSound.ambience, .ocean)
        onboarding.writeIt()
        XCTAssertTrue(onboarding.openingSound.isOn, "still there while it is written")
        await waitUntil({ onboarding.canHear })
        onboarding.next()
        XCTAssertFalse(onboarding.openingSound.isOn, "the song takes over")
        XCTAssertEqual(onboarding.song?.startsOver(), true, "which doesn't run out under the tutorial")
        onboarding.skip()
        session.pauseAll()
    }

    func testTheStylesModelLoadsBeforeWriteIt() {
        let fake = FakeGeneratorClient()
        let session = start(fake)
        session.onboarding.choose(MusicStyle.bossa)
        XCTAssertEqual(fake.preparedStyles.last, .bossa)
        session.onboarding.skip()
    }

    // MARK: Their song

    func testTheirSongIsWrittenAndHeard() async throws {
        let fake = FakeGeneratorClient()
        fake.delay = .milliseconds(300)
        let session = start(fake), onboarding = session.onboarding
        onboarding.choose(.sea)
        let wanted = onboarding.feeling.draft()
        onboarding.next()
        onboarding.writeIt()   // a double click
        await waitUntil({ onboarding.band == .writing })
        onboarding.next()
        XCTAssertEqual(onboarding.step, .shape, "nothing to hear yet")
        await waitUntil({ onboarding.band == .ready })
        XCTAssertEqual(fake.generateCalls, 1)
        XCTAssertEqual(fake.lastGenerateLength, Feeling.songSeconds)
        XCTAssertEqual(fake.lastGenerateKey, wanted.key)
        XCTAssertEqual(store.active.count, 1)
        XCTAssertEqual(onboarding.song?.isPlaying, false, "it waits for the button")
        XCTAssertEqual(onboarding.celebrationCount, 0)
        XCTAssertFalse(Onboarding.isDone, "closed here, the tutorial comes back")

        onboarding.next()
        XCTAssertEqual(onboarding.step, .arrive)
        XCTAssertNil(onboarding.celebration, "nothing over the first moment of their song")
        XCTAssertNotNil(onboarding.song?.notesRevealed, "its notes draw in")
        onboarding.next()
        XCTAssertNil(onboarding.song?.notesRevealed, "all there for the next step")
        onboarding.skip()
        XCTAssertTrue(Onboarding.isDone)
        XCTAssertEqual(store.active.count, 1)
        session.pauseAll()
    }

    func testAColdModelIsWaitedFor() async {
        let fake = FakeGeneratorClient()
        fake.currentStatus = .loadingModel
        let session = start(fake), onboarding = session.onboarding
        onboarding.writeIt()
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(onboarding.band, .gettingReady)
        XCTAssertEqual(fake.generateCalls, 0)
        fake.currentStatus = .ready
        await waitUntil({ onboarding.band == .ready })
        XCTAssertEqual(fake.generateCalls, 1)
        onboarding.skip()
        session.pauseAll()
    }

    func testALateSongIsSwappedAndAnnouncedAfterwards() async throws {
        let fake = FakeGeneratorClient()
        fake.delay = .milliseconds(900)
        let session = start(fake), onboarding = session.onboarding
        onboarding.lateAfter = 0.2
        onboarding.writeIt()
        await waitUntil({ onboarding.band == .late })
        let own = try XCTUnwrap(onboarding.own)
        onboarding.skipStep(); onboarding.skipStep()   // past the pad and the phrase's note
        XCTAssertEqual(onboarding.step, .arrive)
        XCTAssertEqual(onboarding.band, .earlier(.late))
        XCTAssertFalse(onboarding.song === own)
        XCTAssertEqual(onboarding.celebrationCount, 0, "not theirs: no confetti")
        XCTAssertEqual(store.active.count, 2)
        XCTAssertEqual(Set(store.active.map(\.name)).count, 2, "told apart")
        await waitUntil({ store.projects.first { $0.id == own.project.id }?.versions.isEmpty == false })
        await waitUntil({ !own.isGeneratorBusy })
        try? await Task.sleep(for: .milliseconds(50))   // the announcement follows the last note
        XCTAssertNil(session.toast, "its Open would pull the tutorial's song away")
        onboarding.skip()
        XCTAssertEqual(session.toast?.message, L("“\(own.project.name)” is ready"))
        session.pauseAll()
    }

    func testALateSongThatArrivesIsHeardAfterAll() async {
        let fake = FakeGeneratorClient()
        fake.delay = .milliseconds(500)
        let session = start(fake), onboarding = session.onboarding
        onboarding.lateAfter = 0.1
        onboarding.writeIt()
        await waitUntil({ onboarding.band == .late })
        await waitUntil({ onboarding.band == .ready })
        XCTAssertEqual(store.active.count, 1)
        onboarding.skip()
        session.pauseAll()
    }

    func testWithoutTheModelAReadyMadeSongIsThereAtOnce() throws {
        for style in [MusicStyle.lofi, .bossa] {
            let fake = FakeGeneratorClient()
            fake.currentStatus = .offline(reason: "no model")
            Onboarding.isDone = false
            store = ProjectStore(root: folder.appendingPathComponent(style.rawValue))
            let session = start(fake), onboarding = session.onboarding
            onboarding.choose(style)
            let wanted = onboarding.feeling.draft()
            onboarding.next()
            XCTAssertEqual(onboarding.band, .earlier(.noModel))
            let song = try XCTUnwrap(onboarding.song?.project)
            XCTAssertEqual(song.style, style)
            XCTAssertEqual(song.currentSnapshot?.tempo, wanted.tempo)
            XCTAssertEqual(song.currentSnapshot?.detectedKey, wanted.key)
            XCTAssertEqual(store.active.count, 1)
            XCTAssertEqual(fake.generateCalls, 0)
            onboarding.skip()
            session.pauseAll()
        }
    }

    func testASongThatFailsLeavesOneSongAndNoDeadEnd() async {
        let fake = FakeGeneratorClient()
        fake.failure = FakeGeneratorClient.Failure()
        let session = start(fake), onboarding = session.onboarding
        onboarding.writeIt()
        await waitUntil({ onboarding.band == .earlier(.failed) })
        XCTAssertEqual(store.projects.count, 1, "the empty one is gone")
        XCTAssertEqual(session.activeModel?.project.id, onboarding.song?.project.id)
        onboarding.next()
        XCTAssertEqual(onboarding.step, .arrive)
        XCTAssertEqual(onboarding.celebrationCount, 0)
        onboarding.skip()
        session.pauseAll()
    }

    func testSkippingWhileItIsWrittenPlaysItOnceThere() async {
        let fake = FakeGeneratorClient()
        fake.delay = .milliseconds(400)
        let session = start(fake), onboarding = session.onboarding
        onboarding.writeIt()
        await waitUntil({ onboarding.band == .writing })
        onboarding.skip()
        XCTAssertNil(onboarding.step)
        XCTAssertTrue(Onboarding.isDone)
        await waitUntil({ onboarding.celebration?.kind == .ownSong })
        XCTAssertEqual(session.activeModel?.isPlaying, true)
        session.pauseAll()
    }

    func testSkippingBeforeWriteItLeavesNothingBehind() {
        let fake = FakeGeneratorClient()
        let session = start(fake)
        session.onboarding.words = "rain"
        session.onboarding.skip()
        XCTAssertNil(session.onboarding.song)
        XCTAssertTrue(store.active.isEmpty)
        XCTAssertTrue(Onboarding.isDone)
        XCTAssertEqual(fake.generateCalls, 0)
        XCTAssertEqual(session.onboarding.feeling, Feeling(), "a replay starts afresh")
    }

    func testSkippingTheNoteOrTalkGoesOn() {
        let fake = FakeGeneratorClient()
        fake.currentStatus = .offline(reason: "no model")
        let session = start(fake), onboarding = session.onboarding
        onboarding.next(); onboarding.next(); onboarding.next()
        XCTAssertEqual(onboarding.step, .note)
        onboarding.skipStep()
        XCTAssertEqual(onboarding.step, .talk)
        onboarding.skipStep()
        XCTAssertEqual(onboarding.step, .yours)
        onboarding.next()
        XCTAssertNil(onboarding.step)
        session.pauseAll()
    }

    func testNothingElseWritesUnderTheTutorial() {
        let session = start(FakeGeneratorClient()), onboarding = session.onboarding
        XCTAssertFalse(onboarding.allowsNewProject || onboarding.allowsWriting)
        onboarding.skip()
        XCTAssertTrue(onboarding.allowsNewProject && onboarding.allowsWriting)
    }

    // MARK: Music from the first choice

    func testEveryChoiceIsHeard() async throws {
        let session = start(FakeGeneratorClient()), onboarding = session.onboarding
        XCTAssertNil(onboarding.pad)
        XCTAssertFalse(onboarding.isMusicOn, "nothing plays by itself")
        onboarding.choose(.sea)
        XCTAssertTrue(onboarding.isMusicOn)
        await waitUntil({ onboarding.pad?.isPlaying == true })
        let pad = try XCTUnwrap(onboarding.pad)
        let first = try XCTUnwrap(pad.displayedSnapshot)
        XCTAssertEqual(first.detectedKey, onboarding.feeling.draft().key)
        XCTAssertTrue(first.tracks.filter { $0.id != onboarding.feeling.phraseTrack }.allSatisfy { $0.volume == 0 }, "alone at first")

        onboarding.choose(IdeaBrightness.bright)
        onboarding.choose(IdeaEnergy.lively)
        let wanted = onboarding.feeling.draft()
        await waitUntil({ pad.displayedSnapshot?.detectedKey == wanted.key && pad.displayedSnapshot?.tempo == wanted.tempo })
        XCTAssertTrue(onboarding.pad === pad)
        XCTAssertTrue(pad.isPlaying, "it goes on")
        XCTAssertNotEqual(pad.displayedSnapshot?.tempo, first.tempo)
        XCTAssertEqual(pad.loopRange, 0...pad.duration, "round and round without a pause")
        XCTAssertTrue(pad.isLoopEnabled)

        let loads = pad.audioLoadCount
        onboarding.writeIt()
        XCTAssertTrue(onboarding.pad === pad, "the same phrase, on the next page")
        XCTAssertEqual(pad.audioLoadCount, loads, "without a break")
        onboarding.skip()
        XCTAssertFalse(pad.isPlaying)
        session.pauseAll()
    }

    func testSurpriseMeGoesPastOtherPlaces() async {
        let session = start(FakeGeneratorClient()), onboarding = session.onboarding
        let before = onboarding.feeling.place
        onboarding.surprise()
        let chosen = onboarding.feeling.place
        var seen: [Feeling.Place] = []
        await waitUntil({
            if let place = onboarding.rollingPlace, seen.last != place { seen.append(place) }
            return !seen.isEmpty && onboarding.rollingPlace == nil
        })
        XCTAssertEqual(seen.count, 2)
        XCTAssertFalse(seen.contains(before) || seen.contains(chosen))
        onboarding.skip()
        session.pauseAll()
    }

    func testTheFirstPageCanBeQuiet() async {
        let session = start(FakeGeneratorClient()), onboarding = session.onboarding
        onboarding.toggleMusic()
        XCTAssertTrue(onboarding.isMusicOn, "Play works before any choice")
        await waitUntil({ onboarding.pad?.isPlaying == true })
        onboarding.toggleMusic()
        XCTAssertFalse(onboarding.isMusicOn || onboarding.openingSound.isOn || onboarding.pad?.isPlaying == true)
        onboarding.choose(.fire)
        try? await Task.sleep(for: .milliseconds(400))
        XCTAssertFalse(onboarding.openingSound.isOn || onboarding.pad?.isPlaying == true, "choices stay quiet until Play")
        onboarding.toggleMusic()
        await waitUntil({ onboarding.pad?.isPlaying == true })
        session.pauseAll()
        XCTAssertFalse(onboarding.isMusicOn, "a call")
        onboarding.skip()
    }

    /// The phrase plays until the song's first note, which is on a half bar.
    func testThePhraseLeadsIntoTheSong() async throws {
        let session = start(FakeGeneratorClient()), onboarding = session.onboarding
        onboarding.hearsFirst = true
        onboarding.writeIt()
        await waitUntil({ onboarding.band == .ready })
        let pad = try XCTUnwrap(onboarding.pad), song = try XCTUnwrap(onboarding.song)
        onboarding.next()
        XCTAssertEqual(onboarding.step, .arrive, "the press is answered at once")
        XCTAssertTrue(pad.isPlaying)
        XCTAssertFalse(song.isPlaying)
        await waitUntil({ song.isPlaying })
        XCTAssertFalse(pad.isPlaying)
        XCTAssertNil(onboarding.pad)
        XCTAssertFalse(onboarding.openingSound.isOn)
        onboarding.skip()
        session.pauseAll()

        let grid = BeatGrid(bpm: 60)
        XCTAssertEqual(Onboarding.handOver(at: 0, grid: grid), 2, accuracy: 0.001)
        XCTAssertEqual(Onboarding.handOver(at: 1.5, grid: grid), 2.5, accuracy: 0.001, "a whole beat for the fill")
    }

    func testTheBandAroundThePhrase() throws {
        for style in [MusicStyle.lofi, .bossa] {
            let classes = try XCTUnwrap(MusicKey.pitchClasses["A minor"])
            XCTAssertTrue(TutorialPhrase.bass(key: "A minor", bpm: 70, style: style).allSatisfy { classes.contains($0.pitch % 12) && $0.pitch < 52 })
            XCTAssertFalse(TutorialPhrase.brushes(bpm: 70, style: style).contains { [35, 36].contains($0.pitch) }, "a kick would pump the mix")
            let counts = [TutorialPhrase.Pace.sparse, .medium, .busy].map { TutorialPhrase.notes(key: "A minor", bpm: 70, style: style, pace: $0).count }
            XCTAssertEqual(counts, counts.sorted())
            XCTAssertEqual(Set(counts).count, 3, "Feeling is heard")
        }
    }

    func testTheLanesArriveOneByOne() {
        XCTAssertEqual(TrackID.core.map { NoteRevealMask.share(of: $0, at: 0.375) }, [1, 0.5, 0, 0])
        XCTAssertEqual(NoteRevealMask.share(of: .drums, at: 1), 1)
        XCTAssertEqual(NoteRevealMask.share(of: .keys, at: 0.875), 0.5, "the rest with the last")
    }

    // MARK: Nobody waits for the band

    private func moveThePhrasesNote(_ onboarding: Onboarding) throws {
        let pad = try XCTUnwrap(onboarding.pad)
        var notes = try XCTUnwrap(pad.displayedSnapshot).track(onboarding.noteTrack).notes
        notes[try XCTUnwrap(notes.firstIndex { $0.id == onboarding.targetNote })].pitch += 2
        pad.updateEditingNotes(notes, for: onboarding.noteTrack)
    }

    func testATriedSoundTurnsNextOnWhileTheSongIsWritten() async throws {
        let fake = FakeGeneratorClient()
        fake.delay = .milliseconds(1200)
        let session = start(fake), onboarding = session.onboarding
        onboarding.writeIt()
        onboarding.next()
        XCTAssertEqual(onboarding.step, .shape, "nothing tried yet")
        XCTAssertFalse(onboarding.hasShaped)
        onboarding.pad?.surprise(.piano)
        let sound = try XCTUnwrap(onboarding.pad?.displayedSnapshot?.track(.piano).sound)
        await waitUntil({ onboarding.hasShaped })
        XCTAssertFalse(onboarding.canHear)

        onboarding.next()
        XCTAssertEqual(onboarding.step, .note)
        XCTAssertTrue(onboarding.isWritingUnderNote && onboarding.isOnStage)
        XCTAssertEqual(onboarding.pad?.displayedSnapshot?.track(.piano).sound, sound, "the same phrase, as they shaped it")
        XCTAssertEqual(onboarding.pad?.isPlaying, true)
        onboarding.next()
        XCTAssertEqual(onboarding.step, .note, "the note first")
        try moveThePhrasesNote(onboarding)
        XCTAssertTrue(onboarding.noteMoved)
        XCTAssertEqual(onboarding.celebration?.kind, .note)

        await waitUntil({ onboarding.band == .ready })
        XCTAssertEqual(onboarding.step, .note, "nothing moves by itself")
        onboarding.next()
        XCTAssertEqual(onboarding.step, .arrive)
        XCTAssertNil(onboarding.pad)
        XCTAssertEqual(onboarding.song?.project.currentSnapshot?.track(.piano).sound, sound)
        XCTAssertFalse(onboarding.made.contains(.note), "that note isn't in the song")
        onboarding.next()
        XCTAssertEqual(onboarding.step, .talk, "a note was moved already")
        XCTAssertEqual(store.active.count, 1)
        onboarding.skip()
        session.pauseAll()
    }

    func testAMovedNoteGoesOnWithAnotherSong() async throws {
        let fake = FakeGeneratorClient()
        fake.delay = .seconds(5)
        let session = start(fake), onboarding = session.onboarding
        onboarding.writeIt()
        await waitUntil({ onboarding.band == .writing })
        onboarding.skipStep()
        XCTAssertEqual(onboarding.step, .note, "Skip passes the step, not the tutorial")
        try moveThePhrasesNote(onboarding)
        onboarding.next()
        XCTAssertEqual(onboarding.step, .arrive)
        XCTAssertEqual(onboarding.band, .earlier(.late), "at once, long before it is late")
        XCTAssertNotNil(onboarding.song)
        onboarding.skip()
        session.pauseAll()
    }

    func testLeftOnThePhraseTheWritingIsTakenUpAgain() async throws {
        let fake = FakeGeneratorClient()
        fake.delay = .seconds(5)
        let session = start(fake), onboarding = session.onboarding
        onboarding.writeIt()
        onboarding.skipStep()
        let saved = try XCTUnwrap(OnboardingProgress.load(from: store.root))
        XCTAssertEqual(saved.step, Onboarding.Step.shape.rawValue)
        XCTAssertEqual(saved.song, onboarding.own?.project.id)
        onboarding.skip()
        XCTAssertNil(onboarding.pad)
        XCTAssertNil(onboarding.step)
        session.pauseAll()
    }

    func testEveryPhraseHasANoteToMove() throws {
        for style in [MusicStyle.lofi, .bossa] {
            for key in ["A minor", "F major", "Eb major"] {
                var draft = ProjectDraft()
                (draft.style, draft.key, draft.tempo) = (style, key, 76)
                let song = TutorialPhrase.song(from: draft), pick = try XCTUnwrap(TutorialPhrase.pick(in: song))
                XCTAssertGreaterThanOrEqual(pick.note.pitch, 60, "\(style) \(key): high enough to stand out")
                XCTAssertGreaterThanOrEqual(pick.note.duration, TutorialNote.shortest)
            }
        }
    }

    // MARK: The sound pad

    func testThePadsSoundGoesIntoTheSong() async throws {
        let fake = FakeGeneratorClient()
        fake.delay = .milliseconds(300)
        let session = start(fake), onboarding = session.onboarding
        onboarding.writeIt()
        let pad = try XCTUnwrap(onboarding.pad)
        XCTAssertEqual(onboarding.padTrack, .piano)
        XCTAssertTrue(pad.startsOver(), "the phrase goes round")
        pad.surprise(.piano)
        let found = try XCTUnwrap(pad.displayedSnapshot?.track(.piano).sound)
        await waitUntil({ onboarding.canHear })
        XCTAssertEqual(store.active.count, 1, "the phrase isn't in the library")
        onboarding.next()
        XCTAssertNil(onboarding.pad)
        XCTAssertFalse(pad.isPlaying)
        XCTAssertEqual(onboarding.song?.project.currentSnapshot?.track(.piano).sound, found)
        onboarding.skip()
        session.pauseAll()
    }

    func testALateSongGetsThePadsSoundToo() async throws {
        let fake = FakeGeneratorClient()
        fake.delay = .milliseconds(700)
        let session = start(fake), onboarding = session.onboarding
        onboarding.lateAfter = 0.1
        onboarding.writeIt()
        onboarding.pad?.surprise(.piano)
        let found = try XCTUnwrap(onboarding.pad?.displayedSnapshot?.track(.piano).sound)
        await waitUntil({ onboarding.band == .late })
        let own = try XCTUnwrap(onboarding.own?.project.id)
        onboarding.skipStep(); onboarding.skipStep()
        XCTAssertEqual(onboarding.song?.project.currentSnapshot?.track(.piano).sound, found)
        await waitUntil({ store.projects.first { $0.id == own }?.currentSnapshot != nil })
        XCTAssertEqual(store.projects.first { $0.id == own }?.currentSnapshot?.track(.piano).sound, found)
        onboarding.skip()
        session.pauseAll()
    }

    func testThePhraseIsInTheKey() throws {
        for key in ["A minor", "D minor", "F major", "Bb major"] {
            for style in [MusicStyle.lofi, .bossa] {
                let classes = try XCTUnwrap(MusicKey.pitchClasses[key] ?? MusicKey.pitchClasses["A# major"])
                let notes = TutorialPhrase.notes(key: key, bpm: 70, style: style)
                XCTAssertTrue(notes.allSatisfy { classes.contains($0.pitch % 12) }, "\(key) \(style)")
                XCTAssertTrue(notes.allSatisfy { $0.duration > 0 && $0.start + $0.duration <= 16 * 60 / 70 + 0.01 })
                XCTAssertTrue(notes.allSatisfy { (36...90).contains($0.pitch) })
            }
        }
    }

    // MARK: Fitting a ready-made song, and its note

    func testAReadyMadeSongMovesToTheKeyAndTempo() throws {
        let song = try XCTUnwrap(DemoSongs.tutorialSong)
        var draft = ProjectDraft()
        draft.key = "D minor"
        draft.tempo = 60
        let from = try XCTUnwrap(song.detectedKey), fitted = song.fitted(to: draft)
        XCTAssertEqual(from, "A minor")
        XCTAssertEqual(fitted.tempo, 60)
        XCTAssertEqual(fitted.detectedKey, "D minor")
        XCTAssertEqual(fitted.lengthSeconds, song.lengthSeconds * 72 / 60, accuracy: 0.01)
        for (old, new) in zip(song.tracks, fitted.tracks) {
            let moved = Set(zip(old.notes, new.notes).map { $1.pitch - $0.pitch })
            XCTAssertEqual(moved, [old.id == .drums ? 0 : 5], "\(old.id)")
        }
    }

    func testAMovedNoteStaysInTheKey() throws {
        let aMinor = try XCTUnwrap(MusicKey.pitchClasses["A minor"])
        XCTAssertEqual(TutorialNote.inKey(70, from: 69, of: aMinor), 71, "up a semitone lands on B")
        XCTAssertEqual(TutorialNote.inKey(68, from: 69, of: aMinor), 67, "down lands on G")
        XCTAssertEqual(TutorialNote.inKey(69, from: 69, of: aMinor), 69)
        XCTAssertEqual(TutorialNote.inKey(72, from: 69, of: aMinor), 72)
        for pitch in 30...100 { XCTAssertTrue(aMinor.contains(TutorialNote.inKey(pitch, from: 69, of: aMinor) % 12) || pitch == 69) }
    }

    func testEveryReadyMadeSongHasANoteToMove() throws {
        for style in [MusicStyle.lofi, .bossa] {
            let song = try XCTUnwrap(DemoSongs.tutorialSong(for: style))
            let pick = try XCTUnwrap(TutorialNote.pick(in: song))
            XCTAssertNotEqual(pick.track, .drums)
            XCTAssertGreaterThanOrEqual(pick.note.duration, TutorialNote.shortest)
        }
    }

    // MARK: The stage on every device

    func testTheStageFitsEveryWindow() {
        func plan(_ w: CGFloat, _ h: CGFloat, large: Bool = false, fold: FoldInfo? = nil) -> StagePlan {
            StagePlan(size: CGSize(width: w, height: h), fold: fold, hasLargeText: large)
        }
        XCTAssertTrue(plan(1180, 760).isSideBySide, "Mac")
        XCTAssertTrue(plan(1032, 1000).isSideBySide)
        XCTAssertFalse(plan(820, 1180).isSideBySide, "iPad upright")
        XCTAssertTrue(plan(852, 393).isSideBySide, "iPhone on its side")
        let phone = plan(393, 759)
        XCTAssertFalse(phone.isSideBySide)
        XCTAssertLessThanOrEqual(phone.picture, 759 * 0.4)
        XCTAssertEqual(plan(393, 420).picture, 0, "the keyboard is up on a small one: the field comes first")
        XCTAssertEqual(plan(393, 759, large: true).picture, 0)
        for (w, h) in [(1180, 760), (900, 600), (820, 1180), (393, 759), (320, 568), (852, 393)] as [(CGFloat, CGFloat)] {
            let p = plan(w, h)
            XCTAssertGreaterThanOrEqual(p.isSideBySide ? w - p.picture : h - p.picture, p.isSideBySide ? 340 : StagePlan.controlsHeight, "\(w)×\(h)")
        }
    }

    func testTheStageKeepsClearOfTheFold() {
        let book = StagePlan(size: CGSize(width: 900, height: 700),
                             fold: FoldInfo(axis: .vertical, isHalfFolded: true, frame: CGRect(x: 440, y: 0, width: 20, height: 700)),
                             hasLargeText: false)
        XCTAssertEqual(book, StagePlan(isSideBySide: true, picture: 440, gap: 20))
        let laptop = FoldInfo(axis: .horizontal, isHalfFolded: true, frame: CGRect(x: 0, y: 440, width: 700, height: 20))
        XCTAssertEqual(StagePlan(size: CGSize(width: 700, height: 900), fold: laptop, hasLargeText: true),
                       StagePlan(isSideBySide: false, picture: 440, gap: 20))
        let typing = StagePlan(size: CGSize(width: 700, height: 560), fold: laptop, hasLargeText: false)
        XCTAssertLessThan(typing.picture, 440, "the keyboard is on the lower page: both move above it")
    }
}
