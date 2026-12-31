import SwiftUI

#if os(iOS)
/// The iPhone library home on Saudade, top to bottom: "Library" with the DJ beside it, the song
/// you were last on (`PhoneContinueCard`), the Radio card, "Start a song" (the moods' clay covers
/// in a carousel), the folders, then "All Projects" with a style filter over a two-column grid of
/// ProjectCards. Search sits at the bottom; the leading menu sorts and switches to Recently
/// Deleted, and makes a folder; + makes a new project. Long press a card for Rename, Duplicate, Export…, Copy Seed and
/// Delete, or to move it to a folder (Recover / Delete Now in Recently Deleted). With no projects yet the first launch takes
/// its place.
///
/// The same view shows a folder (`folderID`), pushed from a folder row: its folders, then its songs.
/// Its menu, and a long press on a folder row, make, rename and delete folders.
struct PhoneLibraryView: View {
    @Environment(ProjectStore.self) private var store
    @Environment(AppSession.self) private var session
    /// A folder's page; nil for the library home.
    var folderID: Folder.ID? = nil

    @AppStorage(LibraryGridView.Sort.key) private var sort: LibraryGridView.Sort = .lastEdited
    @State private var styleFilter: LibraryStyleFilter = .all
    @State private var showTrash = false
    @State private var query = ""
    @State private var renaming: Project?
    @State private var draftName = ""
    @State private var pendingPermanentDelete: Project?
    @State private var mood: ScenePreset?
    @State private var folderPrompt: FolderPrompt?
    @State private var folderName = ""
    @State private var pendingFolderDelete: Folder?
    @Environment(\.dismiss) private var dismiss

    private var isHome: Bool { folderID == nil && !showTrash && query.isEmpty }
    private var folder: Folder? { folderID.flatMap { id in store.folders.first { $0.id == id } } }

    private var projects: [Project] {
        let base = showTrash ? store.trashed : (folderID.map { store.songs(in: $0) } ?? store.active)
        let filtered = base
            .filter { SongSearch.matches($0, query) }
            .filter { showTrash || styleFilter.includes($0) }
        return sort.sorted(filtered)
    }

    /// The song "Pick up where you left off" offers: the last one edited.
    private var lastSong: Project? { store.active.max { $0.modifiedAt < $1.modifiedAt } }

    private var title: String {
        if showTrash { return L("Recently Deleted") }
        return folder?.name ?? (folderID == nil ? L("Library") : "")
    }

    var body: some View {
        Group {
            if folderID == nil && store.active.isEmpty && !showTrash {
                PhoneFirstLaunchView()
                    .safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayer() }   // the Radio, left playing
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
        .sheet(item: $mood) { mood in
            NewProjectFlow(mood: mood, onCancel: { self.mood = nil })
                .environment(session)
                .environment(store)
        }
        .onChange(of: session.selection) { _, _ in mood = nil }
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $draftName)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { if let p = renaming { session.rename(p.id, to: draftName) } }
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
        .folderPrompt($folderPrompt, name: $folderName)
        .alert("Delete “\(pendingFolderDelete?.name ?? "")”?",
               isPresented: Binding(get: { pendingFolderDelete != nil }, set: { if !$0 { pendingFolderDelete = nil } }),
               presenting: pendingFolderDelete) { folder in
            Button("Cancel", role: .cancel) {}
            Button("Delete Folder", role: .destructive) {
                if folder.id == folderID { dismiss() }   // its own page goes with it
                session.deleteFolder(folder.id)
            }
        } message: { folder in
            Text(verbatim: store.deletionMessage(for: folder))
        }
    }

    private func ask(_ prompt: FolderPrompt, name: String) {
        folderName = name
        folderPrompt = prompt
    }

