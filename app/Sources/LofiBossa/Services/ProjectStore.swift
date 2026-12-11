import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers

/// Autosave project store. Single-window app: there is no Save command.
///
/// - One folder per project under Application Support/LoFiBossa/Projects/<uuid>/project.json
///   (a folder leaves room for audio caches and thumbnails later).
/// - Every mutation calls `touch(_:)`; writes are debounced by 800 ms and written atomically.
/// - Window title subtitle shows "Saved" or "Saving…" from `saveState`.
/// - Delete moves a project to Recently Deleted (30 days) before it is really removed.
@MainActor @Observable
final class ProjectStore {
    enum SaveState: Equatable { case saved, saving, failed(String) }

    static let trashRetentionDays = 30

    private(set) var projects: [Project] = []
    private(set) var saveState: SaveState = .saved
    private var pending: [Project.ID: Task<Void, Never>] = [:]
    private var unsaved: [Project.ID: Project] = [:]   // latest value behind each pending debounce

    private let root: URL

    /// `root` is where the project folders live. The default is the real library (or
    /// `--data-dir PATH`, which keeps a test run out of it: the dev flags create projects, and
    /// nothing should ever have to delete the real folder to get a clean start). Tests pass a
    /// temporary folder.
    init(root: URL? = nil) {
        if let root {
            self.root = root
            return
        }
        let args = CommandLine.arguments
        if let flag = args.firstIndex(of: "--data-dir"), args.count > flag + 1 {
            // A relative path goes in the temporary folder (on a device there is no other path
            // to give), so a test run never touches the real library.
            let path = args[flag + 1]
            let dir = path.hasPrefix("/") ? URL(fileURLWithPath: path, isDirectory: true)
                : FileManager.default.temporaryDirectory.appendingPathComponent(path, isDirectory: true)
            self.root = dir.appendingPathComponent("Projects", isDirectory: true)
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            self.root = base.appendingPathComponent("LoFiBossa/Projects", isDirectory: true)
        }
    }

    /// Not deleted, newest-edited first by default (callers may re-sort for the library view).
    var active: [Project] { projects.filter { $0.deletedAt == nil } }
    /// In Recently Deleted, most recently deleted first.
    var trashed: [Project] {
        let deleted: [Project] = projects.filter { $0.deletedAt != nil }
        return deleted.sorted { (a: Project, b: Project) -> Bool in
            let aDate: Date = a.deletedAt ?? .distantPast
            let bDate: Date = b.deletedAt ?? .distantPast
            return aDate > bDate
        }
    }
    var recent: [Project] { Array(active.sorted { $0.modifiedAt > $1.modifiedAt }.prefix(6)) }

    func load() {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        projects = dirs.compactMap { dir in
            (try? Data(contentsOf: dir.appendingPathComponent("project.json")))
                .flatMap { try? decoder.decode(Project.self, from: $0) }
        }.sorted { $0.modifiedAt > $1.modifiedAt }
        purgeExpiredTrash()
    }

    @discardableResult
    func create(name: String? = nil, style: MusicStyle = .lofi) -> Project {
        var p = Project(name: name ?? nextUntitledName())
        p.style = style
        projects.insert(p, at: 0)
        touch(p)
        return p
    }

    /// Adds a project made elsewhere (the tutorial's song, written before it was saved), first
    /// in the library. Does nothing if it is already there.
    func insert(_ p: Project) {
        guard !projects.contains(where: { $0.id == p.id }) else { return }
        projects.insert(p, at: 0)
        touch(p)
    }

    @discardableResult
    func duplicate(_ p: Project) -> Project {
        var copy = p
        copy.id = UUID(); copy.name = p.name + " Copy"; copy.createdAt = .now; copy.modifiedAt = .now
        copy.deletedAt = nil
        for role in ProjectImageRole.allCases {   // the copy gets its own files
            guard let file = p.image(role) else { continue }
            let dir = folder(of: copy.id)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if (try? FileManager.default.copyItem(at: imageURL(file, of: p.id), to: dir.appendingPathComponent(file))) == nil {
                copy.setImage(nil, for: role)
            }
        }
        projects.insert(copy, at: 0); touch(copy)
        return copy
    }

    func update(_ p: Project) {
        guard let i = projects.firstIndex(where: { $0.id == p.id }) else { return }
        var updated = p; updated.modifiedAt = .now
        projects[i] = updated
        touch(updated)
    }

    func rename(_ p: Project, to name: String) {
        var updated = p
        updated.name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? p.name : name.trimmingCharacters(in: .whitespacesAndNewlines)
        update(updated)
    }

    /// Moves to Recently Deleted. No confirmation needed for this step; only permanent
    /// deletion asks for confirmation (handled by the caller, in the UI layer).
    func moveToTrash(_ p: Project) {
        var updated = p
        updated.deletedAt = .now
        update(updated)
    }

