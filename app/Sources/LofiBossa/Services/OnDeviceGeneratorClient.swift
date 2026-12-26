import Foundation
import Observation
#if canImport(CoreAI)
import CoreAI
#endif

/// Where the on-device models are: `<style>.aimodel` (a style's own, fine-tuned) or
/// `base.aimodel` (the pretrained model, for any style), in the app bundle, or in the folder
/// given with `--model-dir PATH` (development: `exports/` from training/export_coreai.py).
enum ModelFiles {
    static var directory: URL? {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--model-dir"), args.count > i + 1 {
            return URL(fileURLWithPath: args[i + 1], isDirectory: true)
        }
        return Bundle.main.resourceURL
    }

    private static func existing(_ name: String) -> URL? {
        guard let dir = directory else { return nil }
        let url = dir.appendingPathComponent("\(name).aimodel")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// The style's own model, else the base one.
    static func url(for style: MusicStyle) -> URL? {
        existing(style.rawValue) ?? existing("base") ?? existing("base-int8")
    }

    static func hasOwnModel(_ style: MusicStyle) -> Bool { existing(style.rawValue) != nil }

    static var isAvailable: Bool { MusicStyle.allCases.contains { url(for: $0) != nil } }

    /// A dev flag's model path: as given if it exists, else a file in `directory` (so on a
    /// device, where no other path is reachable, `--engine-bench lofi.aimodel` uses the bundled one).
    static func resolve(_ path: String) -> URL {
        if path.hasPrefix("/") || FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
        return (directory ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)).appendingPathComponent(path)
    }
}

/// The generator inside the app: the music model on Core AI (macOS / iOS 27), the Swift sampler
/// and clean-up (`Engine/`), doing what `training/server.py` does, with no Python and no network.
///
/// Models load in the background at launch (status `.starting`; the first load of a model takes
/// ~20 s while the system specializes it for this device, later loads a second or two), and
/// on iPhone/iPad again when another style is picked (`prepare`, status `.loadingModel`). Each
/// job runs off the main thread, one at a time.
@MainActor @Observable
final class OnDeviceGeneratorClient: GeneratorClient {
    nonisolated static var notReadyReason: String { GeneratorProblem.notInBuild.message }
    /// `--engine-log` also prints the engine's log (loading, each stage with its time) to stdout.
    private static let printsLog = CommandLine.arguments.contains("--engine-log")

    private(set) var currentStatus: GeneratorStatus = .starting
    private(set) var finetunedStyles: Set<MusicStyle> = []
    private(set) var lastLogLine: String?
    private var log: [String] = []
    var fullLog: String { log.joined(separator: "\n") }

    /// Loaded models by file, so styles sharing the base model load it once.
    private var loaded: [URL: AnyObject] = [:]
    /// Models being loaded right now, so a job and `prepare` never load the same one twice.
    private var pending: [URL: Task<AnyObject, Error>] = [:]
    private var loading: Task<Void, Never>?
    /// The Radio's own model (see `PacedGenerating`), separate from `loaded`.
    private var radioModelSlot: (url: URL, unit: RadioComputeUnit, model: AnyObject)?

    /// What a budget's unit comes to on a device: with one fixed unit (iPhone/iPad, `deviceUnit`)
    /// every budget uses it, so a change of budget there never loads the same model again.
    nonisolated static func radioUnit(_ unit: RadioComputeUnit, hasFixedUnit: Bool) -> RadioComputeUnit {
        hasFixedUnit ? .fastest : unit
    }
    /// Project jobs and model loads, one at a time. A model holds one cache, so two songs
    /// writing at once (one still writing in the background, a Generate in another) must take
    /// turns on it; and on iPhone/iPad two loads at once (the first load of a model needs a lot
    /// of memory for ~20 s) could get the app stopped by the system.
    private let projectGate = JobGate()
    /// The Radio's jobs, one at a time on its own model.
    private let radioGate = JobGate()

    struct NotReady: LocalizedError {
        var errorDescription: String? { GeneratorProblem.notInBuild.message }
    }

    init() {
        loading = Task { await loadModels() }
    }

