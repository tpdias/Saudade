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
                               // Or a number or a path counts as a file to open, and no window opens.
                               "-NSTreatUnknownArgumentsAsOpen", "NO"]
        // The others start on the library, whether or not this Mac has seen the tutorial.
        if !name.contains("Tutorial") { app.launchArguments += ["-lfb.onboarding.done", "YES"] }
        // The tutorial's tests start on their step.
        if name.contains("TutorialsFirstStep") { app.launchArguments += ["--onboarding-step", "1"] }
        if name.contains("TutorialsNoteStep") { app.launchArguments += ["--onboarding-step", "4"] }
        if name.contains("TutorialGoesOn") { app.launchArguments += ["--onboarding-step", "2", "--fake-delay", "25"] }
        // Explore is offered, whatever this Mac's own setting is.
        if name.contains("TutorialFromAPlace") { app.launchArguments += ["--onboarding-step", "1", "-lfb.explore", "()"] }
        app.launch()
    }

    override func tearDownWithError() throws {
        app.terminate()
        try? FileManager.default.removeItem(at: dataDir)
    }

    // MARK: helpers

    /// The liner-note line above the song's title ("Lo-Fi · A minor · 72 BPM · 1:30 · Take 2").
    private func hasVersion(_ n: Int, timeout: TimeInterval = 10) -> Bool {
        let predicate = NSPredicate(format: "label ENDSWITH[c] %@ OR value ENDSWITH[c] %@", "· Take \(n)", "· Take \(n)")
        let element = app.staticTexts.matching(identifier: "project-subtitle").matching(predicate).firstMatch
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
        openInspectorTab("Versions")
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

    func testTheDeleteKeyDeletesTheSelectedNotes() {
        makeProjectWithSong()
        trackRow("Guitar").doubleClick()
        XCTAssertTrue(app.buttons["roll-done"].waitForExistence(timeout: 5), "piano roll did not open")
        app.typeKey("a", modifierFlags: .command)
        XCTAssertTrue(app.sliders["roll-loudness"].waitForExistence(timeout: 5), "nothing selected")
        app.typeKey(.delete, modifierFlags: [])
        XCTAssertTrue(app.sliders["roll-loudness"].waitForNonExistence(timeout: 5), "the notes are still there")
        app.buttons["roll-done"].click()   // the edits become a take on Done
        XCTAssertTrue(hasVersion(2, timeout: 5))
    }

    // MARK: accessibility audits

    /// Apple's automated audit: unlabeled elements, wrong traits, clipped text, tiny hit areas.
    /// Contrast is left to the Increase Contrast tokens (the audit's contrast check flags the
    /// intentionally quiet secondary text), and so is element detection: the piano roll's canvases
    /// are drawn, not controls, and `NoteAccessibilityLayer` exposes their notes. It is also slow
    /// enough to run the audit out of time.
    private func audit(_ screen: String, for types: XCUIAccessibilityAuditType = .all.subtracting([.contrast, .elementDetection])) throws {
        try app.performAccessibilityAudit(for: types) { issue in
            guard let element = issue.element else { return true }   // a mismatch inside the system's own tree
            switch element.elementType {
            case .window, .group, .splitGroup, .scrollView, .valueIndicator: return true   // containers and slider parts
            case .helpTag: return true                           // the system's tooltip, when the pointer rests on a button
            case .other: return true                             // containers, and drawings that carry a label
            case .popUpButton, .menuButton: return issue.compactDescription == "Action is missing"   // the system's menus
            default:
                print("AUDIT", screen, issue.compactDescription, element.elementType.rawValue, element.identifier, element.label, element.frame)
                return false
            }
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

    /// The inspector's tab by its title.
    private func openInspectorTab(_ title: String) {
        let tab = app.tabs[title].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "no \(title) tab in the inspector")
        tab.click()
    }

    func testAccessibilityAuditOfTalk() throws {
        makeProjectWithSong()
        openInspectorTab("Talk")
        XCTAssertTrue(app.descendants(matching: .any)["talk"].waitForExistence(timeout: 5), "Talk did not open")
        try audit("talk")
    }

    /// A wish is heard three ways; one is kept, and taken back.
    func testKeepingOneOfThreeWays() throws {
        makeProjectWithSong()
        openInspectorTab("Talk")
        let field = app.descendants(matching: .any)["talk-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Talk did not open")
        field.click()
        field.typeText("softer drums")
        XCTAssertTrue(app.descendants(matching: .any)["talk-understood"].waitForExistence(timeout: 5), "nothing understood while typing")
        field.typeKey("a", modifierFlags: .command)
        field.typeText("make it feel like Lisbon at night\r")
        let keep = app.buttons["talk-keep-way"]
        XCTAssertTrue(keep.waitForExistence(timeout: 10), "no three ways")
        XCTAssertFalse(keep.isEnabled, "nothing is picked yet")
        app.buttons["Bold"].firstMatch.click()
        keepPicture("three ways, bold")
        XCTAssertTrue(keep.isEnabled)
        keep.click()
        let undo = app.buttons["talk-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no card after keeping one")
        XCTAssertFalse(keep.exists)
        undo.click()
        XCTAssertTrue(app.staticTexts["Undone"].firstMatch.waitForExistence(timeout: 5), "not taken back")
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

    func testAccessibilityAuditOfTheTutorialsFirstStep() throws {
        XCTAssertTrue(app.buttons["onboarding-next"].waitForExistence(timeout: 10), "no tutorial")
        try audit("tutorial: what do you miss")
    }

    func testAccessibilityAuditOfTheTutorialsNoteStep() throws {
        XCTAssertTrue(app.buttons["onboarding-next"].waitForExistence(timeout: 15), "the note step didn't show")
        XCTAssertTrue(app.buttons["roll-done"].exists, "the piano roll isn't open on the note step")
        app.buttons["onboarding-loop"].click()   // stopped, and one check at a time: a real song's
        // hundreds of notes are each an element, and an audit has 15 seconds.
        for types: XCUIAccessibilityAuditType in [.parentChild, .action, .hitRegion, .sufficientElementDescription] {
            try audit("tutorial: note", for: types)
        }
    }

    /// The whole way: a place, the pad while the band writes, the song, and on to the Library.
    func testTheTutorialFromAPlaceToTheLibrary() throws {
        let next = app.buttons["onboarding-next"], skip = app.buttons["onboarding-skip"]
        XCTAssertTrue(next.waitForExistence(timeout: 10), "no tutorial")
        app.buttons["Sea"].firstMatch.click()
        next.click()

        XCTAssertTrue(app.staticTexts["Shape your sound"].waitForExistence(timeout: 5), "no pad")
        let ready = expectation(for: NSPredicate(format: "label == 'Hear Your Song' AND isEnabled == true"), evaluatedWith: next)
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

    /// Nobody waits for the band: on from the pad to a note of the phrase, and to the song from there.
    func testTheTutorialGoesOnWhileTheSongIsWritten() throws {
        let next = app.buttons["onboarding-next"]
        XCTAssertTrue(app.staticTexts["Shape your sound"].waitForExistence(timeout: 15), "no pad")
        wait(for: [expectation(for: NSPredicate(format: "label == 'Next' AND isEnabled == true"), evaluatedWith: next)], timeout: 8)
        next.click()

        XCTAssertTrue(app.staticTexts["Change a note"].waitForExistence(timeout: 5), "still at the pad")
        XCTAssertFalse(next.isEnabled, "nothing to go on to yet")
        try audit("tutorial: the phrase's note")
        let note = app.descendants(matching: .any)["onboarding-phrase-note"].firstMatch
        let middle = note.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.click(forDuration: 0.1, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -40)))
        XCTAssertTrue(app.staticTexts["Nice!"].waitForExistence(timeout: 3), "the note didn't move")
        XCTAssertTrue(next.isEnabled)
        keepPicture("tutorial: the phrase's note")
        wait(for: [expectation(for: NSPredicate(format: "label == 'Hear Your Song'"), evaluatedWith: next)], timeout: 30)
        next.click()
        XCTAssertTrue(app.staticTexts["Here it is"].waitForExistence(timeout: 10), "the song didn't open")
        next.click()
        XCTAssertTrue(app.staticTexts["Ask for a change"].waitForExistence(timeout: 10), "a note was moved already: on to Talk")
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
            .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Writing ahead", "Writing ahead")).firstMatch
        XCTAssertTrue(onAir.waitForExistence(timeout: 20), "the Radio never started playing")
    }

    /// The Radio left playing puts the mini player under the song; Talk's field and the song's
    /// own controls stay above it.
    func testTheMiniPlayerCoversNeitherTalkNorTheTransport() {
        makeProjectWithSong()
        openRadioAndTuneIn()
        app.outlines.firstMatch.staticTexts["Untitled Track 1"].firstMatch.click()
        let bar = app.buttons["mini-radio-toggle"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "no mini player over the song")
        openInspectorTab("Talk")
        let send = app.buttons["Send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 5), "Talk did not open")
        keepPicture("talk over the mini player")
        XCTAssertLessThanOrEqual(send.frame.maxY, bar.frame.minY, "the mini player covers Talk's field")
        XCTAssertLessThanOrEqual(app.buttons["play"].frame.maxY, bar.frame.minY, "the mini player covers the song's controls")
        // Nor is the room made twice once the inspector is closed.
        let bottom = app.buttons["play"].frame.maxY
        app.buttons["inspector-toggle"].firstMatch.click()
        XCTAssertTrue(send.waitForNonExistence(timeout: 5), "the inspector is still open")
        XCTAssertEqual(app.buttons["play"].frame.maxY, bottom, accuracy: 1)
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

    /// A new song with a stretch of the bass selected.
    private func selectASection() {
        makeProjectWithSong()
        let row = trackRow("Bass")
        let from = row.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5))
        let to = row.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        from.click(forDuration: 0.1, thenDragTo: to)
        XCTAssertTrue(app.buttons["Delete"].firstMatch.waitForExistence(timeout: 5), "no section bar after dragging on the lane")
    }

    func testSelectingASectionAndDeletingItMakesAVersion() {
        selectASection()
        app.buttons["Delete"].firstMatch.click()
        XCTAssertTrue(hasVersion(2, timeout: 5))
    }

    func testTheDeleteKeyDeletesASelectedSection() {
        selectASection()
        app.typeKey(.delete, modifierFlags: [])
        XCTAssertTrue(hasVersion(2, timeout: 5))
    }
}