    private var grid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SaudadeSpace.s24) {
                titleRow
                if isHome {
                    if let lastSong { PhoneContinueCard(project: lastSong) }
                    TutorialCards()
                    PhoneRadioCard()
                    LibraryStartCarousel { mood = $0 }
                }
                if !showTrash && query.isEmpty {
                    PhoneFolderList(parent: folderID, onPrompt: ask, onDelete: { pendingFolderDelete = $0 })
                }
                VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
                    if !showTrash { projectsHeader }
                    if projects.isEmpty {
                        emptyState
                    } else {
                        LazyVGrid(columns: ProjectCard.columns, spacing: ProjectCard.rowSpacing) {
                            ForEach(projects) { project in
                                card(for: project)
                            }
                        }
                        .padding(.horizontal, -SaudadeSpace.s8)   // the cards pad their sleeves by space-8
                    }
                }
                if folderID == nil {
                    LibraryFooter()
                        .padding(.horizontal, -SaudadeSpace.contentInset)
                }
            }
            .padding(.horizontal, SaudadeSpace.s16)
            .padding(.bottom, SaudadeSpace.s16)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Color.canvas)
        // A song started from the band or a card keeps playing here: its slim player stays in
        // reach however far the page scrolls.
        .safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayer() }
        .animation(SaudadeMotion.easeOut(SaudadeMotion.quick), value: session.miniPlayer != nil)
    }

    /// The page's title in `display-l`; on the home, the DJ sits beside it (nodding along while a
    /// song plays in the background).
    private var titleRow: some View {
        HStack(alignment: .bottom, spacing: SaudadeSpace.s8) {
            Text(title).saudadeFont(.displayL).foregroundStyle(.ink)
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if isHome {
                let playing = session.backgroundModel?.isPlaying == true
                Group {
                    if playing {
                        CharacterView(art: .vibing, glow: Color(red: 1, green: 0.78, blue: 0.42),
                                      pulse: { [weak model = session.backgroundModel] in model?.pulse })
                            .frame(width: 76, height: 76)
                    } else {
                        CharacterView(art: .dj, glow: Color(red: 1, green: 0.78, blue: 0.42))
                            .frame(width: 112)   // height follows the art (437 × 347)
                    }
                }
                .frame(height: 89, alignment: .bottom)
                .id(playing)
                .transition(.opacity)
                .accessibilityHidden(true)
            }
        }
        .padding(.top, SaudadeSpace.s8)
        .padding(.bottom, isHome ? -SaudadeSpace.s16 : 0)   // the DJ stands on the card below
        .animation(SaudadeMotion.easeOut(SaudadeMotion.quick), value: session.backgroundModel?.isPlaying == true)
    }

    /// "All Projects" (or "Songs" in a folder) with the count, and the style filter under it.
    private var projectsHeader: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
            HStack(alignment: .firstTextBaseline, spacing: SaudadeSpace.s8) {
                Text(folderID == nil ? "All Projects" : "Songs")
                    .saudadeFont(.displayM)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(projects.count == 1 ? L("1 song") : L("\(projects.count) songs"))
                    .saudadeFont(.meta)
                    .foregroundStyle(Color.ink3)
            }
            Picker("Style", selection: $styleFilter) {
                ForEach(LibraryStyleFilter.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("library-style-filter")
        }
    }

    private func card(for project: Project) -> some View {
        ProjectCard(project: project, trashDaysLeft: showTrash ? project.trashDaysLeft : nil) {
            if showTrash { session.restore(project.id) } else { session.open(project) }
        }
        .modifier(PhoneCardExtras(isTrash: showTrash, project: project))
        .contextMenu { menu(for: project) }
        .accessibilityHint(showTrash ? "Recovers the song" : "Opens the song")
        .accessibilityIdentifier("library-card")
    }

    @ViewBuilder private var emptyState: some View {
        if showTrash {
            EmptyStateView(title: "Nothing deleted",
                           message: "Songs you delete stay here for 30 days, then they're gone.",
                           glyph: .system("trash"))
        } else if !query.isEmpty {
            EmptyStateView(title: Text("Nothing found for “\(query)”"),
                           message: Text("Search for a name, a style, a key or a mood."),
                           glyph: .system("magnifyingglass"))
        } else if styleFilter != .all {
            EmptyStateView(title: Text("No \(Text(styleFilter.title)) songs here"),
                           message: Text("Pick All to see every song."),
                           glyph: .system("line.3.horizontal.decrease"))
        } else {
            EmptyStateView(title: "No songs in this folder",
                           message: "Long press a song and pick Move to put it here.",
                           glyph: .system("folder"))
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) { Text(verbatim: "").accessibilityHidden(true) }
        if folderID == nil {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    sortPicker
                    Divider()
                    Button("New Folder…", systemImage: "folder.badge.plus") { ask(.new(parent: nil), name: "") }
                        .accessibilityIdentifier("library-new-folder")
                    Toggle(isOn: $showTrash) { Label("Recently Deleted", systemImage: "trash") }
                        .accessibilityIdentifier("recently-deleted")
                } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                }
                .accessibilityLabel("Library Options")
                .accessibilityIdentifier("library-options")
            }
        } else if let folder {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    sortPicker
                    Divider()
                    FolderMenuItems(folder: folder, onPrompt: ask, onDelete: { pendingFolderDelete = folder })
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Folder Options")
                .accessibilityIdentifier("folder-options")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button { showTrash = false; session.newProject() } label: { Image(systemName: "plus") }
                .accessibilityLabel("New Project")
                .accessibilityIdentifier("new-project")
        }
    }

    private var sortPicker: some View {
        Picker("Sort By", selection: $sort) {
            ForEach(LibraryGridView.Sort.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
        }
    }

    @ViewBuilder private func menu(for project: Project) -> some View {
        if showTrash {
            Button("Recover", systemImage: "arrow.uturn.backward") { session.restore(project.id) }
            Button("Delete Now", systemImage: "trash", role: .destructive) { pendingPermanentDelete = project }
        } else {
            Button("Open", systemImage: "arrow.up.forward.square") { session.open(project) }
            Button("Rename", systemImage: "pencil") { draftName = project.name; renaming = project }
            Button("Duplicate", systemImage: "plus.square.on.square") { store.duplicate(project) }
            Button("Export…", systemImage: "square.and.arrow.up") { session.export(project) }
                .disabled(!project.hasGenerated)
            Button("Copy Seed", systemImage: "doc.on.doc") {
                if let seed = project.current?.snapshot.seed { Pasteboard.copy(String(seed)) }
            }
            .disabled(!project.hasGenerated)
            MoveToFolderMenu(project: project) { ask(.new(parent: folderID, song: project.id), name: "") }
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) { session.delete(project.id) }
        }
    }
}

