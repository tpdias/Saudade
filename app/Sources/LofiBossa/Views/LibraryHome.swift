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
    /// Under this the band shrinks its sleeve and title so the buttons keep one line.
    private var isNarrow: Bool { width > 0 && width < 640 }
    /// Under this (one page of a half-folded iPhone Duo) the buttons go below the sleeve.
    private var isTight: Bool { width > 0 && width < 460 }

    var body: some View {
        let playing = session.isPlayingInBackground(project.id)
        VStack(alignment: .leading, spacing: SaudadeSpace.s16) {
            HStack(alignment: .center, spacing: isTight ? SaudadeSpace.s16 : SaudadeSpace.s24) {
                sleeve
                VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                    Group {
                        if let writing = session.writingState(of: project.id) {
                            WritingLabel(state: writing, color: style.bandInk)
                        } else {
                            Text("Pick up where you left off · \(ProjectCard.age(of: project.modifiedAt))")
                        }
                    }
                        .saudadeFont(.meta)
                        .foregroundStyle(style.bandInk2)
                        .lineLimit(isTight ? 2 : 1)
                    Text(verbatim: project.name)
                        .saudadeFont(isNarrow ? .displayL : .displayXL)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        .minimumScaleFactor(0.6)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: Self.liner(for: project))
                        .saudadeFont(.meta)
                        .foregroundStyle(style.bandInk2)
                        .lineLimit(isTight ? 2 : 1)
                        .minimumScaleFactor(0.8)
                    if !isTight {
                        actions(playing: playing)
                            .padding(.top, SaudadeSpace.s8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if isTight { actions(playing: playing) }
        }
        .padding(isNarrow ? SaudadeSpace.s20 : SaudadeSpace.s28)
        .padding(.trailing, showsCharacter ? Self.characterWidth : 0)
        // `minWidth: 0`: the band is as wide as its page, so `width` is the room there really is.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: isNarrow ? 0 : 232, alignment: .leading)
        .foregroundStyle(style.bandInk)
        .background(alignment: .bottomTrailing) {
            ZStack(alignment: .bottomTrailing) {
                style.band
                if showsCharacter {
                    Group {
                        if playing {
                            // The nodding head: smaller, centred in the band's height.
                            CharacterView(art: .vibing, glow: Color(red: 1, green: 0.78, blue: 0.42),
                                          pulse: { [weak model = session.backgroundModel] in model?.pulse })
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
        let size: CGFloat = isNarrow ? 112 : 168
        Group {
            if let image = store.cover(of: project) {
                SongSleeve(style: style, image: image)
            } else {
                ProjectSleeve(project: project)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.sleeve, style: .continuous))
        .saudadeShadow(.sleeve, cornerRadius: SaudadeRadius.sleeve)
    }

    /// Resume, Generate New Take and Open Project; where they don't fit on one line, Generate
    /// New Take keeps only its sparkles.
    private func actions(playing: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            actionRow(playing: playing, compact: false)
            actionRow(playing: playing, compact: true)
        }
    }

    private func actionRow(playing: Bool, compact: Bool) -> some View {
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
            Button {
                session.open(project)
                if session.generator.currentStatus.acceptsJobs { session.activeModel?.generate() }
            } label: {
                if compact {
                    Image(systemName: "sparkles")
                } else {
                    Text("Generate New Take")
                }
            }
            .buttonStyle(.saudadeBand(primary: project.currentSnapshot == nil))
            .accessibilityLabel("Generate New Take")
            .disabled(!session.onboarding.allowsWriting)
            .help("Generate New Take")
            Button("Open Project") { session.open(project) }
                .buttonStyle(.saudadeBand())
                .accessibilityIdentifier("library-continue-open")
        }
        .fixedSize()
    }

    /// `Lo-Fi · D minor · 82 BPM · 1:15 · Take 8`, leaving out what the song doesn't have yet.
    static func liner(for project: Project, length: Bool = true) -> String {
        let snapshot = project.currentSnapshot
        var parts = [project.style.title]
        if let key = project.key ?? snapshot?.detectedKey { parts.append(MusicKey.display(key)) }
        if let bpm = project.tempo ?? snapshot?.tempo { parts.append(L("\(Int(bpm.rounded())) BPM")) }
        if length { parts.append(formatTimecode(snapshot?.lengthSeconds ?? project.lengthSeconds)) }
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
                        MoodCover(mood: mood, discScale: 0.66)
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

/// "Start a song" on touch screens: the moods' clay covers as big cards in a carousel, then Empty
/// Project (and Radio, where the screen has no Radio card of its own). A mood opens the New
/// Project flow with it filled in.
struct LibraryStartCarousel: View {
    var showsRadio = false
    /// The page's side inset: the carousel runs to the screen's edges and starts here.
    var inset: CGFloat = SaudadeSpace.s16
    let onMood: (ScenePreset) -> Void
    @Environment(AppSession.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
            Text("Start a song")
                .saudadeFont(.displayM)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: SaudadeSpace.s12) {
                    ForEach(ScenePreset.all) { mood in
                        MoodCard(mood: mood) { onMood(mood) }
                            .accessibilityIdentifier("library-start-\(mood.id)")
                    }
                    StartCard(title: Text("Empty Project"), meta: L("Choose everything")) {
                        ZStack {
                            Color.surfaceSunk
                            Image(systemName: "plus").font(.system(size: 28, weight: .light)).foregroundStyle(Color.ink2)
                        }
                    } action: { session.newProject() }
                    .accessibilityIdentifier("library-start-empty")
                    if showsRadio {
                        StartCard(title: Text("Radio"), meta: L("Endless · on device"), live: session.radioIfCreated?.isSounding ?? false) {
                            ZStack {
                                SaudadeStyle.lofi.band
                                Image(saudade: .radio).font(.system(size: 34)).foregroundStyle(Color.lofiGlow)
                            }
                        } action: { session.openRadio() }
                        .accessibilityIdentifier("library-start-radio")
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, SaudadeSpace.s4)   // room for the press scale and focus ring
            }
            .contentMargins(.horizontal, inset, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .padding(.horizontal, -inset)
        }
    }
}

/// A MoodCard-sized card for Empty Project and Radio in the carousel.
private struct StartCard<Art: View>: View {
    let title: Text
    let meta: String
    var live = false
    @ViewBuilder let art: Art
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                art.frame(height: MoodCard.artHeight).frame(maxWidth: .infinity).clipped()
                VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                    HStack(spacing: SaudadeSpace.s4) {
                        if live { Circle().fill(Color.statusLive).frame(width: 7, height: 7).accessibilityHidden(true) }
                        title.saudadeFont(.displayM).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Text(verbatim: meta).cardMeta().lineLimit(1).minimumScaleFactor(0.75)
                }
                .padding(.horizontal, SaudadeSpace.s12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .frame(width: MoodCard.cardSize.width, height: MoodCard.cardSize.height)
        }
        .buttonStyle(LibraryTileStyle())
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
    @Environment(AppSession.self) private var session
    @State private var isTargeted = false

    private var songs: [Project] { store.songs(in: folder.id) }
    private var subfolders: [Folder] { store.folders(in: folder.id) }

    private var contents: String { Self.contents(folders: subfolders.count, songs: songs.count) }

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
            SidebarDrag.drop(items, on: folder.id, in: session)
        } isTargeted: { isTargeted = $0 }
    }

    private var stack: some View { FolderSleeveStack(songs: songs) }

    fileprivate static func contents(folders f: Int, songs s: Int) -> String {
        var parts: [String] = []
        if f > 0 { parts.append(f == 1 ? L("1 folder") : L("\(f) folders")) }
        parts.append(s == 1 ? L("1 song") : L("\(s) songs"))
        return parts.joined(separator: " · ")
    }
}

/// A folder as a full-width row (iPhone): the fan of sleeves, its name, what it holds and a
/// chevron, on `surface` with a hairline. The caller makes it a link.
struct LibraryFolderRow: View {
    let folder: Folder
    @Environment(ProjectStore.self) private var store

    var body: some View {
        let songs = store.songs(in: folder.id)
        let contents = FolderTile.contents(folders: store.folders(in: folder.id).count, songs: songs.count)
        HStack(spacing: SaudadeSpace.s12) {
            FolderSleeveStack(songs: songs).frame(width: 72, height: 56)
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
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.ink3)
                .accessibilityHidden(true)
        }
        .padding(SaudadeSpace.s8)
        .padding(.trailing, SaudadeSpace.s8)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous)
                .strokeBorder(Color.hairline, lineWidth: SaudadeStroke.hairline)
        }
        .contentShape(RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(folder.name)
        .accessibilityValue(contents)
        .accessibilityHint("Opens the folder")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("library-folder")
    }
}

/// Up to three of a folder's sleeves, fanned; an empty folder shows a sunk well.
private struct FolderSleeveStack: View {
    let songs: [Project]

    var body: some View {
        let shown = Array(songs.sorted { $0.modifiedAt > $1.modifiedAt }.prefix(3))
        ZStack(alignment: .leading) {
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

/// On a library card: the style tag at the top left of the sleeve, and at its bottom right the
/// button that plays the song in the background, without opening it. On a cover that is the
/// song's record (`SongRecord`), always there; on a sleeve that shows the notes already, a plain
/// play disc that shows on hover (always while the song plays, and always on touch screens).
struct ProjectCardExtras: ViewModifier {
    let project: Project
    @Environment(AppSession.self) private var session
    @Environment(ProjectStore.self) private var store
    @State private var isHovered = false

    /// Touch has no hover: the disc always shows there, at the touch target's size.
    private static var isTouch: Bool { SaudadePlatform.current.isTouch }
    /// The disc as drawn; on touch it sits in a 44 pt target.
    private static var disc: CGFloat { isTouch ? 34 : 40 }

    func body(content: Content) -> some View {
        let playing = session.isPlayingInBackground(project.id)
        let hasCover = store.cover(of: project) != nil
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
                            .background(hasCover ? SaudadeStyle(project.style).stage.opacity(0.72) : SaudadeStyle(project.style).glow.opacity(0.28),
                                        in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                            .padding(SaudadeSpace.s8)
                            .accessibilityHidden(true)
                        if let snapshot = project.currentSnapshot, hasCover || isHovered || playing || Self.isTouch {
                            Button {
                                session.togglePlayInBackground(project)
                            } label: {
                                if hasCover {
                                    let size = SongRecord.size(onSleeve: side)
                                    SongRecord(snapshot: snapshot, duration: project.lengthSeconds,
                                               style: SaudadeStyle(project.style), isPlaying: playing,
                                               position: { session.backgroundModel?.position ?? 0 })
                                        .frame(width: size, height: size)
                                        .shadow(color: .black.opacity(0.45), radius: 6, y: 3)
                                } else {
                                    Image(systemName: playing ? "pause.fill" : "play.fill")
                                        .font(.system(size: Self.isTouch ? 12 : 14, weight: .semibold))
                                        .foregroundStyle(SaudadeStyle(project.style).onGlow)
                                        .frame(width: Self.disc, height: Self.disc)
                                        .background(Circle().fill(SaudadeStyle(project.style).glow))
                                        .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
                                        .frame(width: Self.isTouch ? 44 : nil, height: Self.isTouch ? 44 : nil)
                                        .contentShape(Circle())
                                }
                            }
                            .buttonStyle(.plain)
                            .padding(Self.isTouch && !hasCover ? SaudadeSpace.s4 : SaudadeSpace.s8)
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
