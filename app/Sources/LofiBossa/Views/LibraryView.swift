import SwiftUI

enum SidebarSelection: Hashable {
    case allProjects
    /// The endless Radio (`RadioView`).
    case radio
    case recentlyDeleted
    /// A folder's songs.
    case folder(Folder.ID)
    case project(Project.ID)
}

/// The system sidebar: All Projects (with its count), Radio (with its glyph, moving while it
/// plays), Recently Deleted, then the six most recent songs. New Project sits at the bottom.
struct SidebarView: View {
    @Environment(ProjectStore.self) private var store
    @Environment(AppSession.self) private var session
    @Binding var selection: SidebarSelection
    /// Folders folded shut in the sidebar (they start open).
    @State private var collapsed: Set<Folder.ID> = []
    @State private var prompt: FolderPrompt?
    @State private var folderName = ""

    /// One row of the folder tree.
    private enum Row: Identifiable {
        case folder(Folder, depth: Int)
        case song(Project, depth: Int)
        var id: String {
            switch self { case .folder(let f, _): "f-\(f.id)"; case .song(let p, _): "s-\(p.id)" }
        }
    }

    /// The tree, folders first at each level, skipping what a shut folder holds.
    private func rows(in parent: Folder.ID? = nil, depth: Int = 0) -> [Row] {
        var result: [Row] = []
        for f in store.folders(in: parent) {
            result.append(.folder(f, depth: depth))
            if !collapsed.contains(f.id) {
                result += rows(in: f.id, depth: depth + 1)
                result += store.songs(in: f.id).map { .song($0, depth: depth + 1) }
            }
        }
        return result
    }

    /// Recent songs that are not in a folder.
    private var recentLoose: [Project] { Array(store.songs(in: nil).prefix(6)) }

