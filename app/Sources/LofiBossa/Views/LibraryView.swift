import SwiftUI

enum SidebarSelection: Hashable {
    case allProjects
    /// The endless Radio (`RadioView`).
    case radio
    case recentlyDeleted
    case project(Project.ID)
}

/// The system sidebar: All Projects (with its count), Radio (with its glyph, moving while it
/// plays), Recently Deleted, then the six most recent songs. New Project sits at the bottom.
struct SidebarView: View {
    @Environment(ProjectStore.self) private var store
    @Environment(AppSession.self) private var session
    @Binding var selection: SidebarSelection

    var body: some View {
        List(selection: listSelection) {
            Section {
                SidebarBrand()
                    .listRowSeparator(.hidden)
                    .selectionDisabled()
            }
            Section {
                Label("All Projects", systemImage: "square.grid.2x2")
                    .badge(store.active.count)
                    .tag(SidebarSelection.allProjects)
                    .accessibilityIdentifier("sidebar-library")
                RadioSidebarLabel()
                    .tag(SidebarSelection.radio)
                Label("Recently Deleted", systemImage: "trash")
                    .badge(store.trashed.count)
                    .tag(SidebarSelection.recentlyDeleted)
                    .accessibilityIdentifier("sidebar-trash")
            }
            if !store.recent.isEmpty {
                Section("Recent") {
                    ForEach(store.recent) { project in
                        SidebarSongRow(project: project)
                            .tag(SidebarSelection.project(project.id))
                            .help(ProjectCard.meta(for: project))
                    }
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
                SidebarAboutButton()
            }
            .padding(.horizontal, SaudadeSpace.s8)
            .padding(.vertical, SaudadeSpace.s8)
        }
        .navigationSplitViewColumnWidth(min: 190, ideal: SaudadeSize.sidebar, max: 280)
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

    private var projects: [Project] {
        let base = isTrash ? store.trashed : store.active
        let filtered = query.isEmpty ? base : base.filter { $0.name.localizedCaseInsensitiveContains(query) }
        switch sort {
        case .lastEdited: return filtered.sorted { $0.modifiedAt > $1.modifiedAt }
        case .name: return filtered.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .created: return filtered.sorted { $0.createdAt > $1.createdAt }
        }
    }

    private var title: LocalizedStringKey { isTrash ? "Recently Deleted" : "All Projects" }

    var body: some View {
        Group {
            if !isTrash && store.active.isEmpty {
                FirstLaunchView()
            } else {
                grid
            }
        }
        .background {
            Color.canvas
            // Behind the songs, in the empty space below them (first launch draws its own).
            if !isTrash && !store.active.isEmpty { LibraryCharacters() }
        }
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
                header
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
        .accessibilityIdentifier(isTrash ? "library-trash" : "library-grid")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
            if !isTrash {
                LibraryBrandHeader()
                    .padding(.bottom, SaudadeSpace.s8)
            }
            Text(title)
                .saudadeFont(isTrash ? .displayL : .headline)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
                .help(isTrash ? "Deleted songs stay here for 30 days." : "Saved automatically on this device.")
            Text(countLine)
                .saudadeFont(.meta)
                .foregroundStyle(Color.ink3)
        }
    }

    private var countLine: String {
        let n = (isTrash ? store.trashed : store.active).count
        return n == 1 ? L("1 song") : L("\(n) songs")
    }

    @ViewBuilder private var emptyState: some View {
        if !query.isEmpty {
            EmptyStateView(title: Text("Nothing called “\(query)”"),
                           message: Text("Check the spelling, or search for a style."),
                           glyph: .system("magnifyingglass"))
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

/// The band carries the title on the Library page, so the Mac toolbar doesn't repeat it.
private struct HiddenToolbarTitle: ViewModifier {
    func body(content: Content) -> some View {
        #if os(macOS)
        if #available(macOS 15.0, *) {
            content.toolbar(removing: .title)
        } else {
            content
        }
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
        .background { Color.canvas; LibraryCharacters() }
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
    let project: Project

    var body: some View {
        HStack(spacing: SaudadeSpace.s8) {
            ProjectSleeve(project: project)
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 0) {
                Text(project.name).lineLimit(1)
                Text(project.style.shortTitle).saudadeFont(.meta).foregroundStyle(Color.ink3).lineLimit(1)
            }
        }
    }
}
