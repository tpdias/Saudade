import AVFoundation
import SwiftUI
#if canImport(CoreAI)
import CoreAI
#endif

@main
enum Main {
    /// When `main` began (for the `--radio` first-sound timing).
    static let startedAt = Date()

    static func main() {
        _ = startedAt
        let args = CommandLine.arguments
        if let flag = args.firstIndex(of: "--render"), args.count > flag + 3 {
            // Headless check of the audio path:  LofiBossa --render song.json lofi|bossa out.wav
            // `song.json` is the generator's wire format ({"seed","seconds","tracks": {...}}),
            // the same shape saved under processed/check/ earlier in this project.
            exit(DevTools.render(wireSongPath: args[flag + 1], style: args[flag + 2], output: args[flag + 3]))
        }
        #if os(macOS)
        if let flag = args.firstIndex(of: "--render-fx-popover"), args.count > flag + 1 {
            // Draws the per-track effects popover to a PNG (popovers are separate windows, so
            // --screenshot can't capture them).
            MainActor.assumeIsolated { DevTools.renderEffectsPopover(to: args[flag + 1]) }
            exit(0)
        }
        #endif
        #if canImport(CoreAI)
        if let flag = args.firstIndex(of: "--engine-bench"), args.count > flag + 1 {
            // On-device model check and timing:  LofiBossa --engine-bench model.aimodel [fixture.json]
            let model = ModelFiles.resolve(args[flag + 1])
            let fixture = args.count > flag + 2 && !args[flag + 2].hasPrefix("--") ? URL(fileURLWithPath: args[flag + 2]) : nil
            // `--units cpu|gpu|ane` prefers one compute unit (default: Core AI decides).
            let units: ComputeUnitKind? = args.firstIndex(of: "--units").flatMap { args.count > $0 + 1 ? args[$0 + 1] : nil }
                .flatMap { ["cpu": .cpu, "gpu": .gpu, "ane": .neuralEngine][$0] }
            Task { exit(await EngineBench.run(model: model, fixture: fixture, computeUnit: units)) }
            dispatchMain()
        }
        #endif
        #if canImport(CoreAI)
        if let flag = args.firstIndex(of: "--radio-bench"), args.count > flag + 1 {
            // Radio feasibility:  LofiBossa --radio-bench model.aimodel [minutes] [--units cpu|gpu|ane]
            let minutes = args.count > flag + 2 ? Double(args[flag + 2]) ?? 2 : 2
            let units: ComputeUnitKind? = args.firstIndex(of: "--units").flatMap { args.count > $0 + 1 ? args[$0 + 1] : nil }
                .flatMap { ["cpu": .cpu, "gpu": .gpu, "ane": .neuralEngine][$0] }
            Task { exit(await RadioBench.run(model: ModelFiles.resolve(args[flag + 1]), minutes: minutes, computeUnit: units)) }
            dispatchMain()
        }
        if let flag = args.firstIndex(of: "--engine-generate"), args.count > flag + 3 {
            let seed = args.count > flag + 4 ? UInt64(args[flag + 4]) ?? 1 : 1
            Task { exit(await EngineGenerate.run(model: ModelFiles.resolve(args[flag + 1]), seconds: Double(args[flag + 2]) ?? 20,
                                                 output: URL(fileURLWithPath: args[flag + 3]), seed: seed)) }
            dispatchMain()
        }
        if let flag = args.firstIndex(of: "--write-demo"), args.count > flag + 2 {
            // The Radio's bundled demo song:  LofiBossa --write-demo lofi|bossa out.json [seconds] [seed]
            let style = MusicStyle(rawValue: args[flag + 1]) ?? .lofi
            let seconds = args.count > flag + 3 ? Double(args[flag + 3]) ?? 90 : 90
            let seed = args.count > flag + 4 ? UInt64(args[flag + 4]) ?? 1 : 1
            // `--extra keys|lead|vibes` adds one track to the core four (the tutorial's song).
            let extra = args.firstIndex(of: "--extra").flatMap { args.count > $0 + 1 ? TrackID(rawValue: args[$0 + 1]) : nil }
            Task { exit(await DevTools.writeDemo(style: style, seconds: seconds, seed: seed, extra: extra,
                                                 output: URL(fileURLWithPath: args[flag + 2]))) }
            dispatchMain()
        }
        #endif
        LoFiBossaApp.main()
    }
}