    var body: some View {
        List(selection: listSelection) {
            Section {
                SidebarBrand()
                    .listRowSeparator(.hidden)
                    .selectionDisabled()
                    #if os(macOS)
                    .background(SidebarSystemHighlightOff())
                    #endif
            }
            // The icons are the brand purple, not the Mac's own accent colour (System Settings),
            // which may be any colour. Set per section: a tint on the List itself is ignored.
            Section {
                Label("All Projects", systemImage: "square.grid.2x2")
                    .badge(store.active.count)
                    .sidebarRow(SidebarSelection.allProjects, selection: selection)
                    .accessibilityIdentifier("sidebar-library")
                    .dropDestination(for: String.self) { items, _ in SidebarDrag.drop(items, on: nil, in: store) }
                RadioSidebarLabel()
                    .sidebarRow(SidebarSelection.radio, selection: selection)
                Label("Recently Deleted", systemImage: "trash")
                    .badge(store.trashed.count)
                    .sidebarRow(SidebarSelection.recentlyDeleted, selection: selection)
                    .accessibilityIdentifier("sidebar-trash")
            }
            .listItemTint(.fixed(Color.lofiAccent))
            if !store.folders.isEmpty {
                Section("Folders") {
                    ForEach(rows()) { row in rowView(row) }.listItemTint(.fixed(Color.lofiAccent))
                }
            }
            if !recentLoose.isEmpty {
                Section("Recent") {
                    ForEach(recentLoose) { project in songRow(project, depth: 0) }.listItemTint(.fixed(Color.lofiAccent))
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                Button {
                    session.newProject()
                } label: {
                    Label("New Project", systemImage: "plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.saudadePlain)
                .accessibilityIdentifier("sidebar-new-project")
                .onboardingTarget(.newSong)
                Button {
                    folderName = ""
                    prompt = .new(parent: currentFolderID)
                } label: {
                    Label("New Folder", systemImage: "folder.badge.plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.saudadePlain)
                .accessibilityIdentifier("sidebar-new-folder")
                SidebarAboutButton()
            }
            .padding(.horizontal, SaudadeSpace.s8)
            .padding(.vertical, SaudadeSpace.s8)
            #if os(iOS)
            // iPad: the list scrolls under these; without a floor its rows show through them.
            .background {
                Color.sidebar.ignoresSafeArea(edges: .bottom)
                    .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline) }
            }
            #endif
        }
        .navigationSplitViewColumnWidth(min: 190, ideal: SaudadeSize.sidebar, max: 280)
        .alert(promptTitle, isPresented: Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } })) {
            TextField("Name", text: $folderName)
                .accessibilityIdentifier("folder-name-field")
            Button("Cancel", role: .cancel) {}
            Button(promptButton) { commitPrompt() }
                .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: Rows

    @ViewBuilder private func rowView(_ row: Row) -> some View {
        switch row {
        case .folder(let folder, let depth): folderRow(folder, depth: depth)
        case .song(let project, let depth): songRow(project, depth: depth)
        }
    }

    private func folderRow(_ folder: Folder, depth: Int) -> some View {
        let isOpen = !collapsed.contains(folder.id)
        return HStack(spacing: SaudadeSpace.s4) {
            Button {
                if isOpen { collapsed.insert(folder.id) } else { collapsed.remove(folder.id) }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .frame(width: 12, height: 16)
                    .foregroundStyle(Color.ink3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isOpen ? "Collapse \(folder.name)" : "Expand \(folder.name)")
            Label(folder.name, systemImage: isOpen ? "folder.fill" : "folder")
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.leading, CGFloat(depth) * 14)
        .sidebarRow(SidebarSelection.folder(folder.id), selection: selection)
        .draggable(SidebarDrag.folder(folder.id))
        .dropDestination(for: String.self) { items, _ in SidebarDrag.drop(items, on: folder.id, in: store) }
        .contextMenu {
            Button("New Folder Inside") { folderName = ""; prompt = .new(parent: folder.id) }
            Button("Rename…") { folderName = folder.name; prompt = .rename(folder) }
            if folder.parentID != nil { Button("Move to Top Level") { store.moveFolder(folder.id, to: nil) } }
            Divider()
            Button("Delete Folder", role: .destructive) { deleteFolder(folder) }
        }
        .accessibilityIdentifier("sidebar-folder")
    }

    private func songRow(_ project: Project, depth: Int) -> some View {
        SidebarSongRow(project: project)
            .padding(.leading, depth == 0 ? 0 : CGFloat(depth) * 14 + 16)
            .sidebarRow(SidebarSelection.project(project.id), selection: selection)
            .help(ProjectCard.meta(for: project))
            .draggable(SidebarDrag.song(project.id))
            .contextMenu {
                MoveToFolderMenu(project: project)
                if store.folder(project.folderID) != nil {
                    Button("Remove from Folder") { store.move(project.id, to: nil) }
                }
            }
    }

    // MARK: Folder names

    /// New folders go inside the folder being looked at.
    private var currentFolderID: Folder.ID? {
        if case .folder(let id) = selection { return id }
        return nil
    }

    private var promptTitle: LocalizedStringKey {
        if case .rename = prompt { return "Rename Folder" }
        return "New Folder"
    }

    private var promptButton: LocalizedStringKey {
        if case .rename = prompt { return "Rename" }
        return "Create"
    }

    private func commitPrompt() {
        switch prompt {
        case .new(let parent):
            let folder = store.createFolder(name: folderName, in: parent)
            if let parent { collapsed.remove(parent) }
            selection = .folder(folder.id)
        case .rename(let folder):
            store.renameFolder(folder.id, to: folderName)
        case nil: break
        }
        prompt = nil
    }

    /// The songs and folders in it move up a level; the folder goes.
    private func deleteFolder(_ folder: Folder) {
        if case .folder(let id) = selection, id == folder.id { selection = .allProjects }
        store.deleteFolder(folder.id)
    }

    /// iOS lists only take an optional selection; the Mac keeps its non-optional one.
    #if os(macOS)
    private var listSelection: Binding<SidebarSelection> { $selection }
    #else
    private var listSelection: Binding<SidebarSelection?> {
        Binding(get: { selection }, set: { if let value = $0 { selection = value } })
    }
    #endif
}

/// The Library (Mac and iPad): a `display-l` title, then the ProjectCards in an adaptive grid,
/// with search and sort in the toolbar. The same view lists Recently Deleted.
struct LibraryGridView: View {
    @Environment(ProjectStore.self) private var store
    @Environment(AppSession.self) private var session
    let isTrash: Bool
    /// Only this folder's songs (nil: every song).
    var folderID: Folder.ID? = nil
    /// Unused: the generator's state is quiet in the Library. Kept for the existing call sites.
    var status: GeneratorStatus = .starting
    var onOpen: (Project) -> Void

    enum Sort: String, CaseIterable, Identifiable {
        case lastEdited = "Last Edited", name = "Name", created = "Created"
        var id: String { rawValue }
    }

    @AppStorage("library.sort") private var sort: Sort = .lastEdited
    @State private var query = ""
    @State private var renaming: Project?
    @State private var draftName = ""
    @State private var pendingPermanentDelete: Project?
    @State private var toast: Toast?
    @State private var styleFilter: LibraryStyleFilter = .all
    /// A mood picked in Start a Song: the New Project flow opens with it.
    @State private var mood: ScenePreset?

    /// All Projects (not a folder, not Recently Deleted): the home, with the continue band,
    /// Start a Song and the folders above the grid.
    private var isHome: Bool { !isTrash && folderID == nil }

    /// The song the continue band offers: the one edited last.
    private var lastSong: Project? { store.active.max { $0.modifiedAt < $1.modifiedAt } }

    private var projects: [Project] {
        let base = isTrash ? store.trashed : (folderID == nil ? store.active : store.songs(in: folderID))
        let styled = isTrash ? base : base.filter(styleFilter.includes)
        let filtered = query.isEmpty ? styled : styled.filter { $0.name.localizedCaseInsensitiveContains(query) }
        switch sort {
        case .lastEdited: return filtered.sorted { $0.modifiedAt > $1.modifiedAt }
        case .name: return filtered.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .created: return filtered.sorted { $0.createdAt > $1.createdAt }
        }
    }

    private var folder: Folder? { store.folder(folderID) }
    private var title: LocalizedStringKey { isTrash ? "Recently Deleted" : "All Projects" }

    var body: some View {
        Group {
            if !isTrash && folderID == nil && store.active.isEmpty {
                FirstLaunchView()
            } else {
                grid
            }
        }
        .background {
            Color.canvas
            // In a folder the DJ sits behind the songs; on the home he is on the continue band.
            if !isTrash && folderID != nil { LibraryCharacters() }
        }
        .sheet(item: $mood) { mood in
            NewProjectFlow(mood: mood, onCancel: { self.mood = nil })
                .environment(session)
                .environment(store)
                #if os(iOS)
                .presentationSizing(.page)
                #endif
        }
        .onChange(of: session.selection) { _, _ in mood = nil }
        .navigationTitle(title)
        .modifier(HiddenToolbarTitle())
        .searchable(text: $query, placement: .toolbar, prompt: "Search")
        .toolbar { toolbar }
        .toast($toast)
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $draftName)
                .accessibilityIdentifier("library-rename-field")
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                if let p = renaming, !name.isEmpty { store.rename(p, to: name) }
            }
            .keyboardShortcut(.defaultAction)
        }
        .alert("Delete Now?", isPresented: Binding(get: { pendingPermanentDelete != nil },
                                                   set: { if !$0 { pendingPermanentDelete = nil } })) {
            Button("Cancel", role: .cancel) {}
            Button("Delete Now", role: .destructive) {
                if let p = pendingPermanentDelete { store.permanentlyDelete(p) }
            }
        } message: {
            Text("“\(pendingPermanentDelete?.name ?? "")” and all its takes will be deleted. This can't be undone.")
        }
    }

