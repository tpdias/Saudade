import SwiftUI

#if os(iOS)
/// The iPhone library on Saudade: the title in `display-l`, the Radio card, then a two-column
/// grid of ProjectCards (gap 12). Search sits in the toolbar; the leading menu sorts and switches
/// to Recently Deleted; + makes a new project. Long press a card for Rename, Duplicate, Export…,
/// Copy Seed and Delete (Recover / Delete Now in Recently Deleted). With no projects yet the
/// first launch takes its place.
struct PhoneLibraryView: View {
    @Environment(ProjectStore.self) private var store
    @Environment(AppSession.self) private var session
    @Binding var exportOnOpen: Bool

    @State private var sort: LibraryGridView.Sort = .lastEdited
    @State private var showTrash = false
    @State private var query = ""
    @State private var renaming: Project?
    @State private var draftName = ""
    @State private var pendingPermanentDelete: Project?

    private var projects: [Project] {
        let base = showTrash ? store.trashed : store.active
        let filtered = query.isEmpty ? base : base.filter { $0.name.localizedCaseInsensitiveContains(query) }
        switch sort {
        case .lastEdited: return filtered.sorted { $0.modifiedAt > $1.modifiedAt }
        case .name: return filtered.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .created: return filtered.sorted { $0.createdAt > $1.createdAt }
        }
    }

    private var title: String { showTrash ? L("Recently Deleted") : L("Library") }

    var body: some View {
        Group {
            if store.active.isEmpty && !showTrash {
                PhoneFirstLaunchView()
                    .toolbar(.hidden, for: .navigationBar)
            } else {
                grid
                    .navigationTitle(title)
                    .navigationBarTitleDisplayMode(.inline)
                    .searchable(text: $query, prompt: Text("Search"))
                    .toolbar { toolbar }
            }
        }
        .background(Color.canvas)
        .saudadeStyle(SaudadeStyle.lofi)
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $draftName)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { if let p = renaming { store.rename(p, to: draftName) } }
        }
        .alert("Delete Now?", isPresented: Binding(get: { pendingPermanentDelete != nil },
                                                    set: { if !$0 { pendingPermanentDelete = nil } })) {
            Button("Cancel", role: .cancel) {}
            Button("Delete Now", role: .destructive) {
                if let p = pendingPermanentDelete { store.permanentlyDelete(p) }
            }
        } message: {
            Text("“\(pendingPermanentDelete?.name ?? "")” and all its versions will be deleted. This can't be undone.")
        }
    }

    private var grid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SaudadeSpace.s16) {
                Text(title).saudadeFont(.displayL).foregroundStyle(.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, SaudadeSpace.s8)
                if !showTrash && query.isEmpty {
                    PhoneRadioCard()
                }
                if projects.isEmpty {
                    emptyState
                } else {
                    LazyVGrid(columns: ProjectCard.columns, spacing: ProjectCard.rowSpacing) {
                        ForEach(projects) { project in
                            ProjectCard(project: project, trashDaysLeft: showTrash ? project.trashDaysLeft : nil) {
                                if showTrash { store.restoreFromTrash(project) } else { session.open(project) }
                            }
                            .contextMenu { menu(for: project) }
                            .accessibilityHint(showTrash ? "Recovers the song" : "Opens the song")
                            .accessibilityIdentifier("library-card")
                        }
                    }
                }
            }
            .padding(.horizontal, SaudadeSpace.s16)
            .padding(.bottom, SaudadeSpace.s28)
        }
        .background { Color.canvas; if !showTrash { LibraryCharacters(compact: true) } }
        .safeAreaInset(edge: .bottom, spacing: 0) { LibraryFooter() }
    }

    @ViewBuilder private var emptyState: some View {
        if showTrash {
            EmptyStateView(title: "Nothing deleted",
                           message: "Songs you delete stay here for 30 days, then they're gone.",
                           glyph: .system("trash"))
        } else {
            EmptyStateView(title: Text("Nothing called “\(query)”"),
                           message: Text("Check the spelling, or search for a style."),
                           glyph: .system("magnifyingglass"))
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) { Text(verbatim: "").accessibilityHidden(true) }
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Picker("Sort By", selection: $sort) {
                    ForEach(LibraryGridView.Sort.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }
                Divider()
                Toggle(isOn: $showTrash) { Label("Recently Deleted", systemImage: "trash") }
                    .accessibilityIdentifier("recently-deleted")
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
            }
            .accessibilityLabel("Sort and Filter")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button { showTrash = false; session.newProject() } label: { Image(systemName: "plus") }
                .accessibilityLabel("New Project")
                .accessibilityIdentifier("new-project")
        }
    }

    @ViewBuilder private func menu(for project: Project) -> some View {
        if showTrash {
            Button("Recover", systemImage: "arrow.uturn.backward") { store.restoreFromTrash(project) }
            Button("Delete Now", systemImage: "trash", role: .destructive) { pendingPermanentDelete = project }
        } else {
            Button("Open", systemImage: "arrow.up.forward.square") { session.open(project) }
            Button("Rename", systemImage: "pencil") { draftName = project.name; renaming = project }
            Button("Duplicate", systemImage: "plus.square.on.square") { store.duplicate(project) }
            Button("Export…", systemImage: "square.and.arrow.up") { exportOnOpen = true; session.open(project) }
                .disabled(!project.hasGenerated)
            Button("Copy Seed", systemImage: "doc.on.doc") {
                if let seed = project.current?.snapshot.seed { Pasteboard.copy(String(seed)) }
            }
            .disabled(!project.hasGenerated)
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) { store.moveToTrash(project) }
        }
    }
}