/// One app for Mac, iPad and iPhone. `AppSession` (generator, selection, open project) sits
/// above `AdaptiveRootView`, which picks the layout per window size and fold.
struct LoFiBossaApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    #else
    @Environment(\.scenePhase) private var scenePhase
    /// Only answers which orientations are allowed (iPhone: portrait outside the piano roll).
    @UIApplicationDelegateAdaptor(PhoneAppDelegate.self) private var phoneDelegate
    #endif
    @State private var store: ProjectStore
    @State private var session: AppSession
    /// The launch splash (`SplashView`), over the app until the library has loaded.
    @State private var showsSplash = SplashView.isEnabled

    init() {
        let store = ProjectStore()
        _store = State(initialValue: store)
        _session = State(initialValue: AppSession(store: store))
    }

    var body: some Scene {
        WindowGroup(LFBBrand.displayName) {
            AdaptiveRootView()
                .environment(store)
                .environment(session)
                .overlay {
                    if showsSplash {
                        SplashView()
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
                .task {
                    guard showsSplash else { return }
                    await SplashView.waitWhileShown()
                    withAnimation(.easeOut(duration: 0.42)) { showsSplash = false }
                }
                #if os(macOS)
                .frame(minWidth: LFBSize.minWindow.width, minHeight: LFBSize.minWindow.height)
                #endif
                .task {
                    store.load()
                    store.removeUntouchedLeftovers()   // songs an earlier run left empty
                    // After the load, so a library with songs in it never gets the tutorial.
                    session.onboarding.startIfFirstLaunch(session)
                    #if os(macOS)
                    delegate.session = session   // so Cmd-Q can save an open piano roll and any edit still waiting to autosave
                    #else
                    // .playback, background audio, pause on calls and headphone unplug (HANDOFF §8)
                    AudioSessionController.shared.activate { [session] in session.pauseAll() }
                    #endif
                }
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 760)
        #else
        // iOS can suspend or end the app at any time once it leaves the foreground.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .background else { return }
            session.saveEverything()
            session.onboarding.openingSound.cut()   // the rain has no controls outside the app
        }
        #endif
        .commands { AppCommands(session: session) }
    }
}

extension Notification.Name {
    static let lfbNewProject = Notification.Name("lfbNewProject")
    static let lfbGenerate = Notification.Name("lfbGenerate")
    static let lfbExtend = Notification.Name("lfbExtend")
    static let lfbRewriteTrack = Notification.Name("lfbRewriteTrack")
    static let lfbCopySeed = Notification.Name("lfbCopySeed")
    static let lfbToggleLoop = Notification.Name("lfbToggleLoop")
    static let lfbExport = Notification.Name("lfbExport")
    static let lfbToggleInspector = Notification.Name("lfbToggleInspector")
    static let lfbShowInspector = Notification.Name("lfbShowInspector")
    static let lfbShowShortcuts = Notification.Name("lfbShowShortcuts")
}