/// A live card gets the style tag and the play disc (`ProjectCardExtras`); a deleted one doesn't.
private struct PhoneCardExtras: ViewModifier {
    let isTrash: Bool
    let project: Project
    func body(content: Content) -> some View {
        if isTrash { content } else { content.modifier(ProjectCardExtras(project: project)) }
    }
}

/// The song you were last on, on its style's band: its sleeve, "Pick up where you left off", the
/// title in `display-l` and the liner-note line, then Resume, New Take and Open across the band.
/// Resume plays it here without opening it (the mini player takes over).
struct PhoneContinueCard: View {
    let project: Project
    @Environment(AppSession.self) private var session
    @Environment(ProjectStore.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var style: SaudadeStyle { SaudadeStyle(project.style) }

    var body: some View {
        let playing = session.isPlayingInBackground(project.id)
        VStack(alignment: .leading, spacing: SaudadeSpace.s16) {
            Button { session.open(project) } label: {
                HStack(alignment: .center, spacing: SaudadeSpace.s16) {
                    sleeve
                    VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                        Group {
                            if let writing = session.writingState(of: project.id) {
                                WritingLabel(state: writing, color: style.bandInk)
                            } else {
                                Text("Pick up where you left off")
                            }
                        }
                            .saudadeFont(.meta)
                            .foregroundStyle(style.bandInk2)
                            .lineLimit(2)
                        Text(verbatim: project.name)
                            .saudadeFont(.displayL)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                        Text(verbatim: "\(ProjectCard.age(of: project.modifiedAt)) · \(LibraryContinueBand.liner(for: project, length: false))")
                            .saudadeFont(.meta)
                            .foregroundStyle(style.bandInk2)
                            .lineLimit(3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens the song")
            actions(playing: playing)
        }
        .padding(SaudadeSpace.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(style.bandInk)
        .background(style.band, in: RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous))
        .saudadeStyle(style)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("library-continue")
    }

    private var sleeve: some View {
        Group {
            if let image = store.image(project.pictureFile, of: project.id) {
                SongSleeve(style: style, image: image)
            } else {
                ProjectSleeve(project: project)
            }
        }
        .frame(width: 96, height: 96)
        .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.sleeve, style: .continuous))
        .saudadeShadow(.sleeve, cornerRadius: SaudadeRadius.sleeve)
        .accessibilityHidden(true)
    }

    /// Resume takes the room that's left; New Take and Open keep their words. Where even that
    /// doesn't fit, New Take keeps only its sparkles; at the largest text sizes they stack.
    @ViewBuilder private func actions(playing: Bool) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: SaudadeSpace.s8) { buttons(playing: playing, compact: false) }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: SaudadeSpace.s8) { buttons(playing: playing, compact: false) }
                HStack(spacing: SaudadeSpace.s8) { buttons(playing: playing, compact: true) }
            }
        }
    }

    @ViewBuilder private func buttons(playing: Bool, compact: Bool) -> some View {
        if project.currentSnapshot != nil {
            Button {
                session.togglePlayInBackground(project)
                PhoneHaptics.light()
            } label: {
                Label(playing ? "Pause" : "Resume", systemImage: playing ? "pause.fill" : "play.fill")
                    .fixedSize()
                    .frame(maxWidth: .infinity, minHeight: SaudadeSize.Phone.hit)
            }
            .buttonStyle(.saudadeBand(primary: true))
            .accessibilityIdentifier("library-continue-play")
        }
        Button {
            session.open(project)
            if session.generator.currentStatus.acceptsJobs { session.activeModel?.generate() }
        } label: {
            Group {
                if compact { Image(systemName: "sparkles") } else { Text("New Take") }
            }
            .fixedSize()
            .frame(minHeight: SaudadeSize.Phone.hit)
        }
        .buttonStyle(.saudadeBand(primary: project.currentSnapshot == nil))
        .accessibilityLabel("Generate New Take")
        .disabled(!session.onboarding.allowsWriting)
        Button { session.open(project) } label: {
            Text("Open").fixedSize().frame(minHeight: SaudadeSize.Phone.hit)
        }
        .buttonStyle(.saudadeBand())
        .accessibilityLabel("Open Project")
        .accessibilityIdentifier("library-continue-open")
    }
}