    // MARK: Grid

    private var grid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SaudadeSpace.s24) {
                if isHome {
                    if query.isEmpty {
                        if let lastSong { LibraryContinueBand(project: lastSong) }
                        Group {
                            if SaudadePlatform.current.isTouch {
                                // iPad: the clay covers big, in a carousel, sized for a finger.
                                LibraryStartCarousel(showsRadio: true, inset: SaudadeSpace.contentInset) { mood = $0 }
                            } else {
                                LibraryStartRow { mood = $0 }
                            }
                        }
                        .padding(.top, SaudadeSpace.s4)
                        LibraryFolderGrid(parent: nil)
                            .padding(.top, SaudadeSpace.s4)
                    }
                } else if !isTrash && query.isEmpty {
                    header
                    LibraryFolderGrid(parent: folderID)
                }
                if isHome { header.padding(.top, query.isEmpty ? SaudadeSpace.s4 : 0) } else if isTrash { header }
                if projects.isEmpty {
                    emptyState
                        .frame(minHeight: 360)
                } else {
                    LazyVGrid(columns: ProjectCard.columns, alignment: .leading, spacing: ProjectCard.rowSpacing) {
                        ForEach(projects) { project in
                            card(project)
                        }
                    }
                }
            }
            .padding(SaudadeSpace.contentInset)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .modifier(HardTopScrollEdge())
        .accessibilityIdentifier(isTrash ? "library-trash" : "library-grid")
    }

    @ViewBuilder private var header: some View {
        if isHome {
            // One row; at a large text size, the filter goes under the title instead of
            // breaking "All Projects" up a few letters a line.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: SaudadeSpace.s12) {
                    homeTitle
                    Spacer(minLength: SaudadeSpace.s12)
                    styleFilterPicker
                }
                VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                    homeTitle
                    styleFilterPicker
                }
            }
        } else {
            VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                Group {
                    if let folder { Text(verbatim: folder.name) } else { Text(title) }
                }
                    .saudadeFont(.displayL)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                    .help(isTrash ? "Deleted songs stay here for 30 days." : "Saved automatically on this device.")
                Text(countLine)
                    .saudadeFont(.meta)
                    .foregroundStyle(Color.ink3)
            }
        }
    }

    private var homeTitle: some View {
        HStack(alignment: .firstTextBaseline, spacing: SaudadeSpace.s8) {
            Text(title)
                .saudadeFont(.displayM)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
                .help("Saved automatically on this device.")
            Text(countLine)
                .saudadeFont(.meta)
                .foregroundStyle(Color.ink3)
        }
    }

    private var styleFilterPicker: some View {
        Picker("Style", selection: $styleFilter) {
            ForEach(LibraryStyleFilter.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .accessibilityIdentifier("library-style-filter")
    }

    private var countLine: String {
        let n = isTrash ? store.trashed.count : projects.count
        return n == 1 ? L("1 song") : L("\(n) songs")
    }

    @ViewBuilder private var emptyState: some View {
        if !query.isEmpty {
            EmptyStateView(title: Text("Nothing called “\(query)”"),
                           message: Text("Check the spelling, or search for a style."),
                           glyph: .system("magnifyingglass"))
        } else if styleFilter != .all && !isTrash {
            EmptyStateView(title: styleFilter == .lofi ? "No Lo-Fi songs here" : "No Bossa songs here",
                           message: "Show all styles, or start one from a mood.",
                           glyph: .system("line.3.horizontal.decrease"))
        } else if folderID != nil {
            EmptyStateView(title: "This folder is empty",
                           message: "Drag songs here from the sidebar, or use Move to on a song.",
                           glyph: .system("folder"))
        } else {
            EmptyStateView(title: "Nothing deleted",
                           message: "Songs you delete stay here for 30 days, then they're gone.",
                           glyph: .system("trash"))
        }
    }

    private func card(_ project: Project) -> some View {
        ProjectCard(project: project, trashDaysLeft: isTrash ? project.trashDaysLeft : nil) {
            if isTrash { recover(project) } else { onOpen(project) }
        }
        .contextMenu { menu(for: project) }
        .modifier(CardExtrasIfLive(isTrash: isTrash, project: project))
        .accessibilityHint(isTrash ? "Recovers the song" : "Opens the song")
        .modifier(CardActions(isTrash: isTrash, project: project,
                              onRename: { beginRename(project) },
                              onDuplicate: { store.duplicate(project) },
                              onDelete: { delete(project) },
                              onRecover: { recover(project) },
                              onDeleteNow: { pendingPermanentDelete = project }))
        .accessibilityIdentifier("project-card")
    }

    @ViewBuilder private func menu(for project: Project) -> some View {
        if isTrash {
            Button("Recover") { recover(project) }
            Divider()
            Button("Delete Now", role: .destructive) { pendingPermanentDelete = project }
        } else {
            Button("Open") { onOpen(project) }
            Button("Rename…") { beginRename(project) }
            MoveToFolderMenu(project: project)
            Button("Duplicate") { store.duplicate(project) }
            Divider()
            Button("Export…") { onOpen(project) }
            Button("Copy Seed") { copySeed(of: project) }
            Divider()
            Button("Delete", role: .destructive) { delete(project) }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if !isTrash {
                Menu {
                    Picker("Sort By", selection: $sort) {
                        ForEach(Sort.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
                .help("Sort")
                .accessibilityIdentifier("library-sort")
                Button {
                    session.newProject()
                } label: {
                    Label("New Project", systemImage: "plus")
                }
                .help("New Project")
                .accessibilityIdentifier("library-new-project")
            }
        }
    }

    // MARK: Actions

    private func beginRename(_ project: Project) {
        draftName = project.name
        renaming = project
    }

    private func delete(_ project: Project) {
        store.moveToTrash(project)
        toast = Toast(L("Moved to Recently Deleted"),
                      action: .init("Undo", identifier: "toast-undo") { [store] in
                          if let p = store.trashed.first(where: { $0.id == project.id }) { store.restoreFromTrash(p) }
                      })
    }

    private func recover(_ project: Project) {
        store.restoreFromTrash(project)
        toast = Toast(L("Recovered “\(project.name)”"))
    }

    private func copySeed(of project: Project) {
        guard let seed = project.current?.snapshot.seed else { return }
        Pasteboard.copy(String(seed))
        toast = Toast(L("Seed copied"))
    }
}

/// The style tag and hover play disc, on live songs only.
private struct CardExtrasIfLive: ViewModifier {
    let isTrash: Bool
    let project: Project
    func body(content: Content) -> some View {
        if isTrash { content } else { content.modifier(ProjectCardExtras(project: project)) }
    }
}

/// VoiceOver actions on a card, matching its context menu.
private struct CardActions: ViewModifier {
    let isTrash: Bool
    let project: Project
    let onRename: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void
    let onRecover: () -> Void
    let onDeleteNow: () -> Void

    func body(content: Content) -> some View {
        if isTrash {
            content
                .accessibilityAction(named: "Recover", onRecover)
                .accessibilityAction(named: "Delete Now", onDeleteNow)
        } else {
            content
                .accessibilityAction(named: "Rename", onRename)
                .accessibilityAction(named: "Duplicate", onDuplicate)
                .accessibilityAction(named: "Delete", onDelete)
        }
    }
}

/// On the Mac the grid ends sharply under an opaque toolbar: with the soft (glass) edge, the
/// Continue band and the DJ showed through the search field and buttons as they scrolled up.
private struct HardTopScrollEdge: ViewModifier {
    func body(content: Content) -> some View {
        #if os(macOS)
        content.scrollEdgeEffectStyle(.hard, for: .top)
        #else
        content
        #endif
    }
}

/// The band carries the title on the Library page, so the Mac toolbar doesn't repeat it.
private struct HiddenToolbarTitle: ViewModifier {
    func body(content: Content) -> some View {
        #if os(macOS)
        content.toolbar(removing: .title)
        #else
        content.toolbarTitleDisplayMode(.inline).navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - First launch

/// An empty Library: the record, "No songs yet", one sentence, Generate a Song and Start Radio,
/// then the moods. A mood opens the New Project flow on its song step with the mood filled in.
struct FirstLaunchView: View {
    /// The arguments are unused; kept for the existing call sites (the Duo library).
    init(status: GeneratorStatus = .starting, onCreated: @escaping (Project) -> Void = { _ in }) {}

    @Environment(AppSession.self) private var session
    @State private var mood: ScenePreset?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SaudadeSpace.s28) {
                LibraryBrandHeader()
                    .padding(.horizontal, SaudadeSpace.contentInset)
                EmptyStateView(
                    title: "No songs yet",
                    message: "Pick a mood and Saudade writes piano, guitar, bass and drums for you. Or just listen to the Radio.",
                    action: .init("Generate a Song", identifier: "first-launch-new") { session.newProject() },
                    secondaryAction: .init("Start Radio", glyph: .radio, identifier: "first-launch-radio") {
                        session.openRadio()
                    })
                .frame(minHeight: 360)
                VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
                    Text("Start from a mood")
                        .saudadeFont(.headline)
                        .foregroundStyle(Color.ink)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, SaudadeSpace.contentInset)
                    MoodStrip { mood = $0 }
                }
            }
            .padding(.vertical, SaudadeSpace.contentInset)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.canvas)   // no DJ here: he lives on the home's continue band now
        .sheet(item: $mood) { mood in
            NewProjectFlow(mood: mood, onCancel: { self.mood = nil })
                .environment(session)
                .environment(session.store)
                #if os(iOS)
                .presentationSizing(.page)
                #endif
        }
        .onChange(of: session.selection) { _, _ in mood = nil }
        .accessibilityIdentifier("first-launch")
    }
}

/// The five moods as MoodCards in a horizontal strip that snaps to cards.
struct MoodStrip: View {
    var selected: ScenePreset? = nil
    /// The tutorial: only this mood can be picked; the others are dimmed.
    var only: ScenePreset? = nil
    let onSelect: (ScenePreset) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: SaudadeSpace.s12) {
                ForEach(ScenePreset.all) { mood in
                    let allowed = only == nil || only == mood
                    MoodCard(mood: mood, isSelected: mood == selected) { onSelect(mood) }
                        .disabled(!allowed)
                        .opacity(allowed ? 1 : 0.35)
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, SaudadeSpace.contentInset)
            .padding(.vertical, SaudadeSpace.s8)   // room for the focus ring and hover shadow
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollClipDisabled()
    }
}

