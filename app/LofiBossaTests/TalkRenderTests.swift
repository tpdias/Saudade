#if os(macOS)
import SwiftUI
import XCTest
@testable import LofiBossa

/// Draws Talk's bubbles in a real window at the narrowest widths it has, light and dark, and checks
/// nothing is wider than its place. The pictures go to `saudade-talk` in the temporary folder.
@MainActor
final class TalkRenderTests: XCTestCase {
    private var folder: URL!
    private var model: ProjectViewModel!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-talk-\(UUID().uuidString)")
        let store = ProjectStore(root: folder)
        var project = store.create(style: .lofi)
        let version = Version(number: 1, createdAt: .now, kind: .newTake(seed: 17), changedTracks: [],
                              snapshot: try XCTUnwrap(DemoSongs.tutorialSong))
        project.versions = [version]
        project.currentVersionID = version.id
        store.update(project)
        model = ProjectViewModel(project: project, store: store, generator: FakeGeneratorClient())
        model.chat = SongChat(model: model, responder: nil)
    }

    override func tearDown() async throws {
        model.teardown()
        try? FileManager.default.removeItem(at: folder)
    }

    private func draw(_ name: String, width: CGFloat, height: CGFloat = 900, dark: Bool = false) async throws {
        let view = TalkView(model: model).saudadeStyle(.lofi).frame(width: width, height: height).background(Color.canvas)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: -4000, y: 0, width: width, height: height), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertLessThanOrEqual(host.fittingSize.width, width + 0.5, name)
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("saudade-talk")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try bitmap.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("\(name).png"))
    }

    func testAnswers() async throws {
        for message in ["why does it sound sad?", "when does the guitar come in?", "what does wobble do?", "softer drums"] { await model.chat.send(message) }
        try await draw("answers-240", width: 240, height: 1150)
        try await draw("answers-390-dark", width: 390, dark: true)
    }

    func testABandMeeting() async throws {
        try await draw("empty-390", width: 390)
        model.chat.meetingPace = 0
        await model.chat.send("What does the band think?")
        for _ in 0..<300 where model.chat.meeting != nil { try? await Task.sleep(for: .milliseconds(5)) }
        try await draw("meeting-390", width: 390)
    }

    func testANoteWaiting() async throws {
        model.chat.leaveNote()
        try await draw("note-240", width: 240)
    }

    func testAPartOfTheSong() async throws {
        await model.chat.send("the part at 0:20 is too busy")
        await model.chat.send(L("Silent"))
        model.selectSection(track: .piano, from: 8, to: 16)
        await model.chat.send("softer")
        await model.chat.send("add a saxophone")
        try await draw("part-240", width: 240)
        try await draw("part-390-dark", width: 390, dark: true)
    }

    func testAPlanAndASlider() async throws {
        await model.chat.send("something is missing")
        try await draw("plan-240", width: 240)
        try await draw("plan-390", width: 390)
        await model.chat.send("softer drums")
        try await draw("slider-240-dark", width: 240, dark: true)
    }
}
#endif
