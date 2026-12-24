import AVFoundation

/// One export: a song rendered to a file, off the main thread, with an `AudioEngine` of its own (as
/// the Radio's renderer has), so live playback never stops or reloads. Cancelling the task that
/// runs it stops the render within a moment, and leaves no file.
struct SongExport: Sendable {
    let snapshot: SongSnapshot
    let name: String
    let format: ProjectViewModel.ExportFormat
    /// nil: the whole song.
    let range: ClosedRange<Double>?
    let options: ExportOptions
    let url: URL

    /// `onProgress` gets 0...1, called off the main thread.
    func run(onProgress: @escaping @Sendable (Double) -> Void) async throws {
        let render = Task.detached(priority: .userInitiated) { try renderNow(onProgress) }
        try await withTaskCancellationHandler { try await render.value } onCancel: { render.cancel() }
    }

    private func renderNow(_ onProgress: @escaping (Double) -> Void) throws {
        let audio = AudioEngine()
        audio.load(snapshot)
        audio.applyMix(of: snapshot)
        var shown = 0
        let step: (Double) throws -> Void = { progress in
            try Task.checkCancellation()
            let percent = Int(progress * 100)
            if percent > shown { shown = percent; onProgress(progress) }
        }
        switch format {
        case .midi:
            try audio.midiData().write(to: url)
        case .stems:
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("stems-\(UUID().uuidString)/\(name)-stems", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
            try audio.exportStems(snapshot, to: folder, range: range, options: options,
                                  restartsLiveEngine: false, onProgress: step)
            try Task.checkCancellation()
            try StemArchive.zip(folder: folder, to: url)
        case .wav, .m4a:
            try audio.export(to: url, format: format == .wav ? .wav : .m4a, range: range, options: options,
                             restartsLiveEngine: false, onProgress: step)
        }
    }
}