/// A recent song in the sidebar: its picture, name and style, so it is easy to find.
private struct SidebarSongRow: View {
    @Environment(AppSession.self) private var session
    let project: Project

    var body: some View {
        HStack(spacing: SaudadeSpace.s8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(project.name).lineLimit(1)
                Text(project.style.shortTitle).saudadeFont(.meta).foregroundStyle(Color.ink3).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let model = session.liveModel(for: project.id) { SidebarWriteBadge(model: model) }
        }
    }
}

/// "Writing" (a little wave) or "#2" (in line) on a sidebar song.
private struct SidebarWriteBadge: View {
    let model: ProjectViewModel
    @Environment(\.saudadeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if model.isQueued {
            Text(model.queuePosition.map { "#\($0)" } ?? "…")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(Color.ink3.opacity(0.25)))
                .help("Waiting in line")
                .accessibilityLabel("Waiting in line")
        } else if model.isGenerating {
            TimelineView(.animation(paused: reduceMotion)) { tl in
                let t = reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate
                HStack(spacing: 2) {
                    ForEach(0..<4, id: \.self) { i in
                        Capsule().fill(style.glow)
                            .frame(width: 2.5, height: 4 + 9 * (0.5 + 0.5 * sin(t * 5 - Double(i) * 0.9)))
                    }
                }
                .frame(height: 14)
            }
            .help("Being written")
            .accessibilityLabel("Being written")
        }
    }
}

