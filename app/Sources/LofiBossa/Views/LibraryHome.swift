import SwiftUI

// The top of the Library home (Mac and iPad): the song you were last on, on its style band with
// the DJ, then one-tap ways to start a song, then the folders. The project grid follows
// (`LibraryGridView`).

// MARK: - Continue band

/// The most recently edited song on its style's band: sleeve, "Pick up where you left off", the
/// title in `display-xl`, the liner-note line and Resume / Generate New Take / Open Project.
/// The DJ loops on the right, where it has room.
struct LibraryContinueBand: View {
    let project: Project
    @Environment(AppSession.self) private var session
    @Environment(ProjectStore.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var width: CGFloat = 0

    private var style: SaudadeStyle { SaudadeStyle(project.style) }
    /// The DJ needs this much of the band; under it the band drops him.
    private static let characterWidth: CGFloat = 260
    private var showsCharacter: Bool { width >= 860 }

    var body: some View {
        let playing = session.isPlayingInBackground(project.id)
        HStack(alignment: .center, spacing: SaudadeSpace.s24) {
            sleeve
            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                Text("Pick up where you left off · \(ProjectCard.age(of: project.modifiedAt))")
                    .saudadeFont(.meta)
                    .foregroundStyle(style.bandInk2)
                    .lineLimit(1)
                Text(verbatim: project.name)
                    .saudadeFont(.displayXL)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: Self.liner(for: project))
                    .saudadeFont(.meta)
                    .foregroundStyle(style.bandInk2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                actions(playing: playing)
                    .padding(.top, SaudadeSpace.s8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(SaudadeSpace.s28)
        .padding(.trailing, showsCharacter ? Self.characterWidth : 0)
        .frame(maxWidth: .infinity, minHeight: 232, alignment: .leading)
        .foregroundStyle(style.bandInk)
        .background(alignment: .bottomTrailing) {
            ZStack(alignment: .bottomTrailing) {
                style.band
                if showsCharacter {
                    Group {
                        if playing {
                            // The nodding head: smaller, centred in the band's height.
                            CharacterView(art: .vibing, glow: Color(red: 1, green: 0.78, blue: 0.42))
                                .frame(width: 160, height: 160)
                                .frame(width: Self.characterWidth)
                                .frame(maxHeight: .infinity)
                        } else {
                            // The DJ, whole, centred in the band's height.
                            CharacterView(art: .dj, glow: Color(red: 1, green: 0.78, blue: 0.42))
                                .frame(width: Self.characterWidth)   // height follows the art (437 × 347)
                                .frame(maxHeight: .infinity)
                        }
                    }
                    .padding(.trailing, SaudadeSpace.s16)
                    .id(playing)
                    .transition(.opacity)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous))
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { width = geo.size.width }
                    .onChange(of: geo.size.width) { _, w in width = w }
            }
        }
        .saudadeStyle(style)
        .animation(SaudadeMotion.easeOut(SaudadeMotion.quick), value: playing)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("library-continue")
    }

    @ViewBuilder private var sleeve: some View {
        let size: CGFloat = 168
        Group {
            if let image = store.image(project.sleeveImage, of: project.id) {
                SongSleeve(style: style, image: image)
            } else {
                ProjectSleeve(project: project)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.sleeve, style: .continuous))
        .saudadeShadow(.sleeve, cornerRadius: SaudadeRadius.sleeve)
    }

    private func actions(playing: Bool) -> some View {
        HStack(spacing: SaudadeSpace.s8) {
            if project.currentSnapshot != nil {
                Button {
                    session.togglePlayInBackground(project)
                } label: {
                    Label(playing ? "Pause" : "Resume", systemImage: playing ? "pause.fill" : "play.fill")
                }
                .buttonStyle(.saudadeBand(primary: true))
                .accessibilityIdentifier("library-continue-play")
            }
            Button("Generate New Take") {
                session.open(project)
                if session.generator.currentStatus.acceptsJobs { session.activeModel?.generate() }
            }
            .buttonStyle(.saudadeBand(primary: project.currentSnapshot == nil))
            Button("Open Project") { session.open(project) }
                .buttonStyle(.saudadeBand())
                .accessibilityIdentifier("library-continue-open")
        }
        .fixedSize()
    }

    /// `Lo-Fi · D minor · 82 BPM · 1:15 · Take 8`, leaving out what the song doesn't have yet.
    static func liner(for project: Project) -> String {
        let snapshot = project.currentSnapshot
        var parts = [project.style.title]
        if let key = project.key ?? snapshot?.detectedKey { parts.append(MusicKey.display(key)) }
        if let bpm = project.tempo ?? snapshot?.tempo { parts.append(L("\(Int(bpm.rounded())) BPM")) }
        parts.append(formatTimecode(snapshot?.lengthSeconds ?? project.lengthSeconds))
        if let take = project.current?.number { parts.append(L("Take \(take)")) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Start a song

/// "Start a song": the five moods, Empty Project and Radio as small tiles. A mood opens the New
/// Project flow with it filled in.
struct LibraryStartRow: View {
    let onMood: (ScenePreset) -> Void
    @Environment(AppSession.self) private var session

    private let columns = [GridItem(.adaptive(minimum: 220, maximum: 360), spacing: SaudadeSpace.s12, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
            Text("Start a song")
                .saudadeFont(.displayM)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, alignment: .leading, spacing: SaudadeSpace.s12) {
                ForEach(ScenePreset.all) { mood in
                    LibraryTile(title: Text(LocalizedStringKey(mood.name)), meta: [mood.style.shortTitle, L("\(Int(mood.tempo)) BPM")].joined(separator: " · ")) {
                        SleeveArt(style: SaudadeStyle(mood.style), discScale: 0.66)
                            .overlay {
                                Glyph(mood.glyph, line: .white, accent: SaudadeStyle(mood.style).glow)
                                    .font(.system(size: 18))
                            }
                    } action: { onMood(mood) }
                    .help(LocalizedStringKey(mood.blurb))
                    .accessibilityIdentifier("library-start-\(mood.id)")
                }
                LibraryTile(title: Text("Empty Project"), meta: L("Choose everything")) {
                    ZStack {
                        Color.surfaceSunk
                        Image(systemName: "plus").font(.system(size: 18, weight: .regular)).foregroundStyle(Color.ink2)
                    }
                } action: { session.newProject() }
                .accessibilityIdentifier("library-start-empty")
                LibraryTile(title: Text("Radio"), meta: L("Endless · on device"), live: session.radioIfCreated?.isSounding ?? false) {
                    ZStack {
                        SaudadeStyle.lofi.band
                        Image(saudade: .radio).font(.system(size: 20)).foregroundStyle(Color.lofiGlow)
                    }
                } action: { session.openRadio() }
                .accessibilityIdentifier("library-start-radio")
            }
        }
    }
}

/// A small object card: 56 pt art, a name and a meta line.
private struct LibraryTile<Art: View>: View {
    let title: Text
    let meta: String
    var live = false
    @ViewBuilder let art: Art
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: SaudadeSpace.s12) {
                art
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.sleeve, style: .continuous))
                VStack(alignment: .leading, spacing: SaudadeSpace.s2) {
                    HStack(spacing: SaudadeSpace.s4) {
                        if live { Circle().fill(Color.statusLive).frame(width: 7, height: 7).accessibilityHidden(true) }
                        title.saudadeFont(.headline).foregroundStyle(Color.ink).lineLimit(1)
                    }
                    Text(verbatim: meta).cardMeta().lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(SaudadeSpace.s8)
        }
        .buttonStyle(LibraryTileStyle())
    }
}

/// `surface` with a hairline; hover lifts, press scales, focus rings.
private struct LibraryTileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TileBody(configuration: configuration)
    }

    private struct TileBody: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var isFocused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovered = false
        private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous) }

        var body: some View {
            configuration.label
                .background(Color.surface)
                .clipShape(shape)
                .overlay { shape.strokeBorder(isHovered ? Color.controlStroke : Color.hairline, lineWidth: SaudadeStroke.hairline) }
                .contentShape(shape)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .saudadeFocusRing(isFocused, cornerRadius: SaudadeRadius.card)
                .focusEffectDisabled()
                .onHover { isHovered = $0 }
                .animation(SaudadeMotion.easeOut(SaudadeMotion.quick), value: isHovered)
                .animation(SaudadeMotion.press, value: configuration.isPressed)
        }
    }
}