    private func note(_ line: String) {
        if Self.printsLog { print("engine: \(line)"); fflush(stdout) }
        lastLogLine = line
        log.append(line)
        if log.count > 200 { log.removeFirst(log.count - 200) }
    }

    private func loadModels() async {
        currentStatus = .starting
        guard ModelFiles.isAvailable else {
            note("No .aimodel in \(ModelFiles.directory?.path ?? "the bundle")")
            currentStatus = .offline(reason: GeneratorProblem.notInBuild.message)
            return
        }
        #if canImport(CoreAI)
        finetunedStyles = Set(MusicStyle.allCases.filter(ModelFiles.hasOwnModel))
        // The first style's model (Lo-Fi, the tutorial's and the first mood's) up front, then
        // ready: a cold first launch waits for one model (~20 s), not all of them. The Mac then
        // warms the other styles' models in the background; iPhone/iPad load them when a style
        // needs them (see `model(for:)`), so only one sits in memory.
        if let url = MusicStyle.allCases.first.flatMap(ModelFiles.url(for:)), loaded[url] == nil {
            do {
                try await projectGate.run { try await self.load(url) }
            } catch {
                note("Couldn't load \(url.lastPathComponent): \(error)")
                currentStatus = .offline(reason: GeneratorProblem.couldNotLoad.message)
                return
            }
        }
        currentStatus = .ready
        if !Self.keepsOneModel {
            Task { await self.warmOtherModels() }
        }
        #else
        note("This build has no Core AI (e.g. the Simulator)")
        currentStatus = .offline(reason: GeneratorProblem.unsupportedDevice.message)
        #endif
    }

    /// Mac: loads the other styles' models after launch, one at a time, without showing
    /// "Getting the model ready…". Not in `projectGate`, so a Lo-Fi take written meanwhile
    /// doesn't wait ~20 s behind it (the Mac has the memory for both); a job for that style
    /// waits on the same load.
    private func warmOtherModels() async {
        #if canImport(CoreAI)
        for style in MusicStyle.allCases.dropFirst() {
            guard let url = ModelFiles.url(for: style), loaded[url] == nil else { continue }
            do {
                try await load(url, quietly: true)
            } catch {
                note("Couldn't load \(url.lastPathComponent): \(error)")   // a job for it tries again
            }
        }
        #endif
    }

    /// iPhone/iPad keep one project model loaded, so picking the other style loads its model
    /// now, while the person is still choosing, instead of inside Generate. The Mac has them all.
    func prepare(style: MusicStyle) {
        #if canImport(CoreAI)
        Task {
            await loading?.value
            guard currentStatus.acceptsJobs, let url = ModelFiles.url(for: style), loaded[url] == nil else { return }
            do {
                try await projectGate.run {
                    guard self.loaded[url] == nil else { return }   // a job loaded it meanwhile
                    try await self.load(url)
                }
            } catch {
                // Nothing to show yet: a Generate tries again and says what went wrong.
                note("Couldn't load \(url.lastPathComponent): \(error)")
            }
        }
        #endif
    }

    func restart() async throws {
        loading?.cancel()
        loaded = [:]
        loading = Task { await loadModels() }
        await loading?.value
    }

    #if canImport(CoreAI)
    private func model(for style: MusicStyle) async throws -> MusicModel {
        await loading?.value
        guard let url = ModelFiles.url(for: style) else { throw GeneratorProblem.notInBuild }
        if let model = loaded[url] as? MusicModel { return model }
        do {
            return try await load(url)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            note("Couldn't load \(url.lastPathComponent): \(error)")
            throw GeneratorProblem.couldNotLoad
        }
    }

    /// Runs a project job: waits its turn (`projectGate`), and turns what goes wrong into words
    /// for the person (the technical error goes to the log).
    private func projectJob<T>(_ name: String, _ job: () async throws -> T) async throws -> T {
        do {
            return try await projectGate.run(job)
        } catch let error as GeneratorProblem {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            note("\(name) failed: \(error)")
            throw GeneratorProblem.writingFailed
        }
    }

