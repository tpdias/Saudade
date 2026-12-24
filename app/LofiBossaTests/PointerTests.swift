#if os(macOS)
import SwiftUI
import XCTest
@testable import LofiBossa

/// Real mouse events sent to the controls in a window behind everything else. A gesture that
/// claims every press (a drag with no minimum distance) silently keeps clicks from the tap
/// gestures added after it, which nothing but an actual click shows.
@MainActor
final class PointerTests: XCTestCase {
    func testTheDrawToolAddsANoteWithOneClick() async throws {
        let (model, folder) = try await makeSong()
        defer { model.teardown(); try? FileManager.default.removeItem(at: folder) }
        let window = show(PianoRollView(model: model, track: .guitar, tool: .draw), size: Self.rollSize)
        defer { window.close() }

        await click(window, at: Self.emptySpot)
        await until { !self.guitar(model).isEmpty }
        XCTAssertEqual(guitar(model).count, 1)
        XCTAssertEqual(model.selectedNoteIDs, Set(guitar(model).map(\.id)))

        await click(window, at: Self.emptySpot)   // on that note: selects it, adds nothing
        await settle()
        XCTAssertEqual(guitar(model).count, 1)
    }

    func testTheSelectToolAddsWithADoubleClickAndDeselectsWithOne() async throws {
        let (model, folder) = try await makeSong()
        defer { model.teardown(); try? FileManager.default.removeItem(at: folder) }
        let window = show(PianoRollView(model: model, track: .guitar), size: Self.rollSize)
        defer { window.close() }

        await click(window, at: Self.emptySpot, times: 2)
        await until { !self.guitar(model).isEmpty }
        XCTAssertEqual(guitar(model).count, 1)
        XCTAssertEqual(model.selectedNoteIDs.count, 1)

        await click(window, at: Self.emptySpot, times: 2)   // on the note: never a second one, never deleted
        await settle()
        XCTAssertEqual(guitar(model).count, 1)

        await click(window, at: CGPoint(x: Self.emptySpot.x + 200, y: Self.emptySpot.y + 60))
        await until { model.selectedNoteIDs.isEmpty }
        XCTAssertTrue(model.selectedNoteIDs.isEmpty)
        XCTAssertEqual(guitar(model).count, 1)
    }

    func testADoubleClickResetsAKnobAndASlider() async throws {
        let knob = Box(0.9), slider = Box(0.9)
        let knobWindow = show(Knob(title: "Knob", value: knob.binding, defaultValue: 0.25), size: CGSize(width: 56, height: 80))
        defer { knobWindow.close() }
        let sliderWindow = show(ValueSlider(title: "Slider", value: slider.binding, defaultValue: 0.25), size: CGSize(width: 200, height: 60))
        defer { sliderWindow.close() }

        await click(knobWindow, at: CGPoint(x: 28, y: 22), times: 2)
        await until { knob.value == 0.25 }
        XCTAssertEqual(knob.value, 0.25)

        await click(sliderWindow, at: CGPoint(x: 150, y: 42), times: 2)
        await until { slider.value == 0.25 }
        XCTAssertEqual(slider.value, 0.25)
    }

    // MARK: Helpers

    private static let rollSize = CGSize(width: 1000, height: 560)
    /// From the top left, in the middle of the roll.
    private static let emptySpot = CGPoint(x: 400, y: 280)

    private final class Box {
        var value: Double
        init(_ value: Double) { self.value = value }
        var binding: Binding<Double> { Binding { self.value } set: { self.value = $0 } }
    }

    private func guitar(_ model: ProjectViewModel) -> [Note] {
        model.displayedSnapshot?.tracks.first { $0.id == .guitar }?.notes ?? []
    }

    /// A song whose guitar has no notes, with its piano roll open.
    private func makeSong() async throws -> (ProjectViewModel, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-pointer-\(UUID().uuidString)")
        let store = ProjectStore(root: folder)
        var project = store.create(style: .lofi)
        project.lengthSeconds = 60
        store.update(project)
        let model = ProjectViewModel(project: project, store: store, generator: FakeGeneratorClient())
        model.generate()
        for _ in 0..<500 where model.isGeneratorBusy || model.project.versions.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        model.updateEditingNotes([], for: .guitar)
        XCTAssertTrue(guitar(model).isEmpty)
        model.selectedNoteIDs = []
        return (model, folder)
    }

    private final class Host<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
    private final class KeyWindow: NSWindow {
        override var isKeyWindow: Bool { true }
    }

    private func show(_ view: some View, size: CGSize) -> NSWindow {
        let window = KeyWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = Host(rootView: view.frame(width: size.width, height: size.height))
        window.orderBack(nil)
        return window
    }

    /// `point` is from the top left of the window.
    private func click(_ window: NSWindow, at point: CGPoint, times: Int = 1) async {
        await settle()
        let place = CGPoint(x: point.x, y: window.frame.height - point.y)
        for count in 1...times {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(with: type, location: place, modifierFlags: [],
                                                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                  context: nil, eventNumber: count, clickCount: count, pressure: type == .leftMouseDown ? 1 : 0) {
                    window.sendEvent(event)
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    /// Longer than a double-click takes, so separate clicks stay separate.
    private func settle() async { try? await Task.sleep(for: .milliseconds(900)) }

    private func until(_ done: () -> Bool) async {
        for _ in 0..<100 where !done() { try? await Task.sleep(for: .milliseconds(20)) }
    }
}
#endif