// MARK: - Folders

/// The folders at one level of the library as tiles: a stack of up to three of the folder's
/// sleeves, its name and what it holds. A tile opens the folder; songs dragged from the sidebar
/// drop into it.
struct LibraryFolderGrid: View {
    let parent: Folder.ID?
    @Environment(ProjectStore.self) private var store
    @Environment(AppSession.self) private var session

    private let columns = [GridItem(.adaptive(minimum: 220, maximum: 360), spacing: SaudadeSpace.s12, alignment: .top)]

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
                LazyVGrid(columns: columns, alignment: .leading, spacing: SaudadeSpace.s12) {
                    ForEach(folders) { folder in
                        FolderTile(folder: folder) { session.selection = .folder(folder.id) }
                    }
                }
            }
        }
    }
}

private struct FolderTile: View {
    let folder: Folder
    let action: () -> Void
    @Environment(ProjectStore.self) private var store
    @State private var isTargeted = false

    private var songs: [Project] { store.songs(in: folder.id) }
    private var subfolders: [Folder] { store.folders(in: folder.id) }

    private var contents: String {
        var parts: [String] = []
        let f = subfolders.count, s = songs.count
        if f > 0 { parts.append(f == 1 ? L("1 folder") : L("\(f) folders")) }
        parts.append(s == 1 ? L("1 song") : L("\(s) songs"))
        return parts.joined(separator: " · ")
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: SaudadeSpace.s12) {
                stack.frame(width: 72, height: 56)
                VStack(alignment: .leading, spacing: SaudadeSpace.s2) {
                    Label {
                        Text(verbatim: folder.name).lineLimit(1)
                    } icon: {
                        Image(systemName: "folder.fill").foregroundStyle(Color.ink3)
                    }
                    .saudadeFont(.headline)
                    .foregroundStyle(Color.ink)
                    Text(verbatim: contents).cardMeta().lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.ink3)
                    .accessibilityHidden(true)
            }
            .padding(SaudadeSpace.s8)
            .padding(.trailing, SaudadeSpace.s4)
        }
        .buttonStyle(LibraryTileStyle())
        .accessibilityLabel(folder.name)
        .accessibilityValue(contents)
        .accessibilityHint("Opens the folder")
        .accessibilityIdentifier("library-folder")
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous)
                    .strokeBorder(Color.focus, lineWidth: SaudadeStroke.playhead)
            }
        }
        .dropDestination(for: String.self) { items, _ in
            SidebarDrag.drop(items, on: folder.id, in: store)
        } isTargeted: { isTargeted = $0 }
    }

    /// Up to three of the folder's sleeves, fanned; an empty folder shows a sunk well.
    private var stack: some View {
        let shown = Array(songs.sorted { $0.modifiedAt > $1.modifiedAt }.prefix(3))
        return ZStack(alignment: .leading) {
            if shown.isEmpty {
                RoundedRectangle(cornerRadius: SaudadeRadius.sleeve, style: .continuous)
                    .fill(Color.surfaceSunk)
                    .frame(width: 56, height: 56)
                    .overlay { Image(systemName: "folder").foregroundStyle(Color.ink3) }
            }
            ForEach(Array(shown.enumerated().reversed()), id: \.element.id) { index, project in
                ProjectSleeve(project: project)
                    .frame(width: 56 - CGFloat(index) * 6, height: 56 - CGFloat(index) * 6)
                    .shadow(color: .black.opacity(0.3), radius: 3, x: 1, y: 1)
                    .offset(x: CGFloat(index) * 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)
    }
}

// MARK: - Style filter

/// Which styles the project grid shows.
enum LibraryStyleFilter: String, CaseIterable, Identifiable {
    case all, lofi, bossa
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .lofi: "Lo-Fi"
        case .bossa: "Bossa"
        }
    }
    func includes(_ project: Project) -> Bool {
        switch self {
        case .all: true
        case .lofi: project.style == .lofi
        case .bossa: project.style == .bossa
        }
    }
}