    /// Loads a model on `deviceUnit`. On iPhone/iPad it first frees the other loaded ones. A
    /// second call for a model already loading waits for that load. After launch, the status
    /// is `.loadingModel` meanwhile.
    @discardableResult
    private func load(_ url: URL, quietly: Bool = false) async throws -> MusicModel {
        if let pending = pending[url] { return try await pending.value as! MusicModel }
        // User-initiated, and held as a process activity: the tutorial promises the model, and
        // App Nap otherwise slows a first (cold, ~20 s) load to minutes while the window is
        // in the background.
        let task = Task<AnyObject, Error>(priority: .userInitiated) { @MainActor in
            if Self.keepsOneModel { self.loaded = [:] }
            let start = Date()
            let model = try await BusyActivity.during("Loading the music model") {
                try await MusicModel(contentsOf: url, computeUnit: Self.deviceUnit)
            }
            self.loaded[url] = model
            self.note(String(format: "Loaded %@ in %.1f s", url.lastPathComponent, Date().timeIntervalSince(start)))
            return model
        }
        pending[url] = task
        if currentStatus == .ready, !quietly { currentStatus = .loadingModel }
        defer {
            pending[url] = nil
            if pending.isEmpty, currentStatus == .loadingModel { currentStatus = .ready }
        }
        return try await task.value as! MusicModel
    }

    /// iPhone/iPad: only the CPU. On the GPU, Metal's compiler turns the int8 weights back into
    /// full numbers while preparing the model, which needs about 3 GB and crashed real devices
    /// (out of memory). Preferring the Neural Engine doesn't avoid that: it can't take this
    /// model's fp32 inputs and outputs, and Core AI then falls back to the GPU. Mac: Core AI decides.
    static var deviceUnit: ComputeUnitKind? {
        #if os(iOS)
        return .cpu
        #else
        return nil
        #endif
    }
    #endif

    /// iPhone/iPad keep one project model loaded at a time (memory); the Mac keeps all.
    nonisolated static var keepsOneModel: Bool {
        #if os(iOS)
        return true
        #else
        return false
        #endif
    }

    /// The model's notes as a snapshot (same shape a server answer becomes).
    private static func snapshot(_ result: MusicEngine.Result, style: MusicStyle, tracks: [TrackID], seed: UInt32) -> SongSnapshot {
        var wire = WireSong(seed: Int(seed), seconds: result.seconds,
                            tracks: Dictionary(uniqueKeysWithValues: tracks.map { ($0.rawValue, result.tracks[$0] ?? []) }),
                            key: result.key)
        wire.tempo = result.tempo?.bpm
        wire.beatOffset = result.tempo?.offset
        return wire.snapshot(style: style, instruments: style.defaultInstruments, tracks: tracks)
    }

