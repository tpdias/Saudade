import Foundation

/// One ready-made song per style, written ahead of time by the real on-device model and bundled
/// as `SongSnapshot` JSON in `Resources/Demo/<style>.json`. The Radio plays it the moment it is
/// turned on, while the model is still loading, so a cold start is heard at once.
///
/// Made with `LofiBossa --write-demo <style> <out.json> [seconds] [seed]` (with the style's
/// `mood` below), and listened to with `--render <out.json> <style> <out.wav>`.
enum DemoSongs {
    /// The mood each style's demo is written in: the first mood of that style.
    static func mood(for style: MusicStyle) -> ScenePreset {
        ScenePreset.all.first { $0.style == style } ?? ScenePreset.all[0]
    }

    /// Where the demo files are: `Demo/` in the app bundle, else (a `swift run` or test build,
    /// which has no bundle resources) the source tree's `Resources/Demo`.
    static var directory: URL? {
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("Demo", isDirectory: true),
           FileManager.default.fileExists(atPath: bundled.path) {
            return bundled
        }
        let source = URL(fileURLWithPath: #filePath)   // …/app/Sources/LofiBossa/Services/DemoSongs.swift
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Demo", isDirectory: true)
        return FileManager.default.fileExists(atPath: source.path) ? source : nil
    }

    private static var cache: [MusicStyle: SongSnapshot] = [:]
    private static let lock = NSLock()

    /// The style's demo, or nil if this build has none. Read once, then kept.
    static func song(for style: MusicStyle, in directory: URL? = directory) -> SongSnapshot? {
        if let cached = lock.withLock({ cache[style] }) { return cached }
        guard let directory,
              let data = try? Data(contentsOf: directory.appendingPathComponent("\(style.rawValue).json")),
              var song = try? JSONDecoder().decode(SongSnapshot.self, from: data),
              song.lengthSeconds > 0, song.style == style else { return nil }
        // The mix is the mood's as it is now (the files were written before the tape knobs),
        // so the demo sounds like every other song the Radio plays in that mood.
        song.effects = mood(for: style).effects.withoutBackground
        lock.withLock { cache[style] = song }
        return song
    }

    /// The song the tutorial goes on with when the person's own isn't there. For Lo-Fi, "Rainy Study": 90 s of Lo-Fi in A minor, written by the
    /// app's own model (seed 17, with a keys track), then shaped, polished and mixed by hand
    /// (a sparse intro, the piano on top, soft rain, an ending on the home chord). Its keys have the
    /// Mixer's "Glow" sound, so there is something to find there. Unlike the
    /// Radio's demos it keeps its own mix and rain. In `Demo/tutorial.json`.
    static func tutorialSong(for style: MusicStyle) -> SongSnapshot? { style == .lofi ? tutorialSong : song(for: style) }
    static var tutorialSong: SongSnapshot? { tutorialSong(in: directory) }

    static func tutorialSong(in directory: URL?) -> SongSnapshot? {
        if let cached = lock.withLock({ tutorialCache }) { return cached }
        guard let directory,
              let data = try? Data(contentsOf: directory.appendingPathComponent("tutorial.json")),
              let song = try? JSONDecoder().decode(SongSnapshot.self, from: data),
              song.lengthSeconds > 0 else { return nil }
        lock.withLock { tutorialCache = song }
        return song
    }

    private static var tutorialCache: SongSnapshot?
}
