#if os(macOS)
import SwiftUI
import XCTest
@testable import LofiBossa

/// Pictures of the Mac Project screen for review (the app opens no window when a script launches
/// it). Skipped unless `SAUDADE_RENDER_DIR` is set; run with
/// `TEST_RUNNER_SAUDADE_RENDER_DIR=/some/folder xcodebuild test … -only-testing:LofiBossaTests/ProjectScreenRenderTests`.
/// ImageRenderer draws AppKit-backed controls (sliders, pickers, segmented controls) as
/// placeholders, so those look wrong in the pictures but not in the app.
@MainActor
final class ProjectScreenRenderTests: XCTestCase {
    func testRenderTheProjectScreen() async throws {
        guard let dir = ProcessInfo.processInfo.environment["SAUDADE_RENDER_DIR"] else {
            throw XCTSkip("SAUDADE_RENDER_DIR not set")
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-render-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(root: folder)
        var project = store.create(style: .lofi)
        project.lengthSeconds = 60
        store.update(project)
        let model = ProjectViewModel(project: project, store: store, generator: FakeGeneratorClient())
        defer { model.teardown() }
        model.generate()
        for _ in 0..<500 where model.isGeneratorBusy || model.project.versions.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        model.seek(to: 21)

        for scheme in [ColorScheme.light, .dark] {
            let name = scheme == .light ? "light" : "dark"
            model.clearSectionSelection()
            render(model, scheme: scheme, to: "\(dir)/mac-\(name).png")
            model.selectSection(track: .guitar, from: 14, to: 28)
            render(model, scheme: scheme, to: "\(dir)/mac-\(name)-section.png")
        }
    }

    private func render(_ model: ProjectViewModel, scheme: ColorScheme, to path: String) {
        let view = HStack(spacing: 0) {
            ProjectScreen(model: model, metrics: .mac)
            Divider()
            InspectorView(model: model).frame(width: SaudadeSize.inspector)
        }
        .frame(width: 1280, height: 800)
        .background(Color.canvas)
        .environment(\.colorScheme, scheme)
        .environment(\.isStillRender, true)

        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            XCTFail("could not render \(path)"); return
        }
        XCTAssertNoThrow(try png.write(to: URL(fileURLWithPath: path)))
    }
}
#endif