/// The folders at one level as full-width rows: a fan of the folder's sleeves, its name and what
/// it holds. A row pushes the folder's own page; a long press has the folder's menu.
struct PhoneFolderList: View {
    let parent: Folder.ID?
    let onPrompt: (FolderPrompt, String) -> Void
    let onDelete: (Folder) -> Void
    @Environment(ProjectStore.self) private var store

    var body: some View {
        let folders = store.folders(in: parent)
        if !folders.isEmpty {
            VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
                HStack(alignment: .firstTextBaseline, spacing: SaudadeSpace.s8) {
                    Text("Folders")
                        .saudadeFont(.displayM)
                        .foregroundStyle(Color.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(folders.count == 1 ? L("1 folder") : L("\(folders.count) folders"))
                        .saudadeFont(.meta)
                        .foregroundStyle(Color.ink3)
                }
                VStack(spacing: SaudadeSpace.s8) {
                    ForEach(folders) { folder in
                        NavigationLink(value: PhoneFolderRoute(id: folder.id)) {
                            LibraryFolderRow(folder: folder)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { FolderMenuItems(folder: folder, onPrompt: onPrompt, onDelete: { onDelete(folder) }) }
                        .accessibilityActions {
                            FolderMenuItems(folder: folder, onPrompt: onPrompt, onDelete: { onDelete(folder) })
                        }
                    }
                }
            }
        }
    }
}

/// Pushes a folder's page (`PhoneLibraryView(folderID:)`).
struct PhoneFolderRoute: Hashable {
    let id: Folder.ID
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
                        session.startRadio()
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
