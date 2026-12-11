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
    nonisolated static let notReadyReason = "The on-device music model isn't in this build."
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

    struct NotReady: LocalizedError {
        var errorDescription: String? { OnDeviceGeneratorClient.notReadyReason }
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
            note(Self.notReadyReason)
            currentStatus = .offline(reason: Self.notReadyReason)
            return
        }
        #if canImport(CoreAI)
        guard #available(macOS 27.0, iOS 27.0, *) else {
            currentStatus = .offline(reason: "On-device generation needs macOS or iOS 27.")
            return
        }
        finetunedStyles = Set(MusicStyle.allCases.filter(ModelFiles.hasOwnModel))
        // Mac: every style's model up front. iPhone/iPad: only the first one; the others load
        // when a style needs them (see `model(for:)`), so only one sits in memory.
        let styles = Self.keepsOneModel ? Array(MusicStyle.allCases.prefix(1)) : MusicStyle.allCases
        for style in styles {
            guard let url = ModelFiles.url(for: style), loaded[url] == nil else { continue }
            do {
                try await load(url)
            } catch {
                note("Couldn't load \(url.lastPathComponent): \(error.localizedDescription)")
                currentStatus = .offline(reason: "The music model couldn't be loaded.")
                return
            }
        }
        currentStatus = .ready
        #else
        currentStatus = .offline(reason: Self.notReadyReason)
        #endif
    }

    /// iPhone/iPad keep one project model loaded, so picking the other style loads its model
    /// now, while the person is still choosing, instead of inside Generate. The Mac has them all.
    func prepare(style: MusicStyle) {
        #if canImport(CoreAI)
        guard #available(macOS 27.0, iOS 27.0, *) else { return }
        Task {
            await loading?.value
            guard currentStatus.acceptsJobs, let url = ModelFiles.url(for: style), loaded[url] == nil else { return }
            do {
                try await load(url)
            } catch {
                note("Couldn't load \(url.lastPathComponent): \(error.localizedDescription)")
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
    @available(macOS 27.0, iOS 27.0, *)
    private func model(for style: MusicStyle) async throws -> MusicModel {
        await loading?.value
        guard let url = ModelFiles.url(for: style) else { throw NotReady() }
        if let model = loaded[url] as? MusicModel { return model }
        return try await load(url)
    }

    /// Loads a model on `deviceUnit`. On iPhone/iPad it first frees the other loaded ones. A
    /// second call for a model already loading waits for that load. After launch, the status
    /// is `.loadingModel` meanwhile.
    @available(macOS 27.0, iOS 27.0, *) @discardableResult
    private func load(_ url: URL) async throws -> MusicModel {
        if let pending = pending[url] { return try await pending.value as! MusicModel }
        let task = Task<AnyObject, Error> { @MainActor in
            if Self.keepsOneModel { self.loaded = [:] }
            let start = Date()
            let model = try await MusicModel(contentsOf: url, computeUnit: Self.deviceUnit)
            self.loaded[url] = model
            self.note(String(format: "Loaded %@ in %.1f s", url.lastPathComponent, Date().timeIntervalSince(start)))
            return model
        }
        pending[url] = task
        if currentStatus == .ready { currentStatus = .loadingModel }
        defer {
            pending[url] = nil
            if pending.isEmpty, currentStatus == .loadingModel { currentStatus = .ready }
        }
        return try await task.value as! MusicModel
    }

    /// iPhone/iPad: the Neural Engine. On the GPU, Metal's compiler turns the int8 weights back
    /// into full numbers while preparing the model, which needs gigabytes and crashed real
    /// devices (out of memory in MPSGraph's DequantizeOp lowering). Mac: Core AI decides.
    @available(macOS 27.0, iOS 27.0, *)
    static var deviceUnit: ComputeUnitKind? {
        #if os(iOS)
        return .neuralEngine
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
                    guard #available(macOS 27.0, iOS 27.0, *) else { throw NotReady() }
                    let engineModel = try await self.model(for: style)
                    let log: @Sendable (String) -> Void = { line in Task { @MainActor in self.note(line) } }
                    let result = try await Task.detached(priority: .userInitiated) {
                        try await MusicEngine.generate(model: engineModel, seconds: length, seed: UInt64(seed), tracks: tracks,
                                                       busyness: busyness, noteLength: noteLength, music: music,
                                                       keeping: kept, locked: locked, log: log)
                    }.value
                    continuation.yield(.finished(Self.snapshot(result, style: style, tracks: tracks, seed: seed)))
                    continuation.finish()
                    #else
                    throw NotReady()
                    #endif
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func extend(_ song: SongSnapshot, by seconds: Double, model: NoteModel, seed: UInt32?,
                busyness: [TrackID: Double], noteLength: [TrackID: Double],
                music: MusicSettings) async throws -> SongSnapshot {
        #if canImport(CoreAI)
        guard #available(macOS 27.0, iOS 27.0, *) else { throw NotReady() }
        let engineModel = try await self.model(for: song.style)
        let seed = seed ?? UInt32.random(in: 0...UInt32.max)
        let notes = Dictionary(uniqueKeysWithValues: song.tracks.map { ($0.id, $0.notes) })
        let ids = song.trackIDs, length = song.lengthSeconds
        let result = try await Task.detached(priority: .userInitiated) {
            try await MusicEngine.extend(model: engineModel, song: notes, seconds: length, by: seconds, seed: UInt64(seed),
                                         tracks: ids, busyness: busyness, noteLength: noteLength, music: music)
        }.value
        return Self.extended(song, with: result, seed: seed)
        #else
        throw NotReady()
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
        guard #available(macOS 27.0, iOS 27.0, *) else { throw NotReady() }
        let engineModel = try await self.model(for: song.style)
        let notes = Dictionary(uniqueKeysWithValues: song.tracks.map { ($0.id, $0.notes) })
        let length = song.lengthSeconds
        let result = try await Task.detached(priority: .userInitiated) {
            try await MusicEngine.rewrite(model: engineModel, track: track, song: notes, seconds: length, seed: UInt64(seed),
                                          range: range, busyness: busyness, noteLength: noteLength, music: music)
        }.value
        return (result.notes, result.key)
        #else
        throw NotReady()
        #endif
    }
}

// MARK: - Radio (paced jobs)

/// A generator that can run the Radio's jobs at its budget's pace: the model busy for at most
/// `busyShare` of the time (`PacedModel`), on the budget's compute unit, at utility priority.
/// Clients without it (the Python server, the fake) are used through plain `generate`/`extend`.
@MainActor
protocol PacedGenerating: AnyObject {
    func pacedGenerate(style: MusicStyle, length: Double, seed: UInt32, tracks: [TrackID],
                       busyness: [TrackID: Double], noteLength: [TrackID: Double], music: MusicSettings,
                       pacing: RadioPacing) async throws -> SongSnapshot
    func pacedExtend(_ song: SongSnapshot, by seconds: Double, seed: UInt32, busyness: [TrackID: Double],
                     noteLength: [TrackID: Double], music: MusicSettings, pacing: RadioPacing) async throws -> SongSnapshot
    /// Frees the Radio's own model (after the station has been stopped for a while).
    func releasePacedModel()
}

/// The Radio gets its own model instance (one, for the station's style and compute unit), so
/// its jobs never share a model's cache with a project's job running at the same time, and the
/// projects' models, units and priorities stay exactly as they were.
extension OnDeviceGeneratorClient: PacedGenerating {
    func pacedGenerate(style: MusicStyle, length: Double, seed: UInt32, tracks: [TrackID],
                       busyness: [TrackID: Double], noteLength: [TrackID: Double], music: MusicSettings,
                       pacing: RadioPacing) async throws -> SongSnapshot {
        #if canImport(CoreAI)
        guard #available(macOS 27.0, iOS 27.0, *) else { throw NotReady() }
        let paced = PacedModel(try await radioModel(for: style, unit: pacing.computeUnit), share: pacing.busyShare)
        let result = try await Self.detached {
            try await MusicEngine.generate(model: paced, seconds: length, seed: UInt64(seed), tracks: tracks,
                                           busyness: busyness, noteLength: noteLength, music: music)
        }
        return Self.snapshot(result, style: style, tracks: tracks, seed: seed)
        #else
        throw NotReady()
        #endif
    }

    func pacedExtend(_ song: SongSnapshot, by seconds: Double, seed: UInt32, busyness: [TrackID: Double],
                     noteLength: [TrackID: Double], music: MusicSettings, pacing: RadioPacing) async throws -> SongSnapshot {
        #if canImport(CoreAI)
        guard #available(macOS 27.0, iOS 27.0, *) else { throw NotReady() }
        let paced = PacedModel(try await radioModel(for: song.style, unit: pacing.computeUnit), share: pacing.busyShare)
        let notes = Dictionary(uniqueKeysWithValues: song.tracks.map { ($0.id, $0.notes) })
        let ids = song.trackIDs, length = song.lengthSeconds
        let result = try await Self.detached {
            try await MusicEngine.extend(model: paced, song: notes, seconds: length, by: seconds, seed: UInt64(seed),
                                         tracks: ids, busyness: busyness, noteLength: noteLength, music: music)
        }
        return Self.extended(song, with: result, seed: seed)
        #else
        throw NotReady()
        #endif
    }

    func releasePacedModel() {
        radioModelSlot = nil
    }

    /// Runs `job` off the main actor at utility priority; cancelling the caller cancels it.
    private static func detached<T: Sendable>(_ job: @escaping @Sendable () async throws -> T) async throws -> T {
        let task = Task.detached(priority: .utility, operation: job)
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    #if canImport(CoreAI)
    @available(macOS 27.0, iOS 27.0, *)
    private func radioModel(for style: MusicStyle, unit: RadioComputeUnit) async throws -> MusicModel {
        await loading?.value
        guard let url = ModelFiles.url(for: style) else { throw NotReady() }
        if let slot = radioModelSlot, slot.url == url, slot.unit == unit, let model = slot.model as? MusicModel {
            return model
        }
        radioModelSlot = nil   // one Radio model at a time
        let start = Date()
        let model = try await MusicModel(contentsOf: url, computeUnit: unit == .neuralEngine ? .neuralEngine : Self.deviceUnit)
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
@available(macOS 27.0, iOS 27.0, *)
extension MusicModel: @unchecked Sendable {}
#endif