#if os(macOS)
/// Run from `swift run` there is no app bundle, so ask for a normal Dock app and focus it.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var session: AppSession?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        let args = CommandLine.arguments

        // `--window WIDTHxHEIGHT` sets an exact frame, bypassing AppKit's restored-frame
        // state from a previous run (useful for deterministic --screenshot checks at, say,
        // the design's minimum width; a real user's window just keeps whatever size they left it).
        if let flag = args.firstIndex(of: "--window"), args.count > flag + 1 {
            let parts = args[flag + 1].split(separator: "x").compactMap { Double($0) }
            if parts.count == 2, let window = NSApp.windows.first(where: { $0.isVisible }) {
                window.setFrame(NSRect(x: window.frame.minX, y: window.frame.minY, width: parts[0], height: parts[1]), display: true)
            }
        }

        // `--hit-sweep` hit-tests the window point by point after it settles and prints each
        // point first, so if SwiftUI's hit testing crashes the last line says where.
        if args.contains("--hit-sweep") {
            let delay = Double(args.firstIndex(of: "--hit-sweep").flatMap { args.count > $0 + 1 ? args[$0 + 1] : nil } ?? "") ?? 25
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard let view = NSApp.windows.first(where: { $0.isVisible })?.contentView else { return }
                let b = view.bounds
                print("HITSWEEP start \(b.size)"); fflush(stdout)
                for y in stride(from: 3.0, to: b.height, by: 7) {
                    for x in stride(from: 3.0, to: b.width, by: 7) {
                        print("HITSWEEP \(Int(x)),\(Int(y))"); fflush(stdout)
                        _ = view.hitTest(NSPoint(x: x, y: y))
                    }
                }
                print("HITSWEEP done, no crash"); fflush(stdout)
            }
        }

        // `--screenshot out.png` saves a picture of the window and quits (used for the README
        // and for this build's own QA, since this session has no way to click inside the app).
        if let flag = args.firstIndex(of: "--screenshot"), args.count > flag + 1 {
            let delay = args.count > flag + 2 ? (Double(args[flag + 2]) ?? 2) : 2
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                Self.saveWindowImage(to: URL(fileURLWithPath: args[flag + 1]))
                NSApp.terminate(nil)
            }
        }
    }

    private static func saveWindowImage(to url: URL) {
        guard let window = NSApp.windows.first(where: { $0.isVisible }),
              let view = window.contentView?.superview ?? window.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            print("screenshot: no visible window (\(NSApp.windows.count) windows)")
            return
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        var image = bitmap
        // A sheet is its own window: draw it over the window where it sits.
        if let sheet = window.attachedSheet ?? window.sheets.first,
           let sheetView = sheet.contentView?.superview ?? sheet.contentView,
           let sheetBitmap = sheetView.bitmapImageRepForCachingDisplay(in: sheetView.bounds),
           let combined = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: bitmap.pixelsWide,
                                           pixelsHigh: bitmap.pixelsHigh, bitsPerSample: 8,
                                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
            sheetView.cacheDisplay(in: sheetView.bounds, to: sheetBitmap)
            combined.size = bitmap.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: combined)
            bitmap.draw(in: NSRect(origin: .zero, size: bitmap.size))
            let frame = sheet.frame, base = window.frame
            sheetBitmap.draw(in: NSRect(x: frame.minX - base.minX, y: frame.minY - base.minY,
                                        width: frame.width, height: frame.height))
            NSGraphicsContext.restoreGraphicsState()
            image = combined
        }
        do {
            try image.representation(using: .png, properties: [:])?.write(to: url)
        } catch {
            print("screenshot: \(error.localizedDescription)")
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        session?.saveEverything()
    }
}

#endif

