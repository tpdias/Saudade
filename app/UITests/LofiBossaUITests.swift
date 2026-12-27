import XCTest

/// Drives the real app with `--fake-generator` (instant, deterministic songs: no Python
/// server) and a throwaway data folder, so these never touch the real library.
final class LofiBossaUITests: XCTestCase {
    private var app: XCUIApplication!
    private var dataDir: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        dataDir = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-ui-\(UUID().uuidString)")
        app = XCUIApplication()
        // Ignore saved window state: a run that ended with the window closed would otherwise
        // relaunch with no window at all.
        app.launchArguments = ["--fake-generator", "--mute", "--data-dir", dataDir.path, "--window", "1300x800",
                               "-ApplePersistenceIgnoreState", "YES", "--no-splash",
                               // Or a relaunch takes the data folder for a file to open, and shows no window.
                               "-NSTreatUnknownArgumentsAsOpen", "NO"]
        app.launch()
    }

    override func tearDownWithError() throws {
        app.terminate()
        try? FileManager.default.removeItem(at: dataDir)
    }

    // MARK: helpers

    /// The toolbar title's subtitle ("Lo-Fi · 0:46 · Version 2 · Saved"). Looked up by text on
    /// any element type, because a toolbar can expose it as something other than a StaticText
    /// and drop the identifier.
    private func hasVersion(_ n: Int, timeout: TimeInterval = 10) -> Bool {
        let predicate = NSPredicate(format: "label CONTAINS %@ OR title CONTAINS %@ OR value CONTAINS %@",
                                    "Version \(n) ·", "Version \(n) ·", "Version \(n) ·")
        let element = app.descendants(matching: .any).matching(predicate).firstMatch
        if element.waitForExistence(timeout: timeout) { return true }
        // Leave the accessibility tree in the log so a wrong query can be fixed from the output.
        print("ACCESSIBILITY TREE", app.debugDescription)
        return false
    }

    /// New project, then Generate; returns once version 1 exists.
    private func makeProjectWithSong() {
        app.typeKey("n", modifierFlags: .command)   // File ▸ New Project: style, then settings
        let next = app.buttons["new-project-next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10), "the New Project sheet did not open")
        next.click()
        app.buttons["new-project-create"].click()
        let generate = app.buttons["generate"]
        XCTAssertTrue(generate.waitForExistence(timeout: 10), "project stage did not open")
        XCTAssertTrue(generate.isEnabled)
        generate.click()
        XCTAssertTrue(hasVersion(1), "no version after generating")
    }

    private func trackRow(_ name: String) -> XCUIElement { app.groups["\(name) track"].firstMatch }

    // MARK: tests

    func testGenerateFillsFourTracksAndMakesVersionOne() {
        makeProjectWithSong()
        for name in ["Piano", "Guitar", "Bass", "Drums"] {
            XCTAssertTrue(trackRow(name).waitForExistence(timeout: 5), "\(name) row is missing")
        }
    }

    func testPlayAndPauseButton() {
        makeProjectWithSong()
        let play = app.buttons["play"]
        XCTAssertEqual(play.label, "Play")
        play.click()
        XCTAssertEqual(play.label, "Pause")
        play.click()
        XCTAssertEqual(play.label, "Play")
    }

    func testListeningToAnOlderVersionAndGoingBack() {
        makeProjectWithSong()
        app.buttons["generate"].click()
        XCTAssertTrue(hasVersion(2))
        app.radioButtons["Versions"].firstMatch.click()
        app.buttons["version-play-1"].click()
        let back = app.buttons["Back to Current"]
        XCTAssertTrue(back.waitForExistence(timeout: 5), "no listening banner")
        back.click()
        XCTAssertFalse(back.exists)
    }

    func testPianoRollOpensZoomsAndCloses() {
        makeProjectWithSong()
        trackRow("Guitar").doubleClick()
        let done = app.buttons["roll-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5), "piano roll did not open")
        let zoom = app.sliders["roll-zoom"]
        XCTAssertTrue(zoom.exists)
        zoom.adjust(toNormalizedSliderPosition: 0.6)
        XCTAssertGreaterThan((zoom.normalizedSliderPosition), 0.3)
        done.click()
        XCTAssertFalse(done.exists)
    }

    // MARK: accessibility audits

    /// Apple's automated audit: unlabeled elements, wrong traits, clipped text, tiny hit areas.
    /// Contrast is left to the Increase Contrast tokens (the audit's contrast check flags the
    /// intentionally quiet secondary text).
    private func audit(_ screen: String) throws {
        try app.performAccessibilityAudit(for: .all.subtracting(.contrast)) { issue in
            // The piano-roll's canvases are drawn, not controls; their notes are exposed by
            // `NoteAccessibilityLayer`, which can sit partly outside the visible roll.
            issue.auditType == .elementDetection
        }
    }

    func testAccessibilityAuditOfTheLibrary() throws {
        try audit("library")
    }

    func testAccessibilityAuditOfTheProject() throws {
        makeProjectWithSong()
        try audit("project")
    }

    func testAccessibilityAuditOfThePianoRoll() throws {
        makeProjectWithSong()
        trackRow("Guitar").doubleClick()
        XCTAssertTrue(app.buttons["roll-done"].waitForExistence(timeout: 5), "piano roll did not open")
        try audit("piano roll")
    }

    /// The inspector's tab by its title (a segmented picker's segments are radio buttons on the Mac).
    private func openInspectorTab(_ title: String) {
        let tab = app.radioButtons[title].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "no \(title) tab in the inspector")
        tab.click()
    }

    func testAccessibilityAuditOfTalk() throws {
        makeProjectWithSong()
        openInspectorTab("Talk")
        XCTAssertTrue(app.descendants(matching: .any)["talk"].waitForExistence(timeout: 5), "Talk did not open")
        try audit("talk")
    }

    func testAccessibilityAuditOfVersions() throws {
        makeProjectWithSong()
        openInspectorTab("Versions")
        try audit("versions")
    }

    func testAccessibilityAuditOfTheNewSongSheet() throws {
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(app.buttons["new-project-next"].waitForExistence(timeout: 10), "the New Project sheet did not open")
        try audit("new song: style")
        app.buttons["new-project-next"].click()
        XCTAssertTrue(app.buttons["new-project-create"].waitForExistence(timeout: 5))
        try audit("new song: settings")
    }

    // MARK: The tutorial

    /// Relaunches on a tutorial step (`--onboarding-step N`), with the real tutorial song.
    private func relaunchOnTutorialStep(_ step: Int) {
        app.terminate()
        app.launchArguments += ["--onboarding-step", "\(step)"]
        app.launch()
    }

    func testAccessibilityAuditOfTheTutorialsFirstStep() throws {
        relaunchOnTutorialStep(1)
        XCTAssertTrue(app.buttons["onboarding-next"].waitForExistence(timeout: 10), "no tutorial")
        try audit("tutorial: what do you miss")
    }

    func testAccessibilityAuditOfTheTutorialsNoteStep() throws {
        relaunchOnTutorialStep(4)
        XCTAssertTrue(app.buttons["onboarding-next"].waitForExistence(timeout: 15), "the note step didn't show")
        XCTAssertTrue(app.buttons["roll-done"].exists, "the piano roll isn't open on the note step")
        try audit("tutorial: note")
    }

    /// The whole way: a place, the pad while the band writes, the song, and on to the Library.
    func testTheTutorialFromAPlaceToTheLibrary() throws {
        app.launchArguments += ["-lfb.explore", "()"]   // offered, whatever this Mac's own setting is
        relaunchOnTutorialStep(1)
        let next = app.buttons["onboarding-next"], skip = app.buttons["onboarding-skip"]
        XCTAssertTrue(next.waitForExistence(timeout: 10), "no tutorial")
        app.buttons["Sea"].firstMatch.click()
        next.click()

        XCTAssertTrue(app.staticTexts["Shape your sound"].waitForExistence(timeout: 5), "no pad")
        let ready = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: next)
        wait(for: [ready], timeout: 30)
        keepPicture("tutorial: shape")
        try audit("tutorial: shape your sound")
        next.click()

        XCTAssertTrue(app.staticTexts["Here it is"].waitForExistence(timeout: 10), "the song didn't open")
        next.click()
        XCTAssertTrue(app.buttons["roll-done"].waitForExistence(timeout: 10), "no note step")
        skip.click()
        XCTAssertTrue(app.staticTexts["Ask for a change"].waitForExistence(timeout: 10), "no Talk step")
        skip.click()

        XCTAssertTrue(app.staticTexts["It's yours"].waitForExistence(timeout: 5), "no last page")
        keepPicture("tutorial: yours")
        try audit("tutorial: yours")
        app.buttons["onboarding-explore"].click()
        XCTAssertTrue(app.buttons["explore-mixer"].waitForExistence(timeout: 5), "no Explore card in the Library")
        XCTAssertFalse(next.exists, "the tutorial is still there")
        keepPicture("tutorial: library")
    }

    private func keepPicture(_ name: String) {
        let picture = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    // MARK: Radio

    private func openRadioAndTuneIn() {
        // A sidebar row drops its identifier on the Mac, so the row is found by its title.
        let entry = app.outlines.firstMatch.staticTexts["Radio"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10), "no Radio in the sidebar")
        entry.click()
        let play = app.buttons["radio-play"]
        XCTAssertTrue(play.waitForExistence(timeout: 5), "the Radio did not open")
        play.click()
        let onAir = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Writing ahead")).firstMatch
        XCTAssertTrue(onAir.waitForExistence(timeout: 20), "the Radio never started playing")
    }

    func testRadioPlaysSkipsAndSavesASong() {
        openRadioAndTuneIn()
        let skip = app.buttons["radio-skip"]
        XCTAssertTrue(skip.isEnabled)
        skip.click()
        // Songs have names now, not numbers: the skipped song moves to Recently Played.
        XCTAssertTrue(app.buttons["radio-history-save-1"].waitForExistence(timeout: 20), "Next Song didn't start song 2")

        let save = app.buttons["radio-save"]
        let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: save)
        XCTAssertEqual(XCTWaiter().wait(for: [playing], timeout: 20), .completed, "song 2 never started")
        save.click()
        let open = app.buttons["radio-open-saved"]
        XCTAssertTrue(open.waitForExistence(timeout: 5), "no confirmation after Save Song")
        open.click()
        XCTAssertTrue(hasVersion(1), "the saved song didn't open as a project with a version")
    }

    func testAccessibilityAuditOfTheRadio() throws {
        openRadioAndTuneIn()
        try audit("radio")
    }

    func testSelectingASectionAndDeletingItMakesAVersion() {
        makeProjectWithSong()
        let row = trackRow("Bass")
        let from = row.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5))
        let to = row.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        from.click(forDuration: 0.1, thenDragTo: to)
        let delete = app.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "no section pill after dragging on the lane")
        delete.click()
        XCTAssertTrue(hasVersion(2, timeout: 5))
    }
}
