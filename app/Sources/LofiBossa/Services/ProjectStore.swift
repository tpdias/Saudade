import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers

/// Autosave project store. Single-window app: there is no Save command.
///
/// - One folder per project under Application Support/LoFiBossa/Projects/<uuid>/project.json
///   (a folder leaves room for audio caches and thumbnails later).
/// - Every mutation calls `touch(_:)`; writes are debounced by 800 ms and written atomically.
/// - An edit that couldn't be written stays in `unsaved`; `StoreNotices` says so, with Try Again.
/// - Delete moves a project to Recently Deleted (30 days) before it is really removed.
@MainActor @Observable
final class ProjectStore {
    enum SaveState: Equatable { case saved, saving, failed(String) }

    static let trashRetentionDays = 30

    private(set) var projects: [Project] = []
    /// Folders, in the order they were made. Kept in `folders.json` next to the project folders.
    private(set) var folders: [Folder] = []
    private(set) var saveState: SaveState = .saved
    private var pending: [Project.ID: Task<Void, Never>] = [:]
    private var unsaved: [Project.ID: Project] = [:]   // latest value not on disk yet
    /// Songs whose last write failed, and whether the folders' did: `.failed` until all are written.
    private var failedSaves: Set<Project.ID> = []
    private var foldersFailed = false
    /// `folders.json` is there but couldn't be read: the next save keeps it under another name first.
    private var foldersUnreadable = false
    /// My Sounds, in the order they were saved. Kept in `my-sounds.json`, like the folders.
    private(set) var savedSounds: [SavedSound] = []
    private var soundsFailed = false
    private var soundsUnreadable = false