/// Command-line checks that don't need a window: audio rendering and (via --screenshot above)
/// a picture of a real running window.
enum DevTools {
    /// `--radio` opens the Radio and starts it, for screenshots and demo recordings.
    /// `--radio-mood NAME` picks a mood first ("Beach sunset"), `--radio-budget eco|balanced|fast`
    /// a budget, and `--radio-paused` only opens it. The settings are not saved over the user's.
    @MainActor static func runRadioIfAsked(_ session: AppSession) {
        let args = CommandLine.arguments
        guard args.contains("--radio") else { return }
        func value(_ flag: String) -> String? {
            args.firstIndex(of: flag).flatMap { args.count > $0 + 1 ? args[$0 + 1] : nil }
        }
        let station = session.radio
        if let name = value("--radio-mood") {
            if let mood = ScenePreset.all.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                station.settings.choose(mood)
            } else {
                print("--radio-mood: no mood named \(name); moods: \(ScenePreset.all.map(\.name).joined(separator: ", "))")
            }
        }
        if let budget = value("--radio-budget").flatMap(RadioBudget.init(rawValue:)) { station.settings.budget = budget }
        session.openRadio()
        if !args.contains("--radio-paused") {
            let pressed = Date()
            session.playRadio()
            // How long a cold start takes to be heard (the bundled demo should make it < 1 s).
            Task {
                while station.state == .tuningIn { try? await Task.sleep(for: .milliseconds(5)) }
                print(String(format: "RADIO first sound %.2f s after Play, %.2f s after launch (%@)",
                             Date().timeIntervalSince(pressed), Date().timeIntervalSince(Main.startedAt),
                             station.currentSong?.title ?? "-"))
                fflush(stdout)
            }
        }
        if let count = value("--radio-history").flatMap(Int.init), count > 0 { fillHistory(station, songs: count) }
    }

    /// `--radio-history N` (screenshots, with `--fake-generator`): plays N songs a moment each,
    /// liking the first and disliking the second, then likes the one playing, so Recently played
    /// and the steering readout have something to show.
    @MainActor private static func fillHistory(_ station: RadioStation, songs count: Int) {
        Task {
            for i in 0...count {
                var waited = 0
                while station.state != .playing || station.currentSong == nil || station.isNextComing {
                    try? await Task.sleep(for: .milliseconds(100))
                    waited += 1
                    if waited > 600 || station.state == .idle { return }
                }
                if i == count { station.rate(.like); return }
                if i < 2 { station.rate(i == 0 ? .like : .dislike) }
                try? await Task.sleep(for: .milliseconds(500))
                await station.skip()
            }
        }
    }

    /// `--demo [style] [length]` creates a project and generates, exactly as the UI would, so
    /// the core flow can be checked (and screenshotted) without clicking. `--sections` and
    /// `--editor` go on to drive section edits or open the piano roll, `--mixer` opens the Mixer
    /// (`--instrument bass` that instrument's page in it).
    @MainActor static func runDemoIfAsked(_ session: AppSession) {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--demo") else { return }
        let store = session.store
        let style = args.count > flag + 1 ? (MusicStyle(rawValue: args[flag + 1]) ?? .lofi) : .lofi
        let length = args.count > flag + 2 ? (Double(args[flag + 2]) ?? 90) : 90
        // `--inspire-text "…"` / `--inspire-image path` (`--inspire-offline` for the keyword
        // fallback): reads them as "Start from a picture or words" does, prints each idea and the
        // blend, and writes the song from it.
        let text = args.firstIndex(of: "--inspire-text").flatMap { args.count > $0 + 1 ? args[$0 + 1] : nil }
        let image = args.firstIndex(of: "--inspire-image").flatMap { args.count > $0 + 1 ? args[$0 + 1] : nil }
        if text != nil || image != nil {
            Task { await runInspireDemo(session, text: text, imagePath: image, length: length,
                                        offline: args.contains("--inspire-offline")) }
            return
        }
        var project = store.create(style: style)
        project.lengthSeconds = length
        store.update(project)
        session.selection = .project(project.id)
        session.syncActiveModel()
        session.activeModel?.generate()
        if args.contains("--sections") {
            Task {
                while session.activeModel?.isGeneratorBusy == true || session.activeModel?.project.currentSnapshot == nil {
                    try? await Task.sleep(for: .milliseconds(300))
                }
                if let model = session.activeModel { await runSectionDemo(model) }
            }
        }
        // `--play-at SECONDS` starts playback from there once the song exists, so the note glow
        // can be screenshotted (`--screenshot` waits for it).
        if let i = args.firstIndex(of: "--play-at"), args.count > i + 1, let at = Double(args[i + 1]) {
            Task {
                while session.activeModel?.isGeneratorBusy == true || session.activeModel?.project.currentSnapshot == nil {
                    try? await Task.sleep(for: .milliseconds(200))
                }
                session.activeModel?.seek(to: at)
                session.activeModel?.play()
            }
        }
        if args.contains("--editor") {
            Task {
                while session.activeModel?.isGeneratorBusy == true { try? await Task.sleep(for: .milliseconds(300)) }
                session.activeModel?.openEditor(for: .guitar)
            }
        }
        // `--mixer` opens the Mixer.
        if args.contains("--mixer") {
            Task {
                while session.activeModel?.isGeneratorBusy == true || session.activeModel?.project.currentSnapshot == nil {
                    try? await Task.sleep(for: .milliseconds(200))
                }
                session.activeModel?.openMixer()
                if let i = args.firstIndex(of: "--instrument"), args.count > i + 1, let id = TrackID(rawValue: args[i + 1]) {
                    session.activeModel?.openInstrument(id)
                }
            }
        }
        // `--chat "make the drums softer" [--chat "a bit slower" …]` (`--chat-offline` for the
        // keyword matcher): once the take is written, sends each message as the Talk tab does and
        // prints what was asked, the answer, what changed and the song afterwards.
        let messages = args.indices.filter { args[$0] == "--chat" && $0 + 1 < args.count }.map { args[$0 + 1] }
        if !messages.isEmpty {
            Task {
                while session.activeModel?.isGeneratorBusy == true || session.activeModel?.project.currentSnapshot == nil {
                    try? await Task.sleep(for: .milliseconds(300))
                }
                if let model = session.activeModel {
                    await runChatDemo(model, messages: messages, offline: args.contains("--chat-offline"))
                }
            }
        }
    }

    /// Prints to stdout and to `saudade-chat-demo.log` in the temporary folder (stdout is lost
    /// when the app is started with `open`).
    @MainActor static func runChatDemo(_ model: ProjectViewModel, messages: [String], offline: Bool) async {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("saudade-chat-demo.log")
        try? Data().write(to: log)
        func say(_ s: String) {
            print("CHAT \(s)"); fflush(stdout)
            if let h = try? FileHandle(forWritingTo: log) { h.seekToEndOfFile(); h.write(Data("CHAT \(s)\n".utf8)); try? h.close() }
        }
        // The song's own chat (shown in the Talk tab, so `--screenshot` can catch it); with
        // `--chat-offline` a keywords-only one.
        let chat = offline ? SongChat(model: model, responder: nil) : model.chat
        model.inspectorTab = .talk
        say("model available \(SongIdeaModel.isAvailable), offline \(offline)")
        say("song before:\n\(ChatContext.describe(model))")
        for message in messages {
            await chat.send(message)
            guard let turn = chat.turns.last else { continue }
            say("> \(message)")
            if case .failed(let why) = turn.state { say("failed: \(why)"); continue }
            say("reply\(turn.usedKeywords ? " (keywords)" : ""): \(turn.reply)")
            for c in turn.outcome.applied {
                say("  \(c.kind) \(c.label): \(c.before.map { "\($0) → " } ?? "")\(c.after ?? "")")
            }
            if let q = turn.question { say("  question: \(q) \(turn.choices)") }
            if let c = turn.outcome.confirmation { say("  asks first: \(c.question) [\(c.button)]") }
            if !turn.suggestions.isEmpty { say("  suggestions: \(turn.suggestions)") }
            while model.isGeneratorBusy { try? await Task.sleep(for: .milliseconds(300)) }
            say("song after:\n\(ChatContext.describe(model))")
        }
        say("versions \(model.project.versions.count), done")
    }

    @MainActor static func runInspireDemo(_ session: AppSession, text: String?, imagePath: String?, length: Double,
                                          offline: Bool) async {
        let inspire = InspireModel()
        inspire.offlineOnly = offline
        if let text { inspire.text = text }
        if let imagePath {
            guard let data = FileManager.default.contents(atPath: imagePath), inspire.setPicture(data) else {
                print("inspire: can't read the picture at \(imagePath)"); return
            }
        }
        print("inspire: model available \(SongIdeaModel.isAvailable), sees pictures \(SongIdeaModel.canSee), offline \(offline)")
        if let image = inspire.picture {
            let reading = await inspire.readPicture(image, temperature: 0.4)
            print("inspire: picture -> \(reading.idea.map(String.init(describing:)) ?? "nothing")\(reading.note.map { " (\($0))" } ?? "")")
        }
        if let text {
            let reading = await inspire.readWords(text, temperature: 0.4)
            print("inspire: words -> \(reading.idea.map(String.init(describing:)) ?? "nothing")\(reading.note.map { " (\($0))" } ?? "")")
        }
        await inspire.readNow(length: length, avoidingTitles: session.store.projects.map(\.name))
        guard let idea = inspire.idea else { print("inspire: \(inspire.state)"); return }
        let d = idea.draft
        print("inspire: \"\(idea.title)\" from \(idea.mood.name): \(d.style.rawValue), \(Int(d.tempo ?? 0)) BPM, \(d.key ?? "auto"),",
              "busyness \(d.busyness), note length \(d.noteLength), groove \(d.groove), dynamics \(d.dynamics),",
              "background \(d.background.ambience.rawValue)")
        print("inspire: mix warmth \(idea.effects.warmth) vinyl \(idea.effects.vinyl) tape \(idea.effects.tape) wobble \(idea.effects.wobble) pump \(idea.effects.pump)")
        print("inspire: decided \(idea.decided.map { "\($0.key.rawValue)=\($0.value.rawValue)" }.sorted().joined(separator: " ")); words won \(idea.overridden.map(\.rawValue))")
        print("inspire: why: \(idea.why)")
        for note in inspire.notes { print("inspire: note: \(note)") }
        var draft = d
        draft.picture = inspire.pictureData
        session.createProject(from: draft, generate: true)
    }

    /// Drives every section operation through the real view model and prints what happened
    /// (`--demo --sections`), since the gestures themselves can't be clicked from a script.
    @MainActor static func runSectionDemo(_ m: ProjectViewModel) async {
        func notes(_ t: TrackID, _ lo: Double, _ hi: Double) -> Int {
            NoteEditing.notes(m.displayedSnapshot?.track(t).notes ?? [], in: lo...hi).count
        }
        func say(_ s: String) { print("SECTIONS \(s)"); fflush(stdout) }
        // `--stress`: forty section edits in a row (each one reloads the song into the audio
        // engine), the pattern that used to freeze or crash the app after the first one.
        if CommandLine.arguments.contains("--stress") {
            for i in 0..<40 {
                m.selectSection(track: TrackID.allCases[i % 4], from: Double(i % 8), to: Double(i % 8) + 3)
                if i % 2 == 0 { m.copySection(); m.seek(to: Double((i * 3) % 14)); m.pasteSection() } else { m.duplicateSection() }
                if i % 10 == 9 { say("stress \(i + 1) edits, versions \(m.project.versions.count)") }
                try? await Task.sleep(for: .milliseconds(100))
            }
            m.undo(); m.undo(); m.redo()
            say("stress done, versions \(m.project.versions.count), current v\(m.project.current?.number ?? -1)")
            return
        }
        let len = m.duration
        say("song \(len)s, versions \(m.project.versions.count), guitar notes \(m.displayedSnapshot?.track(.guitar).notes.count ?? 0)")

        m.selectSection(track: .guitar, from: 2.1, to: 5.9)        // snaps to 2.0...6.0
        say("selected \(String(describing: m.sectionSelection?.range))  (expect 2.0...6.0)")
        let inside = notes(.guitar, 2, 6)
        m.copySection()
        say("copied: clipboard has \(m.clipboard?.notes.count ?? -1) notes (expect \(inside)), length \(m.clipboard?.length ?? -1)")

        m.seek(to: 10)
        m.pasteSection()
        say("pasted at 10: guitar notes in 10...14 = \(notes(.guitar, 10, 14)) (expect \(inside)); selection \(String(describing: m.sectionSelection?.range))")

        m.selectSection(track: .drums, from: 0, to: 4)
        let drumsBefore = notes(.drums, 0, 4)
        m.cutSection()
        say("cut drums 0-4: \(drumsBefore) -> \(notes(.drums, 0, 4)) notes (expect 0); clipboard \(m.clipboard?.notes.count ?? -1)")

        m.seek(to: 12)
        m.pasteSection()          // clipboard source is drums, selection is drums
        say("pasted drums at 12: notes in 12...16 = \(notes(.drums, 12, 16)) (expect \(drumsBefore))")

        m.selectSection(track: .bass, from: 4, to: 8)
        let bassBefore = notes(.bass, 4, 8)
        m.duplicateSection()
        say("duplicated bass 4-8: notes in 8...12 = \(notes(.bass, 8, 12)) (>= \(bassBefore)), original still \(notes(.bass, 4, 8)) (expect \(bassBefore))")

        m.selectSection(track: .piano, from: 4, to: 8)
        let pianoBefore = notes(.piano, 4, 8)
        m.moveSection(by: 6)
        say("moved piano 4-8 by +6: old place \(notes(.piano, 4, 8)) (expect 0), new place 10...14 = \(notes(.piano, 10, 14)) (>= \(pianoBefore)); selection \(String(describing: m.sectionSelection?.range))")

        m.selectSection(track: .guitar, from: 0, to: 2)
        m.deleteSection()
        say("deleted guitar 0-2: \(notes(.guitar, 0, 2)) notes (expect 0)")

        say("versions now: " + m.project.versions.map { "v\($0.number) \($0.kind.title)" }.joined(separator: " | "))
        let before = m.project.versions.count
        m.undo()
        say("undo -> current version \(m.project.current?.number ?? -1) of \(before); guitar 0-2 notes back = \(notes(.guitar, 0, 2))")
        m.redo()
        say("redo -> guitar 0-2 notes = \(notes(.guitar, 0, 2)) (expect 0)")

        // rewrite just a section with the model (needs the generator)
        func key(_ n: Note) -> String { "\(n.pitch)@\(Int((n.start * 1000).rounded()))" }   // the server rounds to ms
        func outside(_ t: TrackID, _ lo: Double, _ hi: Double) -> [Note] {
            (m.displayedSnapshot?.track(t).notes ?? []).filter { $0.start < lo || $0.start >= hi }
        }
        let guitarOutside = outside(.guitar, 4, 8), othersBefore = [TrackID.piano, .bass, .drums].map { m.displayedSnapshot?.track($0).notes ?? [] }
        let insideBefore = NoteEditing.notes(m.displayedSnapshot?.track(.guitar).notes ?? [], in: 4...8).map { key($0) }
        let versionsBefore = m.project.versions.count
        m.selectSection(track: .guitar, from: 4, to: 8)
        m.rewriteSection()
        say("rewrite section started: rewriting \(String(describing: m.rewritingTrack)) range \(String(describing: m.rewritingRange))")
        while m.isGeneratorBusy { try? await Task.sleep(for: .milliseconds(300)) }
        let insideAfter = NoteEditing.notes(m.displayedSnapshot?.track(.guitar).notes ?? [], in: 4...8).map { key($0) }
        let sameOutside = outside(.guitar, 4, 8).map { key($0) } == guitarOutside.map { key($0) }
        let othersSame = [TrackID.piano, .bass, .drums].map { m.displayedSnapshot?.track($0).notes ?? [] } == othersBefore
        say("rewrote guitar 4-8: versions \(versionsBefore) -> \(m.project.versions.count), last '\(m.project.versions.last?.kind.title ?? "?")', inside \(insideBefore.count) -> \(insideAfter.count) notes, changed=\(insideBefore != insideAfter), guitar outside unchanged=\(sameOutside), other tracks unchanged=\(othersSame), selection kept=\(String(describing: m.sectionSelection?.range)), phase idle=\(m.rewritingTrack == nil)")

        // guards
        m.selectSection(track: .guitar, from: 3, to: 3.1)
        say("too-small selection ignored: \(m.sectionSelection == nil)")
        m.generate(); m.cutSection()
        say("cut while generating blocked: versions \(m.project.versions.count) (unchanged by the cut)")
        m.cancelGenerate()
        while m.isGeneratorBusy { try? await Task.sleep(for: .milliseconds(200)) }
        m.dismissError()
        say("after cancel: phase idle, versions \(m.project.versions.count)")
        m.selectSection(track: .guitar, from: 6, to: 12)    // leave a selection for the screenshot
        say("final selection \(String(describing: m.sectionSelection?.range)), canEdit \(m.canEditSections)")
    }

    #if os(macOS)
    @MainActor static func renderEffectsPopover(to path: String) {
        struct Preview: View {
            @State var effects = TrackEffects(warmth: 0.35, grit: 0.6, echo: 0, reverb: 0.2, pan: -0.4)
            @State var busyness: Double? = nil
            @State var noteLength: Double? = nil
            var body: some View {
                TrackEffectsPopover(track: .guitar, effects: $effects, busyness: $busyness,
                                    noteLength: $noteLength, onReset: {})
                    .background(Color.lfbRaised)
                    .environment(\.colorScheme, .dark)
            }
        }
        let renderer = ImageRenderer(content: Preview())
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            print("could not render the popover"); return
        }
        try? png.write(to: URL(fileURLWithPath: path))
    }
    #endif

    #if canImport(CoreAI)
    /// Writes a style's Radio demo (see `DemoSongs`) with the real model, in the style's demo
    /// mood and with the station's settings for it, as `SongSnapshot` JSON.
    static func writeDemo(style: MusicStyle, seconds: Double, seed: UInt64, extra: TrackID? = nil, output: URL) async -> Int32 {
        guard let url = ModelFiles.url(for: style) else { print("no model for \(style.rawValue)"); return 1 }
        do {
            let mood = DemoSongs.mood(for: style)
            let model = try await MusicModel(contentsOf: url)
            let tracks = TrackID.core + (extra.map { [$0] } ?? [])
            let result = try await MusicEngine.generate(
                model: model, seconds: seconds, seed: seed, tracks: tracks,
                busyness: Dictionary(uniqueKeysWithValues: tracks.map { ($0, mood.busyness) }),
                noteLength: Dictionary(uniqueKeysWithValues: tracks.map { ($0, mood.noteLength) }),
                music: MusicSettings(key: mood.key, strictKey: false, tempo: mood.tempo, groove: mood.groove,
                                     dynamics: mood.dynamics),
                log: { print($0) })
            var wire = WireSong(seed: Int(seed), seconds: result.seconds,
                                tracks: Dictionary(uniqueKeysWithValues: tracks.map { ($0.rawValue, result.tracks[$0] ?? []) }),
                                key: result.key)
            wire.tempo = result.tempo?.bpm
            wire.beatOffset = result.tempo?.offset
            var song = wire.snapshot(style: style, instruments: style.defaultInstruments, tracks: tracks)
            song.effects = mood.effects.withoutBackground
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(song).write(to: output)
            print(String(format: "wrote %@: %.0f s, %d notes, %@ at %.0f BPM", output.lastPathComponent, song.lengthSeconds,
                         song.tracks.reduce(0) { $0 + $1.notes.count }, song.detectedKey ?? "?", song.tempo ?? 0))
            return 0
        } catch {
            print("write demo failed: \(error)")
            return 1
        }
    }
    #endif

    static func render(wireSongPath: String, style name: String, output: String) -> Int32 {
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: wireSongPath))
            let style = MusicStyle(rawValue: name) ?? .lofi
            // A whole `SongSnapshot` (a Radio demo song) renders with its own mix; the wire
            // format with the style's.
            let saved = try? JSONDecoder().decode(SongSnapshot.self, from: data)
            var snapshot = try saved
                ?? JSONDecoder().decode(WireSong.self, from: data).snapshot(style: style, instruments: style.defaultInstruments)
            // `--fx piano.warmth=1,drums.grit=0.8` replaces the style's per-track effects with
            // exactly these (everything else neutral); `--fx none` renders every track unprocessed.
            if let flag = CommandLine.arguments.firstIndex(of: "--fx"), CommandLine.arguments.count > flag + 1 {
                for i in snapshot.tracks.indices { snapshot.tracks[i].effects = TrackEffects() }
                for item in CommandLine.arguments[flag + 1].split(separator: ",") {
                    let parts = item.split(separator: "=")
                    let key = parts.first?.split(separator: ".").map(String.init) ?? []
                    guard parts.count == 2, key.count == 2, let value = Double(parts[1]),
                          let id = TrackID(rawValue: key[0]),
                          let i = snapshot.tracks.firstIndex(where: { $0.id == id }) else { continue }
                    switch key[1] {
                    case "warmth": snapshot.tracks[i].effects.warmth = value
                    case "grit": snapshot.tracks[i].effects.grit = value
                    case "echo": snapshot.tracks[i].effects.echo = value
                    case "reverb": snapshot.tracks[i].effects.reverb = value
                    case "pan": snapshot.tracks[i].effects.pan = value
                    default: break
                    }
                }
            }
            // `--sound "piano=Felt,bass=Deep Synth"` gives tracks a ready-made sound.
            if let flag = CommandLine.arguments.firstIndex(of: "--sound"), CommandLine.arguments.count > flag + 1 {
                for item in CommandLine.arguments[flag + 1].split(separator: ",") {
                    let parts = item.split(separator: "=").map(String.init)
                    guard parts.count == 2, let id = TrackID(rawValue: parts[0]),
                          let sound = ReadyMadeSound.all(for: id).first(where: { $0.name == parts[1] }),
                          let i = snapshot.tracks.firstIndex(where: { $0.id == id }) else { print("no such sound: \(item)"); continue }
                    snapshot.tracks[i].sound = TrackSound(sound)
                }
            }
            snapshot.effects = saved?.effects ?? style.defaultEffects
            // `--mix wobble=0,pump=0,tape=0` overrides master mix amounts (A/B of the tape knobs).
            if let flag = CommandLine.arguments.firstIndex(of: "--mix"), CommandLine.arguments.count > flag + 1 {
                for item in CommandLine.arguments[flag + 1].split(separator: ",") {
                    let parts = item.split(separator: "=")
                    guard parts.count == 2, let value = Double(parts[1]) else { continue }
                    switch parts[0] {
                    case "warmth": snapshot.effects.warmth = value
                    case "reverb": snapshot.effects.reverb = value
                    case "vinyl": snapshot.effects.vinyl = value
                    case "wobble": snapshot.effects.wobble = value
                    case "pump": snapshot.effects.pump = value
                    case "tape": snapshot.effects.tape = value
                    default: break
                    }
                }
            }
            let audio = AudioEngine()
            for id in TrackID.allCases {
                audio.setInstrument(id.program(for: snapshot.track(id).instrument), for: id)
                // A saved song plays at its own track volumes (the tutorial song's mix).
                audio.setVolume(saved == nil ? 0.8 : snapshot.track(id).volume, for: id)
                audio.apply(snapshot.track(id).effects, for: id)
                audio.apply(snapshot.track(id).sound, for: id)
            }
            audio.apply(snapshot.effects)
            audio.load(snapshot)
            let url = URL(fileURLWithPath: output)
            try audio.export(to: url, format: output.hasSuffix(".m4a") ? .m4a : .wav)

            let file = try AVAudioFile(forReading: url)
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
            try file.read(into: buffer)
            let samples = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
            let peak = samples.map(abs).max() ?? 0
            let rms = (samples.reduce(0) { $0 + $1 * $1 } / Float(max(samples.count, 1))).squareRoot()
            print(String(format: "rendered %.1fs, peak %.3f, rms %.4f", Double(file.length) / file.fileFormat.sampleRate, peak, rms))
            return peak > 0.01 ? 0 : 2
        } catch {
            print("render failed: \(error)")
            return 1
        }
    }
}