/// The Radio's place in the library: a card on the Radio's style band, the Radio glyph, its name
/// in `display-m` and its state; play/pause on the right while it's on.
struct PhoneRadioCard: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        let station = session.radioIfCreated
        let isOn = station?.isOn ?? false
        let style = SaudadeStyle(station?.shownStyle ?? .lofi)
        HStack(spacing: SaudadeSpace.s12) {
            Button(action: session.openRadio) {
                HStack(spacing: SaudadeSpace.s12) {
                    Glyph(.radio, line: style.bandInk, accent: style.bandAction)
                        .font(.system(size: 28))
                        .frame(width: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Radio").saudadeFont(.displayM).foregroundStyle(style.bandInk)
                        HStack(spacing: SaudadeSpace.s4) {
                            if isOn { Circle().fill(Color.statusLive).frame(width: 7, height: 7) }
                            Text(isOn ? (station?.shownTitle ?? L("Tuning in…")) : L("Off"))
                                .saudadeFont(.meta).foregroundStyle(style.bandInk2).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    if !isOn { Image(systemName: "chevron.right").foregroundStyle(style.bandInk2) }
                }
                .frame(minHeight: SaudadeSize.Phone.hit)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isOn ? L("Radio, on air") : L("Radio, off"))
            .accessibilityHint("Endless music, written as you listen")
            .accessibilityIdentifier("library-radio")
            if isOn, let station {
                let playing = station.state == .playing || station.state == .fallingBehind || station.state == .tuningIn
                Button {
                    session.toggleRadio()
                    PhoneHaptics.light()
                } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(style.onGlow)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(style.glow))
                        .frame(width: SaudadeSize.Phone.hit, height: SaudadeSize.Phone.hit)
                }
                .buttonStyle(PhonePressStyle())
                .accessibilityLabel(playing ? L("Pause Radio") : L("Play Radio"))
            }
        }
        .padding(.horizontal, SaudadeSpace.s16)
        .padding(.vertical, SaudadeSpace.s12)
        .background(style.band, in: RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous))
        .saudadeStyle(style)
    }
}

/// First launch (an empty Library): the record, "No songs yet", Generate a Song and Start Radio,
/// then the moods as full-width `MoodCard` rows. A mood opens the New Project flow on its song
/// step with the mood filled in.
struct PhoneFirstLaunchView: View {
    @Environment(AppSession.self) private var session
    @State private var mood: ScenePreset?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SaudadeSpace.s24) {
                EmptyStateView(
                    title: "No songs yet",
                    message: "Pick a mood and Saudade writes piano, guitar, bass and drums for you. Or just listen to the Radio.",
                    action: .init("Generate a Song", identifier: "first-launch-new") { session.newProject() },
                    secondaryAction: .init("Start Radio", glyph: .radio, identifier: "first-launch-radio") {
                        session.openRadio()
                    })
                VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
                    Text("Start from a mood")
                        .saudadeFont(.headline).foregroundStyle(Color.ink)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(ScenePreset.all) { preset in
                        MoodCard(mood: preset, layout: .row) { mood = preset }
                    }
                }
            }
            .padding(.horizontal, SaudadeSpace.s16)
            .padding(.vertical, SaudadeSpace.s24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.canvas)   // the mood list fills the screen: no characters here
        .sheet(item: $mood) { mood in
            NewProjectFlow(mood: mood, onCancel: { self.mood = nil })
                .environment(session)
                .environment(session.store)
        }
        .onChange(of: session.selection) { _, _ in mood = nil }
        .accessibilityIdentifier("first-launch")
    }
}
#endif