    func restoreFromTrash(_ p: Project) {
        var updated = p
        updated.deletedAt = nil
        update(updated)
    }

    func permanentlyDelete(_ p: Project) {
        projects.removeAll { $0.id == p.id }
        pending[p.id]?.cancel()
        pending[p.id] = nil
        let dir = root.appendingPathComponent(p.id.uuidString, isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Pictures

    private func folder(of id: Project.ID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }

    func imageURL(_ file: String, of id: Project.ID) -> URL { folder(of: id).appendingPathComponent(file) }

    /// The picture, decoded once and kept while memory allows (file names are never reused, so
    /// a changed picture is a new entry).
    func image(_ file: String?, of id: Project.ID) -> CGImage? {
        guard let file else { return nil }
        let url = imageURL(file, of: id)
        if let cached = Self.images.object(forKey: url as NSURL) { return (cached as! CGImage) }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        Self.images.setObject(image, forKey: url as NSURL)
        return image
    }
    private static let images = NSCache<NSURL, AnyObject>()

    /// Scales `data` (any image format) down to `role.maxPixels`, upright, saves it as a JPEG in
    /// the project's folder and returns its new file name.
    func saveImage(_ data: Data, role: ProjectImageRole, for id: Project.ID) throws -> String {
        guard let jpeg = Self.downscaledJPEG(data, maxPixels: role.maxPixels) else { throw ImageError() }
        let dir = folder(of: id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = "\(role.rawValue)-\(UUID().uuidString.prefix(8)).jpg"
        try jpeg.write(to: dir.appendingPathComponent(file), options: .atomic)
        return file
    }

    func deleteImage(_ file: String, of id: Project.ID) {
        let url = imageURL(file, of: id)
        Self.images.removeObject(forKey: url as NSURL)
        try? FileManager.default.removeItem(at: url)
    }

    struct ImageError: LocalizedError {
        var errorDescription: String? { String(localized: "That file isn't a picture this app can read.") }
    }

    static func downscaledJPEG(_ data: Data, maxPixels: Int) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,   // upright, as the photo was taken
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? out as Data : nil
    }

    private func purgeExpiredTrash() {
        let cutoff = Calendar.current.date(byAdding: .day, value: -Self.trashRetentionDays, to: .now)!
        for p in projects where (p.deletedAt ?? .distantFuture) < cutoff {
            permanentlyDelete(p)
        }
    }

    /// Still called what the app called it ("Untitled Track 3"): nobody named it.
    static func hasDefaultName(_ name: String) -> Bool {
        (1...500).contains { name == String(localized: "Untitled Track \($0)") || name == "Untitled Track \($0)" }
    }

    /// A song nobody wrote, named or gave a picture: no takes, the name the app gave it, no
    /// images. (Whether it is being written right now is the caller's to know.)
    static func isUntouched(_ p: Project) -> Bool {
        p.deletedAt == nil && p.versions.isEmpty && hasDefaultName(p.name)
            && ProjectImageRole.allCases.allSatisfy { p.image($0) == nil }
    }

    /// Removes a song that was opened and left without ever being written. Returns whether it did.
    @discardableResult
    func removeIfUntouched(_ id: Project.ID) -> Bool {
        guard let p = projects.first(where: { $0.id == id }), Self.isUntouched(p) else { return false }
        permanentlyDelete(p)
        return true
    }

    /// At launch: songs left empty by an earlier run (a generate that failed, a New Song closed).
    func removeUntouchedLeftovers() {
        for p in projects where Self.isUntouched(p) { permanentlyDelete(p) }
    }

    private func nextUntitledName() -> String {
        let used = Set(projects.map(\.name))
        var n = 1
        while used.contains("Untitled Track \(n)") { n += 1 }
        return String(localized: "Untitled Track \(n)")
    }

    private func touch(_ p: Project) {
        saveState = .saving
        unsaved[p.id] = p
        pending[p.id]?.cancel()
        pending[p.id] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.writeNow(p)
        }
    }

    private func writeNow(_ p: Project) {
        do {
            let dir = root.appendingPathComponent(p.id.uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(p).write(to: dir.appendingPathComponent("project.json"), options: .atomic)
            saveState = .saved
        } catch {
            saveState = .failed(error.localizedDescription)
        }
        unsaved[p.id] = nil
        pending[p.id] = nil
    }

    /// Writes every debounced edit immediately, bypassing the 800 ms wait. Called when the
    /// app is about to quit, so an edit made just before Cmd-Q is never lost.
    func flushPendingSaves() {
        for (id, task) in pending {
            task.cancel()
            if let p = unsaved[id] { writeNow(p) }
        }
    }
}
