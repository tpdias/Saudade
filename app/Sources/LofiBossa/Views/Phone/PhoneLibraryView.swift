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
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: SaudadeSpace.s12, alignment: .top),
                                        GridItem(.flexible(), spacing: SaudadeSpace.s12, alignment: .top)],
                              spacing: SaudadeSpace.s20) {
                        ForEach(projects) { project in
                            Button { session.open(project) } label: {
                                PhoneProjectCard(project: project, isTrashed: showTrash)
                            }
                            .buttonStyle(PhonePressStyle(scale: 0.97))
                            .disabled(showTrash)
                            .contextMenu { menu(for: project) }
                            .accessibilityIdentifier("library-card")
                        }
                    }
                }
            }
            .padding(.horizontal, SaudadeSpace.s16)
            .padding(.bottom, SaudadeSpace.s28)
        }
        .background(Color.canvas)
    }

    @ViewBuilder private var emptyState: some View {
        if showTrash {
            PhoneEmptyState(title: L("Nothing here"), message: L("Deleted songs stay here for 30 days."))
        } else {
            PhoneEmptyState(title: L("Nothing called “\(query)”"), message: L("Try another name."))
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

/// ProjectCard on iPhone (components/ProjectCard): the sleeve is the card, no frame. A square
/// thumbnail of the four lanes on the project's stage (`radius-sleeve`), the name in `headline`
/// and the liner-note line in 11 pt mono caps, `ink-3`: "LO-FI · 1:15 · 2 DAYS AGO". In Recently
/// Deleted the date becomes the days left.
struct PhoneProjectCard: View {
    let project: Project
    var isTrashed = false

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter(); f.unitsStyle = .short; return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
            PhoneThumbnail(snapshot: project.current?.snapshot, duration: max(project.lengthSeconds, 1))
                .padding(SaudadeSpace.s8)
                .aspectRatio(1, contentMode: .fit)
                .background(SaudadeStyle(project.style).stage, in: RoundedRectangle(cornerRadius: SaudadeRadius.sleeve))
            VStack(alignment: .leading, spacing: 2) {
                Text(project.name).saudadeFont(.headline).foregroundStyle(.ink).lineLimit(2)
                Text(meta)
                    .font(.system(size: 11, weight: .medium, design: .monospaced)).tracking(0.66)
                    .textCase(.uppercase)
                    .foregroundStyle(.ink3).lineLimit(2)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var meta: String {
        let when: String
        if isTrashed, let deleted = project.deletedAt {
            let left = max(30 - (Calendar.current.dateComponents([.day], from: deleted, to: .now).day ?? 0), 0)
            when = L("\(left) days left")
        } else {
            when = Self.relative.localizedString(for: project.modifiedAt, relativeTo: .now)
        }
        return [project.style.title, formatTimecode(project.lengthSeconds), when].joined(separator: " · ")
    }
}

/// The card thumbnail: one row per track, notes in the stage track colours.
struct PhoneThumbnail: View {
    let snapshot: SongSnapshot?
    let duration: Double

    var body: some View {
        Canvas { ctx, size in
            let tracks = snapshot?.tracks ?? []
            let rows = max(tracks.count, 4)
            let rowH = size.height / CGFloat(rows)
            for r in 1..<rows {
                ctx.fill(Path(CGRect(x: 0, y: CGFloat(r) * rowH, width: size.width, height: 0.5)), with: .color(Color.stageLine))
            }
            for (row, track) in tracks.enumerated() {
                guard !track.notes.isEmpty else { continue }
                let lo = track.notes.map(\.pitch).min() ?? 0
                let span = Double(max((track.notes.map(\.pitch).max() ?? 0) - lo, 1))
                let top = CGFloat(row) * rowH + 4, usable = max(rowH - 11, 1)
                for n in track.notes {
                    let x = CGFloat(n.start / duration) * size.width
                    let w = max(CGFloat(n.duration / duration) * size.width, 2)
                    let y = top + CGFloat(1 - Double(n.pitch - lo) / span) * usable
                    ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: 3), cornerRadius: 1),
                             with: .color(track.id.stageColor))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The Radio's place in the library: a card on the Radio's style band, the Radio glyph, its name
/// in `display-m` and its state; play/pause on the right while it's on.
struct PhoneRadioCard: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        let station = session.radioIfCreated
        let isOn = station?.isOn ?? false
        let style = SaudadeStyle(station?.currentSong?.style ?? station?.settings.style ?? .lofi)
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
                            Text(isOn ? (station?.currentSong?.title ?? L("Tuning in…")) : L("Off"))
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

/// EmptyState (components/EmptyState), iPhone: a `display-m` headline and one sentence in
/// `ink-2`, centred, max 320 pt. This is where help text lives.
struct PhoneEmptyState<Actions: View>: View {
    let title: String
    let message: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: SaudadeSpace.s8) {
            Text(title).saudadeFont(.displayM).foregroundStyle(.ink).multilineTextAlignment(.center)
            Text(message).saudadeFont(.body).foregroundStyle(.ink2).multilineTextAlignment(.center)
            actions.padding(.top, SaudadeSpace.s12)
        }
        .frame(maxWidth: 320)
        .frame(maxWidth: .infinity)
        .padding(.vertical, SaudadeSpace.s48)
    }
}

extension PhoneEmptyState where Actions == EmptyView {
    init(title: String, message: String) { self.init(title: title, message: message) { EmptyView() } }
}

/// First launch: the New Project flow, full screen, with its welcome on the first step, on the
/// Saudade canvas in the Lo-Fi style. Generate creates the first project, starts the take and
/// pushes the project screen.
struct PhoneFirstLaunchView: View {
    var body: some View {
        NewProjectFlow(welcome: true)
            .background(Color.canvas)
            .saudadeStyle(SaudadeStyle.lofi)
    }
}
#endif
