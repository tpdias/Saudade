#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import LofiBossa

/// Renders the Library's shared components with `ImageRenderer` for review (the Mac app opens
/// without a window when launched by a script). Skipped unless `SAUDADE_RENDER_DIR` is set:
///
///     TEST_RUNNER_SAUDADE_RENDER_DIR=/tmp/renders xcodebuild test … -only-testing:LofiBossaTests/LibraryRenderTests
@MainActor
final class LibraryRenderTests: XCTestCase {
    func testRenderLibraryPieces() throws {
        guard let dir = ProcessInfo.processInfo.environment["SAUDADE_RENDER_DIR"] else {
            throw XCTSkip("Set SAUDADE_RENDER_DIR to render")
        }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let projects = Self.sampleProjects()
        // A sample library for Simulator screenshots: `--data-dir <dir>/data`.
        let store = ProjectStore(root: URL(fileURLWithPath: dir).appendingPathComponent("data/Projects", isDirectory: true))
        for p in projects {
            var copy = p
            copy.id = store.create(name: p.name, style: p.style).id
            store.update(copy)
        }
        store.flushPendingSaves()
        for scheme in [ColorScheme.light, .dark] {
            let suffix = scheme == .light ? "light" : "dark"
            write(Self.grid(projects).environment(\.colorScheme, scheme), to: "\(dir)/mac-grid-\(suffix).png")
            write(Self.sidebar(projects).environment(\.colorScheme, scheme), to: "\(dir)/mac-sidebar-\(suffix).png")
            write(Self.parts().environment(\.colorScheme, scheme), to: "\(dir)/mac-components-\(suffix).png")
            write(Self.styleStep().environment(\.colorScheme, scheme), to: "\(dir)/new-project-style-\(suffix).png")
            write(Self.songStep().environment(\.colorScheme, scheme), to: "\(dir)/new-project-song-\(suffix).png")
            write(Self.firstLaunch().environment(\.colorScheme, scheme), to: "\(dir)/first-launch-\(suffix).png")
        }
    }

