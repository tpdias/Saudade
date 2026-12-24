import SwiftUI

/// "Move to ▸": the folders, drawn as their paths, and "No Folder".
struct MoveToFolderMenu: View {
    @Environment(ProjectStore.self) private var store
    @Environment(AppSession.self) private var session
    let project: Project
    /// Where the menu can also make a folder for the song (iPhone): asks for its name.
    var onNewFolder: (() -> Void)? = nil

    var body: some View {
        Menu("Move to") {
            if let onNewFolder {
                Button("New Folder…", action: onNewFolder)
                Divider()
            }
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
    /// A new folder in `parent`; `song` goes into it (Move to ▸ New Folder…).
    case new(parent: Folder.ID?, song: Project.ID? = nil)
    case rename(Folder)
    var id: String {
        switch self {
        case .new(let parent, let song): "new-\(parent?.uuidString ?? "top")-\(song?.uuidString ?? "")"
        case .rename(let f): "rename-\(f.id)"
        }
    }

    /// Does what was asked with the name typed. Returns the folder it made, if it made one.
    @MainActor @discardableResult
    func commit(name: String, in session: AppSession) -> Folder? {
        switch self {
        case .new(let parent, let song):
            let folder = session.store.createFolder(name: name, in: parent)
            if let song { session.move(song, to: folder.id) }
            return folder
        case .rename(let folder):
            session.store.renameFolder(folder.id, to: name)
            return nil
        }
    }
}

/// The folder name alert, on every layout. `name` is what the field starts with.
private struct FolderPromptAlert: ViewModifier {
    @Binding var prompt: FolderPrompt?
    @Binding var name: String
    var onCreated: (FolderPrompt, Folder) -> Void
    @Environment(AppSession.self) private var session

    private var isRename: Bool { if case .rename = prompt { true } else { false } }
    private var title: LocalizedStringKey { isRename ? "Rename Folder" : "New Folder" }
    private var button: LocalizedStringKey { isRename ? "Rename" : "Create" }

    func body(content: Content) -> some View {
        content.alert(title, isPresented: Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } })) {
            TextField("Name", text: $name)
                .accessibilityIdentifier("folder-name-field")
            Button("Cancel", role: .cancel) {}
            Button(button) {
                if let prompt, let folder = prompt.commit(name: name, in: session) { onCreated(prompt, folder) }
                prompt = nil
            }
            .keyboardShortcut(.defaultAction)
        }
    }
}

extension View {
    func folderPrompt(_ prompt: Binding<FolderPrompt?>, name: Binding<String>,
                      onCreated: @escaping (FolderPrompt, Folder) -> Void = { _, _ in }) -> some View {
        modifier(FolderPromptAlert(prompt: prompt, name: name, onCreated: onCreated))
    }
}

/// What a folder's own menu offers, on every layout.
struct FolderMenuItems: View {
    let folder: Folder
    /// Asks for a name; the text is what the field starts with.
    let onPrompt: (FolderPrompt, String) -> Void
    let onDelete: () -> Void
    @Environment(ProjectStore.self) private var store

    var body: some View {
        Button("New Folder Inside") { onPrompt(.new(parent: folder.id), "") }
        Button("Rename…") { onPrompt(.rename(folder), folder.name) }
        if folder.parentID != nil { Button("Move to Top Level") { store.moveFolder(folder.id, to: nil) } }
        Divider()
        Button("Delete Folder", role: .destructive, action: onDelete)
    }
}

extension ProjectStore {
    /// Under "Delete Folder?": where what is in it goes.
    func deletionMessage(for folder: Folder) -> String {
        if let parent = self.folder(folder.parentID) {
            return L("Nothing in it is deleted. Its songs and folders move up to “\(parent.name)”.")
        }
        return L("Nothing in it is deleted. Its songs and folders move up to the top of the library.")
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
