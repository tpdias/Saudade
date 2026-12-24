import SwiftUI

/// "Move to ▸": the folders, drawn as their paths, and "No Folder".
struct MoveToFolderMenu: View {
    @Environment(ProjectStore.self) private var store
    @Environment(AppSession.self) private var session
    let project: Project

    var body: some View {
        Menu("Move to") {
            Button("No Folder") { session.move(project.id, to: nil) }
                .disabled(store.folder(project.folderID) == nil)
            if !store.folders.isEmpty { Divider() }
            ForEach(Self.flat(store)) { entry in
                Button(entry.title) { session.move(project.id, to: entry.folder.id) }
                    .disabled(entry.folder.id == project.folderID)
            }
        }
    }

    struct Entry: Identifiable {
        let folder: Folder
        let title: String
        var id: Folder.ID { folder.id }
    }

    /// Every folder in tree order, titled with its path ("Work ▸ Rain").
    @MainActor static func flat(_ store: ProjectStore, parent: Folder.ID? = nil, prefix: String = "") -> [Entry] {
        store.folders(in: parent).flatMap { f -> [Entry] in
            let title = prefix + f.name
            return [Entry(folder: f, title: title)] + flat(store, parent: f.id, prefix: title + " ▸ ")
        }
    }
}

/// What the folder name alert is for.
enum FolderPrompt: Identifiable {
    case new(parent: Folder.ID?)
    case rename(Folder)
    var id: String {
        switch self {
        case .new(let parent): "new-\(parent?.uuidString ?? "top")"
        case .rename(let f): "rename-\(f.id)"
        }
    }
}

/// What can be dragged onto a folder or the library row.
enum SidebarDrag {
    static func song(_ id: Project.ID) -> String { "song:\(id.uuidString)" }
    static func folder(_ id: Folder.ID) -> String { "folder:\(id.uuidString)" }

    /// Drops the dragged item on a folder (nil: the top of the library).
    @MainActor static func drop(_ items: [String], on folder: Folder.ID?, in session: AppSession) -> Bool {
        var moved = false
        for item in items {
            if item.hasPrefix("song:"), let id = UUID(uuidString: String(item.dropFirst(5))) {
                session.move(id, to: folder); moved = true
            } else if item.hasPrefix("folder:"), let id = UUID(uuidString: String(item.dropFirst(7))) {
                session.store.moveFolder(id, to: folder); moved = true
            }
        }
        return moved
    }
}
