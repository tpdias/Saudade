import XCTest
@testable import LofiBossa

/// What the library does to a song that is open, playing in the mini player, waiting in line or
/// still being written has to reach that song's view model too, or its next save undoes it.
@MainActor
final class LiveSongTests: XCTestCase {
    private var folder: URL!
    private var store: ProjectStore!
    private var generator: FakeGeneratorClient!
    private var session: AppSession!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-live-\(UUID().uuidString)")
        store = ProjectStore(root: folder)
        generator = FakeGeneratorClient()
        session = AppSession(store: store, generator: generator)
    }

    override func tearDown() async throws {
        session.pauseAll()
        session = nil   // XCTest keeps this test until the run ends: its engine would play on
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: helpers

    private func waitUntilIdle(_ model: ProjectViewModel, line: UInt = #line) async {
        for _ in 0..<400 where model.isGeneratorBusy { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.isGeneratorBusy, "still busy", line: line)
    }

    /// A song with one take, open.
    private func openSong(_ name: String) async throws -> ProjectViewModel {
        var project = store.create(name: name, style: .bossa)
        project.lengthSeconds = 20
        store.update(project)
        session.open(project)
        let model = try XCTUnwrap(session.activeModel)
        model.generate()
        await waitUntilIdle(model)
        return model
    }

    private func stored(_ model: ProjectViewModel) throws -> Project {
        try XCTUnwrap(store.projects.first { $0.id == model.project.id })
    }

    /// Renames and moves the song in the library, lets it save again, and checks both stayed.
    private func checkLibraryChangesStay(_ model: ProjectViewModel, line: UInt = #line, save: () async -> Void) async throws {
        let rain = store.createFolder(name: "Rain")
        session.rename(model.project.id, to: "  New name ")
        session.move(model.project.id, to: rain.id)
        XCTAssertEqual(model.project.name, "New name", line: line)
        await save()
        let song = try stored(model)
        XCTAssertEqual(song.name, "New name", line: line)
        XCTAssertEqual(song.folderID, rain.id, line: line)
        session.deleteFolder(rain.id)
        await save()
        XCTAssertNil(try stored(model).folderID, line: line)
    }

    // MARK: rename and move

    func testLibraryChangesStayOnTheOpenSong() async throws {
        let model = try await openSong("Open")
        try await checkLibraryChangesStay(model) { model.setVolume(.random(in: 0...1), for: .piano) }
    }

    func testLibraryChangesStayOnTheSongInTheMiniPlayer() async throws {
        let model = try await openSong("Playing")
        model.play()
        session.selection = .allProjects
        try await checkLibraryChangesStay(model) { model.setVolume(.random(in: 0...1), for: .piano) }
    }

    func testLibraryChangesStayOnASongStillBeingWritten() async throws {
        let model = try await openSong("Writing")
        generator.delay = .milliseconds(150)
        model.generate()
        session.selection = .allProjects
        let rain = store.createFolder(name: "Rain")
        session.rename(model.project.id, to: "New name")
        session.move(model.project.id, to: rain.id)
        await waitUntilIdle(model)
        let song = try stored(model)
        XCTAssertEqual(song.name, "New name")
        XCTAssertEqual(song.folderID, rain.id)
        XCTAssertEqual(song.versions.count, 2)
    }

    /// The mini player's close button leaves a song that is also being written: it is still live.
    func testASongClosedInTheMiniPlayerWhileWritingIsStillLive() async throws {
        let model = try await openSong("Closed")
        generator.delay = .milliseconds(150)
        model.play()
        model.generate()
        session.selection = .allProjects
        session.stopBackground()
        XCTAssertTrue(session.liveModel(for: model.project.id) === model)
        session.rename(model.project.id, to: "New name")
        await waitUntilIdle(model)
        XCTAssertEqual(try stored(model).name, "New name")
    }

    func testRenamingWithAnOldCopyKeepsTheTakeWrittenSince() async throws {
        let model = try await openSong("Old copy")
        let old = model.project
        model.generate()
        await waitUntilIdle(model)
        store.rename(old, to: "New name")
        XCTAssertEqual(try stored(model).versions.count, 2)
        store.moveToTrash(old)
        XCTAssertEqual(try stored(model).versions.count, 2)
    }

    // MARK: delete and Undo

    func testDeletingASongBeingWrittenCancelsItAndUndoBringsItBack() async throws {
        let model = try await openSong("Writing")
        let before = try stored(model)
        generator.delay = .milliseconds(150)
        model.generate()
        session.selection = .allProjects
        session.delete(before.id)
        XCTAssertNil(session.liveModel(for: before.id))
        await waitUntilIdle(model)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNotNil(try stored(model).deletedAt, "the deleted song came back")

        try XCTUnwrap(session.toast?.action).perform()   // Undo
        let song = try stored(model)
        XCTAssertNil(song.deletedAt)
        XCTAssertEqual(song.versions, before.versions)
        XCTAssertEqual(song.currentVersionID, before.currentVersionID)
        XCTAssertEqual(song.name, "Writing")
    }

    func testDeletingAQueuedSongLeavesTheLineAndTheNextOneStarts() async throws {
        let first = try await openSong("First"), queued = try await openSong("Queued"), last = try await openSong("Last")
        generator.delay = .milliseconds(200)
        let calls = generator.generateCalls
        for model in [first, queued, last] {
            session.open(model.project)
            session.activeModel?.generate()
        }
        session.selection = .allProjects
        XCTAssertEqual(session.liveModel(for: queued.project.id)?.queuePosition, 1)
        session.delete(queued.project.id)
        XCTAssertEqual(session.generationQueue.count(of: queued.project.id), 0)
        let writing = try XCTUnwrap(session.liveModel(for: last.project.id))
        await waitUntilIdle(writing)
        XCTAssertEqual(generator.generateCalls, calls + 2)
        XCTAssertEqual(try stored(queued).versions.count, 1)
        XCTAssertEqual(try stored(last).versions.count, 2)
    }

    func testDeletingTheSongBeingWrittenStartsTheNextInLine() async throws {
        let first = try await openSong("First"), next = try await openSong("Next")
        generator.delay = .milliseconds(150)
        for model in [first, next] { session.open(model.project); session.activeModel?.generate() }
        session.delete(first.project.id)
        let writing = try XCTUnwrap(session.activeModel)
        await waitUntilIdle(writing)
        XCTAssertEqual(writing.project.versions.count, 2)
        XCTAssertEqual(try stored(first).versions.count, 1)
    }

    func testDeletingThePlayingSongStopsIt() async throws {
        let model = try await openSong("Playing")
        model.play()
        session.selection = .allProjects
        session.delete(model.project.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertNil(session.backgroundModel)
        model.setVolume(0.3, for: .piano)
        XCTAssertNotNil(try stored(model).deletedAt)
    }

    /// Deleting from the song's own More menu (iPhone, Duo), with the piano roll open.
    func testDeletingTheOpenSongKeepsTheRollsEditsForUndo() async throws {
        let model = try await openSong("Open")
        var notes = try XCTUnwrap(model.project.currentSnapshot?.track(.piano).notes)
        notes[0].pitch += 2
        model.openEditor(for: .piano)
        model.updateEditingNotes(notes, for: .piano)
        session.delete(model.project.id)
        XCTAssertEqual(session.selection, .allProjects)
        XCTAssertNil(session.activeModel)
        try XCTUnwrap(session.toast?.action).perform()
        let song = try stored(model)
        XCTAssertNil(song.deletedAt)
        XCTAssertEqual(song.versions.count, 2)
        XCTAssertEqual(song.currentSnapshot?.track(.piano).notes, notes)
    }

    /// A deleted song's Talk (or anything else still holding it) can't start another take.
    func testADeletedSongWritesNothingMore() async throws {
        let model = try await openSong("Gone")
        let calls = generator.generateCalls
        session.delete(model.project.id)
        model.generate(); model.extend(); model.rewrite(.bass)
        XCTAssertFalse(model.isGeneratorBusy)
        XCTAssertEqual(generator.generateCalls, calls)
    }

    // MARK: a take left writing

    private func waitFor(_ what: String, line: UInt = #line, _ done: () -> Bool) async {
        for _ in 0..<400 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(done(), what, line: line)
    }

    private func writeInParts() {
        generator.partialLengths = [8, 14]
        generator.partialDelay = .milliseconds(150)
        generator.delay = .milliseconds(50)
    }

    func testATakeLeftWritingFinishesSilentlyAndSaysSo() async throws {
        let model = try await openSong("Away"), other = try await openSong("Other")
        writeInParts()
        session.open(model.project)
        let away = try XCTUnwrap(session.activeModel)
        away.generate()
        session.open(other.project)
        let front = try XCTUnwrap(session.activeModel)
        front.play()
        await waitFor("the first part") { away.writtenUpTo == 8 }
        XCTAssertFalse(away.isPlaying, "started playing with no controls")
        XCTAssertTrue(front.isPlaying, "stopped the song in front")
        XCTAssertNil(session.toast, "not ready yet")
        await waitUntilIdle(away)
        XCTAssertFalse(away.isPlaying)
        XCTAssertTrue(front.isPlaying)
        let toast = try XCTUnwrap(session.toast)
        XCTAssertTrue(toast.message.contains("Away"))
        try XCTUnwrap(toast.action).perform()   // Open
        XCTAssertEqual(session.activeModel?.project.id, away.project.id)
        XCTAssertEqual(session.activeModel?.project.versions.count, 2)
        front.pause()
    }

    func testATakeInFrontPlaysAndSaysNothing() async throws {
        let model = try await openSong("Front")
        writeInParts()
        model.generate()
        await waitFor("the first part") { model.writtenUpTo == 8 }
        XCTAssertTrue(model.isPlaying)
        await waitUntilIdle(model)
        XCTAssertNil(session.toast)
    }

    /// Playing in the mini player while its next take is written: the music carries on.
    func testANewTakeDoesntInterruptTheMiniPlayer() async throws {
        let model = try await openSong("Playing")
        writeInParts()
        model.play()
        model.generate()
        session.selection = .allProjects
        XCTAssertTrue(session.backgroundModel === model)
        model.seek(to: 12)
        try await Task.sleep(for: .milliseconds(130))
        XCTAssertNil(model.writtenUpTo)
        XCTAssertTrue(model.isPlaying)
        XCTAssertGreaterThanOrEqual(model.position, 11.9)
        await waitUntilIdle(model)
        XCTAssertEqual(try stored(model).versions.count, 2)
        XCTAssertNotNil(session.toast)
        session.stopBackground()
    }

    func testReadyWaitsForTheUndoShowing() async throws {
        let model = try await openSong("Away"), other = try await openSong("Other")
        generator.delay = .milliseconds(100)
        session.open(model.project)
        let away = try XCTUnwrap(session.activeModel)
        away.generate()
        session.selection = .allProjects
        session.delete(other.project.id)
        await waitUntilIdle(away)
        XCTAssertEqual(session.toast?.action?.identifier, "toast-undo")
        session.toast = nil
        XCTAssertEqual(session.toast?.action?.identifier, "toast-open")
        session.toast = nil
        XCTAssertNil(session.toast)
    }

    func testAFailureWhileAwayIsThereOnComingBack() async throws {
        let model = try await openSong("Away")
        generator.delay = .milliseconds(50)
        generator.failure = FakeGeneratorClient.Failure()
        model.generate()
        session.selection = .allProjects
        await waitUntilIdle(model)
        let toast = try XCTUnwrap(session.toast, "it said nothing")
        XCTAssertTrue(toast.message.contains("Away"))
        XCTAssertTrue(toast.isFailure)
        try XCTUnwrap(toast.action).perform()   // Open
        XCTAssertTrue(session.activeModel === model)
        XCTAssertEqual(session.activeModel?.hasFailed, true)
        generator.failure = nil
        model.retry()
        await waitUntilIdle(model)
        XCTAssertEqual(try stored(model).versions.count, 2)
    }

    func testAFailureInFrontOrStoppedSaysNothing() async throws {
        let model = try await openSong("Front")
        generator.failure = FakeGeneratorClient.Failure()
        model.generate()
        await waitUntilIdle(model)
        XCTAssertTrue(model.hasFailed)
        XCTAssertNil(session.toast)

        generator.delay = .milliseconds(100)
        model.generate()
        session.selection = .allProjects
        model.cancelGenerate()
        await waitUntilIdle(model)
        XCTAssertNil(session.toast)
    }

    func testAFailureWaitsForTheUndoShowingUnlessTheSongIsOpenedFirst() async throws {
        let model = try await openSong("Away"), other = try await openSong("Other"), third = try await openSong("Third")
        generator.delay = .milliseconds(100)
        generator.failure = FakeGeneratorClient.Failure()
        for opensFirst in [false, true] {
            session.open(model.project)
            let away = try XCTUnwrap(session.activeModel)
            away.generate()
            session.selection = .allProjects
            session.delete(opensFirst ? third.project.id : other.project.id)
            await waitUntilIdle(away)
            XCTAssertEqual(session.toast?.action?.identifier, "toast-undo")
            if opensFirst { session.open(model.project) }
            session.toast = nil
            XCTAssertEqual(session.toast?.isFailure, opensFirst ? nil : true)
            session.toast = nil
        }
    }

    /// Closing the mini player doesn't lose what happened to the song in it.
    func testAFailureInTheMiniPlayerIsStillThereAfterItIsClosed() async throws {
        let model = try await openSong("Playing")
        model.play()
        generator.delay = .milliseconds(50)
        generator.failure = FakeGeneratorClient.Failure()
        model.generate()
        session.selection = .allProjects
        await waitUntilIdle(model)
        XCTAssertEqual(session.toast?.isFailure, true)
        session.stopBackground()
        session.open(model.project)
        XCTAssertEqual(session.activeModel?.hasFailed, true)
    }

    // MARK: "Writing…" in the library

    func testCardsSayWhichSongIsWrittenAndWhichWaits() async throws {
        let first = try await openSong("First"), next = try await openSong("Next")
        generator.delay = .milliseconds(200)
        for model in [first, next] { session.open(model.project); session.activeModel?.generate() }
        session.selection = .allProjects
        let firstID = first.project.id, nextID = next.project.id
        XCTAssertEqual(session.writingState(of: firstID), .writing)
        XCTAssertEqual(session.writingState(of: nextID), .inLine(1))
        await waitFor("the next one starts") { self.session.writingState(of: nextID) == .writing }
        XCTAssertNil(session.writingState(of: firstID), "done")
        await waitFor("both done") { self.session.writingState(of: nextID) == nil }
        XCTAssertEqual(try stored(next).versions.count, 2)
    }

    /// Writing with another take of its own in line is writing, not waiting.
    func testASongWithAnotherTakeInLineIsStillBeingWritten() async throws {
        let model = try await openSong("Two")
        generator.delay = .milliseconds(100)
        model.generate(); model.generate()
        XCTAssertEqual(model.queuedTakes, 1)
        XCTAssertEqual(session.writingState(of: model.project.id), .writing)
        await waitUntilIdle(model)
        XCTAssertNil(session.writingState(of: model.project.id))
        model.rewrite(.bass)
        XCTAssertEqual(session.writingState(of: model.project.id), .writing)
        await waitUntilIdle(model)
    }

    func testAFailedStoppedOrDeletedSongNoLongerSaysItIsWritten() async throws {
        let first = try await openSong("First"), next = try await openSong("Next")
        generator.delay = .milliseconds(100)
        session.open(first.project)
        let writing = try XCTUnwrap(session.activeModel)
        generator.failure = FakeGeneratorClient.Failure()
        writing.generate()
        session.selection = .allProjects
        await waitUntilIdle(writing)
        XCTAssertNil(session.writingState(of: first.project.id), "failed")

        generator.failure = nil
        session.open(first.project)
        session.activeModel?.generate()
        session.open(next.project)
        let waiting = try XCTUnwrap(session.activeModel)
        waiting.generate()
        XCTAssertEqual(session.writingState(of: next.project.id), .inLine(1))
        waiting.cancelGenerate()
        XCTAssertNil(session.writingState(of: next.project.id), "left the line")
        session.delete(first.project.id)
        XCTAssertNil(session.writingState(of: first.project.id), "deleted")
    }

    // MARK: calls and headphones

    func testPauseAllPausesTheMiniPlayerToo() async throws {
        let model = try await openSong("Playing")
        model.play()
        session.selection = .allProjects
        XCTAssertTrue(session.backgroundModel?.isPlaying == true)
        session.pauseAll()
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(session.backgroundModel === model, "it stays in the mini player")
    }

    func testPauseAllPausesTheOpenSongAndTheRadio() async throws {
        let model = try await openSong("Playing")
        model.play()
        session.pauseAll()
        XCTAssertFalse(model.isPlaying)
        session.playRadio()
        session.pauseAll()
        XCTAssertEqual(session.radio.state, .paused)
        session.radio.stop()
    }

    /// Waiting at the end of what is written when a call comes in: the next part stays quiet.
    func testPauseAllAlsoStopsASongWaitingForItsNextPart() async throws {
        let model = try await openSong("Writing")
        writeInParts()
        generator.partialDelay = .milliseconds(800)
        model.generate()
        await waitFor("the first part") { model.writtenUpTo == 8 }
        model.seek(to: 7.95)
        await waitFor("the end of the first part") { !model.isPlaying }
        session.pauseAll()
        await waitUntilIdle(model)
        XCTAssertFalse(model.isPlaying)
    }

    // MARK: the style, in the inspector

    func testTheStyleAppliesToTheNextTakeOnly() async throws {
        let model = try await openSong("Song")   // bossa
        let before = model.project.currentSnapshot
        model.setStyle(.lofi)
        XCTAssertEqual(model.project.currentSnapshot, before)
        XCTAssertEqual(model.project.versions.count, 1)
        model.generate()
        await waitUntilIdle(model)
        XCTAssertEqual(model.project.currentSnapshot?.style, .lofi)
        XCTAssertEqual(model.project.versions.first?.snapshot.style, .bossa)
    }
}