// MARK: - Card extras

/// On a library card: the style tag at the top left of the sleeve, and a play disc at its bottom
/// right that shows on hover (always while the song plays). The disc plays the song in the
/// background, without opening it.
struct ProjectCardExtras: ViewModifier {
    let project: Project
    @Environment(AppSession.self) private var session
    @State private var isHovered = false

    func body(content: Content) -> some View {
        let playing = session.isPlayingInBackground(project.id)
        content
            .overlay(alignment: .topLeading) {
                GeometryReader { geo in
                    // The card pads its sleeve by space-8; the sleeve is square across the card.
                    let inset = SaudadeSpace.s8
                    let side = geo.size.width - inset * 2
                    ZStack(alignment: .topLeading) {
                        Text(verbatim: project.style.shortTitle)
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .tracking(0.5)
                            .textCase(.uppercase)
                            .foregroundStyle(Color.stageInk)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(SaudadeStyle(project.style).glow.opacity(0.28),
                                        in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                            .padding(SaudadeSpace.s8)
                            .accessibilityHidden(true)
                        if project.currentSnapshot != nil && (isHovered || playing) {
                            Button {
                                session.togglePlayInBackground(project)
                            } label: {
                                Image(systemName: playing ? "pause.fill" : "play.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(SaudadeStyle(project.style).onGlow)
                                    .frame(width: 40, height: 40)
                                    .background(Circle().fill(SaudadeStyle(project.style).glow))
                                    .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .padding(SaudadeSpace.s8)
                            .frame(width: side, height: side, alignment: .bottomTrailing)
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                            .help(playing ? "Pause" : "Play")
                            .accessibilityLabel(playing ? L("Pause \(project.name)") : L("Play \(project.name)"))
                            .accessibilityIdentifier("project-card-play")
                        }
                    }
                    .frame(width: side, height: side, alignment: .topLeading)
                    .offset(x: inset, y: inset)
                }
            }
            .onHover { isHovered = $0 }
            .animation(SaudadeMotion.easeOut(SaudadeMotion.quick), value: isHovered)
            .accessibilityAction(named: playing ? "Pause" : "Play") { session.togglePlayInBackground(project) }
    }
}