    /// How many songs `load()` found but couldn't read (damaged, or saved by a newer version).
    /// Their files are left exactly as they are. 0 again once the notice is closed.
    private(set) var unreadableCount = 0
    func dismissUnreadableNotice() { unreadableCount = 0 }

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
        unreadableCount = 0
        projects = dirs.compactMap { dir -> Project? in
            let file = dir.appendingPathComponent("project.json")
            guard FileManager.default.fileExists(atPath: file.path) else { return nil }
            if let data = try? Data(contentsOf: file), let project = try? decoder.decode(Project.self, from: data) { return project }
            unreadableCount += 1
            return nil
        }.sorted { $0.modifiedAt > $1.modifiedAt }
        let saved = (try? Data(contentsOf: foldersFile)).flatMap { try? decoder.decode([Folder].self, from: $0) }
        folders = saved ?? []
        foldersUnreadable = saved == nil && FileManager.default.fileExists(atPath: foldersFile.path)
        let sounds = (try? Data(contentsOf: soundsFile)).flatMap { try? decoder.decode([SavedSound].self, from: $0) }
        savedSounds = sounds ?? []
        soundsUnreadable = sounds == nil && FileManager.default.fileExists(atPath: soundsFile.path)
        purgeExpiredTrash()
    }

    // MARK: My Sounds

    private var soundsFile: URL { root.appendingPathComponent("my-sounds.json") }

    func savedSounds(for id: TrackID) -> [SavedSound] { savedSounds.filter { $0.track == id } }
    func add(_ sound: SavedSound) { savedSounds.append(sound); saveSounds() }
    func rename(_ sound: SavedSound, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let i = savedSounds.firstIndex(where: { $0.id == sound.id }) else { return }
        savedSounds[i].name = name
        saveSounds()
    }
    /// Songs that use it keep how they sound.
    func delete(_ sound: SavedSound) { savedSounds.removeAll { $0.id == sound.id }; saveSounds() }

    private func saveSounds() {
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            if soundsUnreadable { try keepUnreadable(soundsFile); soundsUnreadable = false }
            try JSONEncoder().encode(savedSounds).write(to: soundsFile, options: .atomic)
            soundsFailed = false
            updateSaveState()
        } catch {
            soundsFailed = true
            saveState = .failed(error.localizedDescription)
        }
    }

    // MARK: Folders

    func folder(_ id: Folder.ID?) -> Folder? { id.flatMap { id in folders.first { $0.id == id } } }

    /// Folders directly inside `parent` (nil: the top of the library), by name.
    func folders(in parent: Folder.ID?) -> [Folder] {
        folders.filter { $0.parentID == parent }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Live songs directly in `folder` (nil: not in any folder), newest-edited first. A song whose
    /// folder no longer exists counts as being at the top.
    func songs(in folder: Folder.ID?) -> [Project] {
        active.filter { (self.folder($0.folderID)?.id) == folder }.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    /// The folders above `id`, outermost first, ending with `id` itself.
    func path(to id: Folder.ID) -> [Folder] {
        var result: [Folder] = []
        var current = folder(id)
        while let f = current, !result.contains(where: { $0.id == f.id }) {
            result.insert(f, at: 0)
            current = folder(f.parentID)
        }
        return result
    }

    @discardableResult
    func createFolder(name: String, in parent: Folder.ID? = nil) -> Folder {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let f = Folder(name: trimmed.isEmpty ? String(localized: "New Folder") : trimmed, parentID: parent)
        folders.append(f)
        saveFolders()
        return f
    }

    func renameFolder(_ id: Folder.ID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let i = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[i].name = trimmed
        saveFolders()
    }

    /// Deletes the folder; what was in it (songs and folders) moves up to its parent.
    func deleteFolder(_ id: Folder.ID) {
        guard let f = folder(id) else { return }
        for i in folders.indices where folders[i].parentID == id { folders[i].parentID = f.parentID }
        for p in projects where p.folderID == id { setFolder(f.parentID, for: p) }
        folders.removeAll { $0.id == id }
        saveFolders()
    }

    /// Puts a song in a folder (nil: back at the top). Moving is not an edit of the song, so its
    /// "last edited" date stays.
    func move(_ project: Project.ID, to folder: Folder.ID?) {
        guard let p = projects.first(where: { $0.id == project }), p.folderID != folder else { return }
        setFolder(folder, for: p)
    }

    /// Puts a folder inside another (nil: the top). Not into itself or one of its own folders.
    func moveFolder(_ id: Folder.ID, to parent: Folder.ID?) {
        guard let i = folders.firstIndex(where: { $0.id == id }), folders[i].parentID != parent else { return }
        if let parent, path(to: parent).contains(where: { $0.id == id }) { return }
        folders[i].parentID = parent
        saveFolders()
    }

    private func setFolder(_ folder: Folder.ID?, for p: Project) {
        guard let i = projects.firstIndex(where: { $0.id == p.id }) else { return }
        projects[i].folderID = folder
        touch(projects[i])
    }

    private var foldersFile: URL { root.appendingPathComponent("folders.json") }

    /// Puts an unreadable `folders.json` aside as `folders-unreadable.json` (then `-2`, `-3`…), so
    /// writing the new one can't lose it. If that fails, the save fails too and can be tried again.
    private func keepUnreadable(_ file: URL) throws {
        let name = file.deletingPathExtension().lastPathComponent
        var copy = root.appendingPathComponent("\(name)-unreadable.json")
        var n = 2
        while FileManager.default.fileExists(atPath: copy.path) {
            copy = root.appendingPathComponent("\(name)-unreadable-\(n).json")
            n += 1
        }
        try FileManager.default.copyItem(at: file, to: copy)
    }

    private func saveFolders() {
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            if foldersUnreadable { try keepUnreadable(foldersFile); foldersUnreadable = false }
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(folders).write(to: foldersFile, options: .atomic)
            foldersFailed = false
            updateSaveState()
        } catch {
            foldersFailed = true
            saveState = .failed(error.localizedDescription)
        }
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

    // Rename, Recently Deleted and folders change the song as it is stored now, never the copy
    // passed in: a view may hold one from before the last take was saved. Views go through
    // `AppSession`, which also tells the song's live view model.

    func rename(_ p: Project, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, var updated = projects.first(where: { $0.id == p.id }) else { return }
        updated.name = name
        update(updated)
    }

    /// Moves to Recently Deleted. No confirmation needed for this step; only permanent
    /// deletion asks for confirmation (handled by the caller, in the UI layer).
    func moveToTrash(_ p: Project) {
        guard var updated = projects.first(where: { $0.id == p.id }) else { return }
        updated.deletedAt = .now
        update(updated)
    }

    func restoreFromTrash(_ p: Project) {
        guard var updated = projects.first(where: { $0.id == p.id }) else { return }
        updated.deletedAt = nil
        update(updated)
    }

    func permanentlyDelete(_ p: Project) {
        projects.removeAll { $0.id == p.id }
        pending[p.id]?.cancel()
        pending[p.id] = nil
        unsaved[p.id] = nil
        failedSaves.remove(p.id)
        updateSaveState()
        let dir = root.appendingPathComponent(p.id.uuidString, isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Talk

    /// The song's chat, in a file of its own beside it: a chat that can't be read never costs the song.
    func talk(of id: Project.ID) -> SavedTalk? {
        (try? Data(contentsOf: talkFile(of: id))).flatMap { try? JSONDecoder().decode(SavedTalk.self, from: $0) }
    }

    /// Only for songs in the library: one deleted meanwhile stays deleted.
    func saveTalk(_ talk: SavedTalk, of id: Project.ID) {
        guard projects.contains(where: { $0.id == id }) else { return }
        try? FileManager.default.createDirectory(at: folder(of: id), withIntermediateDirectories: true)
        try? JSONEncoder().encode(talk).write(to: talkFile(of: id), options: .atomic)
    }

    private func talkFile(of id: Project.ID) -> URL { folder(of: id).appendingPathComponent("talk.json") }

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
        unsaved[p.id] = p
        updateSaveState()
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
            unsaved[p.id] = nil
            pending[p.id] = nil
            failedSaves.remove(p.id)
            updateSaveState()
        } catch {
            pending[p.id] = nil   // `unsaved` keeps the edit, for the next try
            failedSaves.insert(p.id)
            saveState = .failed(error.localizedDescription)
        }
    }

    /// Stays `.failed` while anything that failed is still not written.
    private func updateSaveState() {
        guard failedSaves.isEmpty, !foldersFailed, !soundsFailed else { return }
        saveState = unsaved.isEmpty ? .saved : .saving
    }

    /// Try Again: writes everything that isn't on disk yet.
    func retryFailedSaves() {
        if foldersFailed { saveFolders() }
        if soundsFailed { saveSounds() }
        flushPendingSaves()
    }

    /// Writes every debounced edit immediately, bypassing the 800 ms wait, and tries again those
    /// that failed. Called when the app is about to quit, so an edit made just before Cmd-Q is
    /// never lost.
    func flushPendingSaves() {
        pending.values.forEach { $0.cancel() }
        for p in Array(unsaved.values) { writeNow(p) }
    }
}