    func generate(style: MusicStyle, model: NoteModel, length: Double, seed: UInt32?,
                  tracks: [TrackID], busyness: [TrackID: Double], noteLength: [TrackID: Double],
                  music: MusicSettings, keeping song: SongSnapshot?,
                  locked: Set<TrackID>) -> AsyncThrowingStream<GenerationEvent, Error> {
        let seed = seed ?? UInt32.random(in: 0...UInt32.max)
        let kept = song.map { s in Dictionary(uniqueKeysWithValues: s.tracks.map { ($0.id, $0.notes) }) }
        return AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                do {
                    #if canImport(CoreAI)
                    let log: @Sendable (String) -> Void = { line in Task { @MainActor in self.note(line) } }
                    let parts = locked.isEmpty ? Self.parts(for: length) : [length]
                    let result = try await self.projectJob("Generate") {
                        let engineModel = try await self.model(for: style)
                        // The first part, then (a long take) the rest 30 s at a time, each
                        // handed over as it lands so the take plays while it is written.
                        var result = try await Self.detachedJob(priority: .userInitiated) {
                            try await MusicEngine.generate(model: engineModel, seconds: parts[0], seed: UInt64(seed), tracks: tracks,
                                                           busyness: busyness, noteLength: noteLength, music: music,
                                                           keeping: kept, locked: locked, log: log)
                        }
                        // A part can end a little past where it was asked to (on a bar), so each
                        // next one writes what is left: 30 s, or the rest when 45 s or less.
                        var i = 0
                        while parts.count > 1, length - result.seconds >= 1 {
                            continuation.yield(.partial(Self.snapshot(result, style: style, tracks: tracks, seed: seed)))
                            i += 1
                            let left = length - result.seconds, more = left <= 45 ? left : 30
                            let so = result, partSeed = UInt64(seed) &+ UInt64(i) &* 7919
                            log(String(format: "writing %.0f s more (to %.0f s)", more, so.seconds + more))
                            result = try await Self.detachedJob(priority: .userInitiated) {
                                try await MusicEngine.extend(model: engineModel, song: so.tracks, seconds: so.seconds, by: more,
                                                             seed: partSeed, tracks: tracks, busyness: busyness,
                                                             noteLength: noteLength, music: music)
                            }
                        }
                        return result
                    }
                    continuation.yield(.finished(Self.snapshot(result, style: style, tracks: tracks, seed: seed)))
                    continuation.finish()
                    #else
                    throw GeneratorProblem.unsupportedDevice
                    #endif
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// How a take of `length` seconds is written: a short one at once; a longer one as a 30 s
    /// start, then 30 s at a time (a last bit under 15 s joins the part before it), so the start
    /// plays about half a minute after Generate instead of after the whole take.
    nonisolated static func parts(for length: Double) -> [Double] {
        let first = 30.0, step = 30.0
        guard length > 45 else { return [length] }
        var parts = [first]
        var left = length - first
        while left > 0 {
            if left <= step + 15 { parts.append(left); break }
            parts.append(step); left -= step
        }
        return parts
    }

    func extend(_ song: SongSnapshot, by seconds: Double, model: NoteModel, seed: UInt32?,
                busyness: [TrackID: Double], noteLength: [TrackID: Double],
                music: MusicSettings) async throws -> SongSnapshot {
        #if canImport(CoreAI)
        let seed = seed ?? UInt32.random(in: 0...UInt32.max)
        let notes = Dictionary(uniqueKeysWithValues: song.tracks.map { ($0.id, $0.notes) })
        let ids = song.trackIDs, length = song.lengthSeconds
        let result = try await projectJob("Extend") {
            let engineModel = try await self.model(for: song.style)
            return try await Self.detachedJob(priority: .userInitiated) {
                try await MusicEngine.extend(model: engineModel, song: notes, seconds: length, by: seconds, seed: UInt64(seed),
                                             tracks: ids, busyness: busyness, noteLength: noteLength, music: music)
            }
        }
        return Self.extended(song, with: result, seed: seed)
        #else
        throw GeneratorProblem.unsupportedDevice
        #endif
    }

    /// `song` at its new length after `MusicEngine.extend`.
    private static func extended(_ song: SongSnapshot, with result: MusicEngine.Result, seed: UInt32) -> SongSnapshot {
        var longer = song
        for i in longer.tracks.indices { longer.tracks[i].notes = result.tracks[longer.tracks[i].id] ?? [] }
        longer.lengthSeconds = result.seconds
        longer.seed = seed
        longer.detectedKey = result.key
        longer.tempo = result.tempo?.bpm
        longer.beatOffset = result.tempo?.offset
        return longer
    }

    func rewrite(track: TrackID, model: NoteModel, in song: SongSnapshot, seed: UInt32,
                 range: ClosedRange<Double>?, busyness: Double, noteLength: Double,
                 music: MusicSettings) async throws -> (notes: [Note], detectedKey: String?) {
        #if canImport(CoreAI)
        let notes = Dictionary(uniqueKeysWithValues: song.tracks.map { ($0.id, $0.notes) })
        let length = song.lengthSeconds
        let result = try await projectJob("Rewrite") {
            let engineModel = try await self.model(for: song.style)
            return try await Self.detachedJob(priority: .userInitiated) {
                try await MusicEngine.rewrite(model: engineModel, track: track, song: notes, seconds: length, seed: UInt64(seed),
                                              range: range, busyness: busyness, noteLength: noteLength, music: music)
            }
        }
        return (result.notes, result.key)
        #else
        throw GeneratorProblem.unsupportedDevice
        #endif
    }
}

// MARK: - Radio (paced jobs)

/// A generator that can run the Radio's jobs at its budget's pace: the model busy for at most
/// `pace.share` of the time (`PacedModel`), on the budget's compute unit, at utility priority.
/// Clients without it (the Python server, the fake) are used through plain `generate`/`extend`.
@MainActor
protocol PacedGenerating: AnyObject {
    func pacedGenerate(style: MusicStyle, length: Double, seed: UInt32, tracks: [TrackID],
                       busyness: [TrackID: Double], noteLength: [TrackID: Double], music: MusicSettings,
                       pacing: RadioPacing, pace: RadioPace) async throws -> SongSnapshot
    func pacedExtend(_ song: SongSnapshot, by seconds: Double, seed: UInt32, busyness: [TrackID: Double],
                     noteLength: [TrackID: Double], music: MusicSettings, pacing: RadioPacing, pace: RadioPace) async throws -> SongSnapshot
    /// Frees the Radio's own model (after the station has been stopped for a while).
    func releasePacedModel()
}

/// The Radio gets its own model instance (one, for the station's style and compute unit), so
/// its jobs never share a model's cache with a project's job running at the same time, and the
/// projects' models, units and priorities stay exactly as they were.
extension OnDeviceGeneratorClient: PacedGenerating {
    func pacedGenerate(style: MusicStyle, length: Double, seed: UInt32, tracks: [TrackID],
                       busyness: [TrackID: Double], noteLength: [TrackID: Double], music: MusicSettings,
                       pacing: RadioPacing, pace: RadioPace) async throws -> SongSnapshot {
        #if canImport(CoreAI)
        let result = try await radioJob("Radio song") {
            let paced = PacedModel(try await self.radioModel(for: style, unit: pacing.computeUnit), pace: pace)
            return try await Self.detached {
                try await MusicEngine.generate(model: paced, seconds: length, seed: UInt64(seed), tracks: tracks,
                                               busyness: busyness, noteLength: noteLength, music: music)
            }
        }
        return Self.snapshot(result, style: style, tracks: tracks, seed: seed)
        #else
        throw GeneratorProblem.unsupportedDevice
        #endif
    }

    func pacedExtend(_ song: SongSnapshot, by seconds: Double, seed: UInt32, busyness: [TrackID: Double],
                     noteLength: [TrackID: Double], music: MusicSettings, pacing: RadioPacing, pace: RadioPace) async throws -> SongSnapshot {
        #if canImport(CoreAI)
        let notes = Dictionary(uniqueKeysWithValues: song.tracks.map { ($0.id, $0.notes) })
        let ids = song.trackIDs, length = song.lengthSeconds
        let result = try await radioJob("Radio extend") {
            let paced = PacedModel(try await self.radioModel(for: song.style, unit: pacing.computeUnit), pace: pace)
            return try await Self.detached {
                try await MusicEngine.extend(model: paced, song: notes, seconds: length, by: seconds, seed: UInt64(seed),
                                             tracks: ids, busyness: busyness, noteLength: noteLength, music: music)
            }
        }
        return Self.extended(song, with: result, seed: seed)
        #else
        throw GeneratorProblem.unsupportedDevice
        #endif
    }

    func releasePacedModel() {
        radioModelSlot = nil
    }

    /// A Radio job: one at a time on the Radio's model, errors in words for the person.
    private func radioJob<T>(_ name: String, _ job: () async throws -> T) async throws -> T {
        do {
            return try await radioGate.run(job)
        } catch let error as GeneratorProblem {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            note("\(name) failed: \(error)")
            throw GeneratorProblem.writingFailed
        }
    }

    /// Runs `job` off the main actor at utility priority; cancelling the caller cancels it.
    private static func detached<T: Sendable>(_ job: @escaping @Sendable () async throws -> T) async throws -> T {
        let task = Task.detached(priority: .utility, operation: job)
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    #if canImport(CoreAI)
    private func radioModel(for style: MusicStyle, unit: RadioComputeUnit) async throws -> MusicModel {
        await loading?.value
        guard let url = ModelFiles.url(for: style) else { throw GeneratorProblem.notInBuild }
        let unit = Self.radioUnit(unit, hasFixedUnit: Self.deviceUnit != nil)
        if let slot = radioModelSlot, slot.url == url, slot.unit == unit, let model = slot.model as? MusicModel {
            return model
        }
        radioModelSlot = nil   // one Radio model at a time
        let start = Date()
        let computeUnit = unit == .neuralEngine ? .neuralEngine : Self.deviceUnit
        let model: MusicModel
        do {
            // iPhone/iPad: never alongside a project's load (see `projectGate`).
            model = Self.keepsOneModel
                ? try await projectGate.run { try await MusicModel(contentsOf: url, computeUnit: computeUnit) }
                : try await MusicModel(contentsOf: url, computeUnit: computeUnit)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            note("Radio couldn't load \(url.lastPathComponent): \(error)")
            throw GeneratorProblem.couldNotLoad
        }
        radioModelSlot = (url, unit, model)
        note(String(format: "Radio loaded %@ (%@) in %.1f s", url.lastPathComponent, unit.rawValue,
                    Date().timeIntervalSince(start)))
        return model
    }
    #endif
}

#if canImport(CoreAI)
/// The client runs one job at a time (the view model won't start another while busy), so the
/// model is never used from two places at once.
extension MusicModel: @unchecked Sendable {}
#endif

extension OnDeviceGeneratorClient {
    /// Runs `job` off the main actor; cancelling the caller cancels it.
    fileprivate static func detachedJob<T: Sendable>(priority: TaskPriority,
                                                     _ job: @escaping @Sendable () async throws -> T) async throws -> T {
        let task = Task.detached(priority: priority) {
            try await BusyActivity.during("Writing music") { try await job() }
        }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }
}

/// Keeps the system from napping or idling the app while the model loads or writes, even with
/// the window in the background (App Nap throttles a background app's work by default).
enum BusyActivity {
    nonisolated static func during<T>(_ reason: String, _ body: () async throws -> T) async rethrows -> T {
        let token = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
                                                          reason: reason)
        defer { ProcessInfo.processInfo.endActivity(token) }
        return try await body()
    }
}

/// What can keep the on-device generator from writing, in words for the person: what happened,
/// that their songs are safe, and what they can do. The technical cause goes to the log.
enum GeneratorProblem: LocalizedError, Equatable {
    /// The build has no music model.
    case notInBuild
    /// The system is older than Core AI needs.
    case needsNewerSystem
    /// This device can't run the model at all (e.g. the Simulator).
    case unsupportedDevice
    /// The model is there but didn't load (most often: not enough free memory).
    case couldNotLoad
    /// The model loaded but a job failed partway.
    case writingFailed

    var message: String {
        switch self {
        case .notInBuild:
            L("This copy of Saudade doesn't include its music model, so it can't write new music. Your songs still play and edit.")
        case .needsNewerSystem:
            #if os(macOS)
            L("Writing new music needs macOS 27 or later. Your songs still play and edit.")
            #else
            L("Writing new music needs iOS 27 or iPadOS 27 or later. Your songs still play and edit.")
            #endif
        case .unsupportedDevice:
            L("This device can't run Saudade's music model, so it can't write new music. Your songs still play and edit.")
        case .couldNotLoad:
            L("Saudade couldn't get its music model ready. Closing a few other apps frees up memory; then try again.")
        case .writingFailed:
            L("Something went wrong while writing. Your current take is safe; try again.")
        }
    }

    var errorDescription: String? { message }
}

/// One at a time: `run` waits for the jobs before it, in order. A job cancelled while waiting
/// ends as soon as its turn comes, without running.
@MainActor
final class JobGate {
    private var busy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func run<T>(_ job: () async throws -> T) async throws -> T {
        if busy {
            await withCheckedContinuation { waiting.append($0) }   // the one before hands over
        } else {
            busy = true
        }
        defer {
            if waiting.isEmpty { busy = false } else { waiting.removeFirst().resume() }
        }
        try Task.checkCancellation()
        return try await job()
    }
}