// MARK: - The selected row

extension View {
    /// A sidebar row: its tag, and on the Mac the brand's selected look. The Mac draws a List's
    /// selection in the system accent colour (System Settings), whatever the app sets, so the
    /// sidebar turns that off (`SidebarSystemHighlightOff`) and draws its own.
    func sidebarRow(_ tag: SidebarSelection, selection: SidebarSelection) -> some View {
        modifier(SidebarRowLook(tag: tag, isSelected: tag == selection))
    }
}

private struct SidebarRowLook: ViewModifier {
    let tag: SidebarSelection
    let isSelected: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .tag(tag)
            .listRowBackground(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.lofiAccent.opacity(isSelected ? (contrast == .increased ? 0.4 : 0.24) : 0))
                    .padding(.horizontal, 10)
            )
        #else
        content.tag(tag)
        #endif
    }
}

#if os(macOS)
/// Finds the sidebar's table and stops it drawing its selection (in the system accent colour);
/// `SidebarRowLook` draws the selected row instead. Selection, the keyboard and VoiceOver are
/// unchanged.
private struct SidebarSystemHighlightOff: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { Self.apply(from: view) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { Self.apply(from: view) }
    }

    private static func apply(from view: NSView) {
        var next = view.superview
        while let current = next {
            if let table = current as? NSTableView {
                if table.selectionHighlightStyle != .none { table.selectionHighlightStyle = .none }
                return
            }
            next = current.superview
        }
    }
}
#endif