    private func write<V: View>(_ view: V, to path: String) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            XCTFail("could not render \(path)"); return
        }
        XCTAssertNoThrow(try png.write(to: URL(fileURLWithPath: path)))
    }

    /// The grid's content as LibraryGridView lays it out (no ScrollView: ImageRenderer can't draw one).
    private static func grid(_ projects: [Project]) -> some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s24) {
            VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                Text("All Projects").saudadeFont(.displayL).foregroundStyle(Color.ink)
                Text("\(projects.count) songs").saudadeFont(.meta).foregroundStyle(Color.ink3)
            }
            LazyVGrid(columns: ProjectCard.columns, alignment: .leading, spacing: ProjectCard.rowSpacing) {
                ForEach(projects) { ProjectCard(project: $0, isSelected: $0.id == projects[1].id) {} }
            }
        }
        .padding(SaudadeSpace.contentInset)
        .frame(width: 860, alignment: .topLeading)
        .background(Color.canvas)
    }

    /// The sidebar rows as the system sidebar shows them (a List can't be drawn by ImageRenderer).
    private static func sidebar(_ projects: [Project]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            row(Label("All Projects", systemImage: "square.grid.2x2"), badge: projects.count, selected: true)
            row(Label { Text("Radio") } icon: { Image(saudade: .radio) }, badge: nil)
            row(Label("Recently Deleted", systemImage: "trash"), badge: 2)
            Text("Recent").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.ink3)
                .padding(.top, 12).padding(.leading, 8)
            ForEach(projects.prefix(4)) { row(Label($0.name, systemImage: "music.note"), badge: nil) }
            Spacer()
            Label("New Project", systemImage: "plus").foregroundStyle(Color.lofiAccent).padding(8)
        }
        .padding(10)
        .frame(width: SaudadeSize.sidebar, height: 420, alignment: .topLeading)
        .background(Color.sidebar)
    }

    private static func row(_ label: some View, badge: Int?, selected: Bool = false) -> some View {
        HStack {
            label.foregroundStyle(Color.ink)
            Spacer()
            if let badge { Text("\(badge)").foregroundStyle(Color.ink3) }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(selected ? Color.ink.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 6))
    }

    private static func parts() -> some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 12) {
                ForEach(ScenePreset.all.prefix(3)) { MoodCard(mood: $0, isSelected: $0 == ScenePreset.all[0]) {} }
            }
            HStack(alignment: .top, spacing: 8) {
                ForEach(Ambience.allCases) { SoundTile(ambience: $0, isSelected: $0 == .rain) {} }
            }
            VStack(spacing: 0) {
                StatusBanner(.caution, "Generator offline. Notes stay editable.", action: .init("Restart") {})
                StatusBanner(.failure, "Couldn't write the guitar.", action: .init("Try Again") {})
                StatusBanner(.working, "Writing a new take", action: .init("Cancel") {})
            }
            HStack(alignment: .top) {
                EmptyStateView(title: "No songs yet",
                               message: "Pick a mood and Saudade writes piano, guitar, bass and drums for you.",
                               action: .init("Generate a Song") {},
                               secondaryAction: .init("Start Radio", glyph: .radio) {})
                    .frame(width: 400, height: 420)
                VStack {
                    ToastView(toast: Toast("Moved to Recently Deleted", action: .init("Undo") {}))
                    SaudadeWordmark()
                }
            }
        }
        .padding(28)
        .frame(width: 860, alignment: .topLeading)
        .background(Color.canvas)
    }

    /// The New Project sheet's steps at iPad sheet width (the sheet's ScrollView and header are left out).
    private static func styleStep() -> some View {
        NewProjectStyleStep(draft: .constant(ProjectDraft()), mood: nil, wide: true, next: {}, onMood: { _ in })
            .padding(SaudadeSpace.contentInset)
            .frame(width: 900, alignment: .topLeading)
            .background(Color.canvas)
            .saudadeStyle(.lofi)
    }

    private static func songStep() -> some View {
        var draft = ProjectDraft()
        draft.apply(ScenePreset.all[1])
        draft.seed = 48213
        return NewProjectSongStep(draft: .constant(draft), wide: true)
            .padding(SaudadeSpace.contentInset)
            .frame(width: 900, alignment: .topLeading)
            .background(Color.canvas)
            .saudadeStyle(draft.style)
    }

    /// FirstLaunchView's content without its ScrollViews.
    private static func firstLaunch() -> some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s28) {
            EmptyStateView(
                title: "No songs yet",
                message: "Pick a mood and Saudade writes piano, guitar, bass and drums for you. Or just listen to the Radio.",
                action: .init("Generate a Song") {},
                secondaryAction: .init("Start Radio", glyph: .radio) {})
                .frame(height: 420)
            Text("Start from a mood").saudadeFont(.headline).foregroundStyle(Color.ink)
                .padding(.horizontal, SaudadeSpace.contentInset)
            HStack(spacing: SaudadeSpace.s12) {
                ForEach(ScenePreset.all.prefix(4)) { MoodCard(mood: $0) {} }
            }
            .padding(.horizontal, SaudadeSpace.contentInset)
        }
        .padding(.vertical, SaudadeSpace.contentInset)
        .frame(width: 900, alignment: .topLeading)
        .background(Color.canvas)
    }

    static func sampleProjects() -> [Project] {
        var rng = SystemRandomNumberGenerator()
        let names = ["Rainy study · 3", "Morning coffee · 1", "Late night drive · 2", "Beach sunset · 4", "Untitled Track 1"]
        return names.enumerated().map { i, name in
            let style: MusicStyle = i % 2 == 0 ? .lofi : .bossa
            var p = Project(name: name)
            p.style = style
            p.lengthSeconds = [75, 90, 60, 120, 45][i]
            p.modifiedAt = Date().addingTimeInterval(-Double(i) * 86_400 * 1.5)
            p.mood = ScenePreset.all.first { name.hasPrefix($0.name) }?.name
            guard i < 4 else { return p }
            var snap = SongSnapshot.empty(style: style, length: p.lengthSeconds)
            // Real songs for the first two, made-up notes for the rest.
            let real = i < 2 ? DemoSongs.tutorialSong(for: style) : nil
            if let real { snap = real; p.lengthSeconds = real.lengthSeconds }
            for t in snap.tracks.indices where real == nil {
                var notes: [Note] = []
                var start = 0.0
                while start < p.lengthSeconds {
                    let d = Double.random(in: 0.2...1.4, using: &rng)
                    notes.append(Note(pitch: Int.random(in: 40...84, using: &rng), start: start, duration: d, velocity: 80))
                    start += d + Double.random(in: 0...0.6, using: &rng)
                }
                snap.tracks[t].notes = notes
            }
            let v = Version(number: 1, createdAt: .now, kind: .newTake(seed: 1), changedTracks: [], snapshot: snap)
            p.versions = [v]
            p.currentVersionID = v.id
            return p
        }
    }
}
#endif
