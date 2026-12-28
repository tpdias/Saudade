import SwiftUI

#if os(iOS)
/// The sheets the project screen can show (components/Sheet). One at a time.
enum PhoneSheet: Identifiable, Hashable {
    case track(TrackID), versions, export, log, nextTake, addTracks, talk
    var id: String {
        switch self {
        case .track(let t): "track-\(t.rawValue)"
        case .versions: "versions"
        case .export: "export"
        case .log: "log"
        case .nextTake: "next-take"
        case .addTracks: "add-tracks"
        case .talk: "talk"
        }
    }
}

/// The iPhone project screen on Saudade: the StyleBand (148 pt, collapsing to 52 as the cards
/// scroll), a quiet status line only when something isn't fine, the ruler, the TrackCards on the
/// canvas and the floating glass transport. The band's actions live in the toolbar: Undo,
/// Generate New Take (the one primary; Queue Another Take and Stop while one is written) and More. Versions, Track, Export and Next Take
/// are sheets; Edit Notes pushes the piano roll, and the transport's Mixer button the Mixer.
struct PhoneProjectView: View {
    @Bindable var model: ProjectViewModel
    @Environment(ProjectStore.self) private var store
    @Environment(AppSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var choosingImage = false
    @Environment(\.colorScheme) private var colorScheme

    @State private var sheet: PhoneSheet?
    /// The sheets' height: half by default; the tutorial's Talk step opens Talk at full height so
    /// its callout fits inside the sheet.
    @State private var sheetDetent: PresentationDetent = .medium
    @AppStorage("lfb.hapticBeat") private var hapticBeat = false
    @State private var renaming = false
    @State private var draftName = ""
    @State private var height: CGFloat = LFBDevice.iphone.height
    @State private var width: CGFloat = LFBDevice.iphone.width
    @State private var bandCollapsed = false

    /// Below 760 pt (the Duo's outer display) the lanes get shorter.
    private var isShort: Bool { height < 760 }
    /// Under 400 pt wide (iPhone 17e and smaller) the toolbar is tight: the character gives up
    /// its leading inset and Undo moves into More, so New Take still fits.
    private var isNarrow: Bool { width < 400 }
    private var snapshot: SongSnapshot? { model.displayedSnapshot }
    private var trackIDs: [TrackID] { snapshot?.trackIDs ?? TrackID.core }
    private var style: SaudadeStyle { SaudadeStyle(model.project.style) }

    private static let top = "top"

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 0) {
                    PhoneStyleBand(model: model, compact: false, isShort: isShort, onTitle: startRename, onMeta: { sheet = .nextTake },
                                   onImage: { model.perform($0, choosing: $choosingImage) })
                    VStack(spacing: 0) {
                        PhoneStatusLine(model: model, showsListening: sheet != .versions, onDetails: { sheet = .log })
                        if SaudadeTextStyle.showsRuler(at: typeSize) {
                            PhoneRuler(duration: model.duration)
                                .padding(.horizontal, SaudadeSpace.s16)
                                .frame(height: SaudadeSize.ruler)
                        } else {
                            Spacer().frame(height: SaudadeSpace.s12)
                        }
                        cards
                    }
                    .background(Color.canvas)
                }
                .id(Self.top)
            }
            // A Band Meeting: whoever speaks is in sight above the sheet.
            .onChange(of: model.spotlight) { _, track in
                guard let track else { return }
                withAnimation(SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion)) {
                    reader.scrollTo(track, anchor: UnitPoint(x: 0.5, y: 0.25))
                }
            }
            // What Talk changed in a part of the song: its track, above the sheet too.
            .onChange(of: model.talkMark) { _, mark in
                guard let track = trackIDs.first(where: { mark?.tracks.contains($0) == true }) else { return }
                withAnimation(SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion)) {
                    reader.scrollTo(track, anchor: UnitPoint(x: 0.5, y: 0.25))
                }
            }
            .onChange(of: model.chat.meeting) { _, now in
                guard now == nil else { return }
                withAnimation(SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion)) {
                    reader.scrollTo(Self.top, anchor: .top)
                }
            }
        }
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Bool.self) { geo in
            geo.contentOffset.y + geo.contentInsets.top > (isShort ? 80 : SaudadeSize.Phone.band) - SaudadeSize.Phone.bandCompact
        } action: { _, collapsed in
            withAnimation(SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion)) {
                bandCollapsed = collapsed
            }
        }
        .overlay(alignment: .top) {
            if bandCollapsed {
                PhoneStyleBand(model: model, compact: true, onTitle: startRename, onMeta: { sheet = .nextTake },
                               onImage: { model.perform($0, choosing: $choosingImage) })
                    .transition(.opacity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PhoneTransport(model: model, onMixer: model.openMixer, onVersions: { sheet = .versions })
                .padding(.horizontal, SaudadeSpace.s16)
                .padding(.bottom, SaudadeSpace.s4)
        }
        .background {
            // The band's colour behind the nav bar and above the band when pulled down.
            VStack(spacing: 0) {
                style.band.frame(height: 360)
                Color.canvas
            }
            .ignoresSafeArea()
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom }) {
            height = $0
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .navigationTitle(model.project.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .modifier(BandToolbarScheme(onDarkBand: style == .lofi || colorScheme == .dark))
        .sheet(item: $sheet) { sheetContent($0) }
        .songImagePicker(model: model, isChoosing: $choosingImage)
        .navigationDestination(isPresented: rollIsOpen) {
            if let track = model.editingTrack {
                PhonePianoRollView(model: model, track: track)
            }
        }
        .navigationDestination(isPresented: mixerIsOpen) { PhoneMixerView(model: model) }
        .alert("Rename", isPresented: $renaming) {
            TextField("Name", text: $draftName)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { model.rename(to: draftName) }
        }
        .onChange(of: model.phase) { old, new in
            switch (old, new) {
            case (.generating, .idle): PhoneHaptics.success()
            case (_, .failed): PhoneHaptics.error()
            default: break
            }
        }
        // Also on appear: the request can come before this screen is up.
        .task(id: model.opensTalk) {
            guard model.opensTalk else { return }
            // After the roll has popped back to this screen (the tutorial closes it first).
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }   // not wanted any more
            model.opensTalk = false
            sheetDetent = session.onboarding.isRunning ? .large : .medium   // room for the callout
            sheet = .talk
        }
        .onChange(of: sheet) { _, new in
            // Opening the Duo with a sheet up: its panel shows the same thing.
            switch new {
            case .versions: model.inspectorTab = .versions
            case .talk: model.inspectorTab = .talk
            default: break
            }
            if new == nil { sheetDetent = .medium }
            // The tutorial's Talk step is drawn in the sheet; swiped away, the root asks for it back.
            session.onboarding.talkSheetChanged(isOpen: new == .talk)
        }
        // A Band Meeting is held with the song in sight above the sheet.
        .onChange(of: model.chat.meeting) { _, now in if now != nil { sheetDetent = .medium } }
        .onDisappear { session.onboarding.talkSheetChanged(isOpen: false) }
        // The tutorial's last card is drawn over this screen, not over a sheet.
        .onChange(of: session.onboarding.step) { _, new in
            if new == .yours, sheet == .talk { sheet = nil }
        }
        .onChange(of: model.status) { _, new in
            if case .offline = new { PhoneHaptics.warning() }
        }
        .onAppear {
            if let i = CommandLine.arguments.firstIndex(of: "--phone-sheet"), CommandLine.arguments.count > i + 1 {
                // `--phone-sheet mixer|versions|export|track|next` opens a sheet (or the Mixer), for screenshot checks.
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    switch CommandLine.arguments[i + 1] {
                    case "mixer": model.openMixer()
                    case "versions": sheet = .versions
                    case "export": sheet = .export
                    case "track": sheet = .track(.piano)
                    case "next": sheet = .nextTake
                    case "talk": sheet = .talk
                    default: break
                    }
                }
            }
            if CommandLine.arguments.contains("--phone-play") { model.togglePlay() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .lfbExport)) { _ in
            if model.project.hasGenerated { sheet = .export }
        }
        .onExportRequest(model) { sheet = .export }
        .saudadeStyle(model.project.style)
    }

    private func startRename() { draftName = model.project.name; renaming = true }

    // MARK: Cards

    private var cards: some View {
        VStack(spacing: SaudadeSpace.s8) {
            ForEach(trackIDs) { id in
                PhoneTrackCard(model: model, id: id, isShort: isShort,
                               isSelected: sheet == .track(id),
                               onOpenTrack: { sheet = .track(id) })
                    .id(id)
            }
        }
        .padding(.horizontal, SaudadeSpace.s16)
        // While Talk or a Band Meeting is open the last lanes can rise above the sheet too.
        .padding(.bottom, model.chat.meeting == nil && sheet != .talk ? SaudadeSpace.s16 : height / 2)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) { Text(verbatim: "").accessibilityHidden(true) }
        // The character, between Back and Undo: writes while the song is written, nods along while it plays.
        ToolbarItem(placement: .topBarLeading) {
            SongCharacter(model: model)
                .frame(width: 54, height: 44)
                .padding(.leading, isNarrow ? 0 : SaudadeSpace.s20)
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .topBarTrailing) {
            Button { sheet = .talk } label: { Image(systemName: model.chat.currentNote == nil ? "bubble.left.and.text.bubble.right" : "bubble.left.and.text.bubble.right.fill") }
                .disabled(!model.project.hasGenerated)
                .accessibilityLabel(model.chat.currentNote == nil ? Text("Talk") : Text("Talk, the band left a note"))
                .accessibilityHint("Change the song by asking in your own words")
                .accessibilityIdentifier("talk-open")
        }
        if !isNarrow {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: model.undo) { Image(systemName: "arrow.uturn.backward") }
                    .disabled(!model.canUndo || model.isGenerating)
                    .accessibilityLabel(model.undoTitle.map { L("Undo \($0)") } ?? L("Undo"))
                    .accessibilityIdentifier("undo")
            }
        }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        if model.isTakeUnderWay {
            // Two glyphs in the room New Take had: line up another, and Stop, always in reach
            // (the status line under the band scrolls away).
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: queueTake) { Image(systemName: "text.line.last.and.arrowtriangle.forward") }
                    .disabled(!model.canAskForTake)
                    .accessibilityLabel(queueLabel)
                    .accessibilityHint("Starts when the ones before it are done")
                    .accessibilityIdentifier("generate")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: model.cancelGenerate) {
                    Image(systemName: "stop.fill").foregroundStyle(style.onBandAction)
                }
                .modifier(BandActionStyle(style: style, isPainted: isShort))
                .accessibilityLabel(model.isGenerating ? L("Stop") : L("Leave the Line"))
                .accessibilityHint(model.isGenerating ? L("Stops writing. Your current take stays.") : "")
                .accessibilityIdentifier("generate-stop")
            }
            .sharedBackgroundVisibility(isShort ? .hidden : .automatic)
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                Button { model.generate() } label: {
                    Text(model.project.hasGenerated ? L("New Take") : L("Generate"))
                        .fontWeight(.semibold)
                        .foregroundStyle(style.onBandAction)
                }
                .modifier(BandActionStyle(style: style, isPainted: isShort))
                .disabled(!model.canAskForTake)
                .accessibilityLabel(model.project.hasGenerated ? L("Generate New Take") : L("Generate"))
                .accessibilityHint(model.writingBlocker ?? (model.lockedTracks.isEmpty ? L("Writes a new take of every track")
                                   : L("Writes a new take around the locked tracks")))
                .accessibilityIdentifier("generate")
            }
            .sharedBackgroundVisibility(isShort ? .hidden : .automatic)
        }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) { moreMenu }
    }

    private func queueTake() {
        model.generate()
        PhoneHaptics.light()
    }

    private var queueLabel: String {
        model.queuedTakes > 0 ? L("Queue Another Take (\(model.queuedTakes) waiting)") : L("Queue Another Take")
    }

    private var moreMenu: some View {
        Menu {
            if model.isTakeUnderWay {
                Button(queueLabel, systemImage: "text.line.last.and.arrowtriangle.forward", action: queueTake)
                    .disabled(!model.canAskForTake)
            }
            Button("Next Take…", systemImage: "dial.medium") { sheet = .nextTake }
                .accessibilityIdentifier("next-take")
            Button("Extend", systemImage: "arrow.right.to.line") { model.extend() }
                .disabled(!model.project.hasGenerated || !model.canExtend || model.status != .ready || model.isGeneratorBusy || model.writingBlocker != nil)
                .accessibilityIdentifier("extend")
            Button("Export…", systemImage: "square.and.arrow.up") { sheet = .export }
                .disabled(!model.project.hasGenerated || model.isGenerating)
            Divider()
            if isNarrow {
                Button(model.undoTitle.map { L("Undo \($0)") } ?? L("Undo"), systemImage: "arrow.uturn.backward",
                       action: model.undo)
                    .disabled(!model.canUndo || model.isGenerating)
                    .accessibilityIdentifier("undo")
            }
            Button("Redo", systemImage: "arrow.uturn.forward", action: model.redo)
                .disabled(!model.canRedo || model.isGenerating)
            Button("Rename", systemImage: "pencil", action: startRename)
            Button("Duplicate", systemImage: "plus.square.on.square") { session.open(store.duplicate(model.project)) }
            Button("Copy Seed", systemImage: "doc.on.doc", action: model.copySeedToPasteboard)
                .disabled(model.displaySeed == nil)
            if model.canChangeTracks && !model.addableTracks.isEmpty {
                Button("Add Tracks…", systemImage: "plus") { sheet = .addTracks }
                    .disabled(model.writingBlocker != nil)
            }
            Menu("Picture", systemImage: "photo") {
                SongImageMenuItems(hasPicture: model.hasPicture) {
                    model.perform($0, choosing: $choosingImage)
                }
            }
            if HapticSupport.isAvailable {
                Toggle("Haptic Beat", systemImage: "hand.tap", isOn: $hapticBeat)
            }
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) {
                session.delete(model.project.id)
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("more")
    }

    // MARK: Sheets and the roll

    @ViewBuilder private func sheetContent(_ which: PhoneSheet) -> some View {
        Group {
            switch which {
            case .track(let id):
                PhoneTrackSheet(model: model, id: id, onEditNotes: {
                    sheet = nil
                    Task { try? await Task.sleep(for: .milliseconds(350)); model.openEditor(for: id) }
                })
            case .versions: PhoneVersionsSheet(model: model)
            case .export: PhoneExportSheet(model: model)
            case .log: PhoneLogSheet(model: model)
            case .nextTake: PhoneNextTakeSheet(model: model)
            case .talk:
                // A sheet is its own presentation: the tutorial's Talk step points in here.
                PhoneSheetScaffold(title: L("Talk")) { TalkView(model: model) }
                    .onboardingHost(session.onboarding, cards: false)
            case .addTracks:
                PhoneSheetScaffold(title: L("Add Tracks")) {
                    ScrollView { AddTracksPicker(model: model, showsTitle: false) { sheet = nil } }
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $sheetDetent)
        .presentationDragIndicator(.visible)
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .saudadeStyle(model.project.style)
    }

    private var mixerIsOpen: Binding<Bool> {
        Binding(get: { model.isMixerOpen }, set: { if !$0 { model.closeMixer() } })
    }

    private var rollIsOpen: Binding<Bool> {
        Binding(get: { model.isPianoRollOpen },
                set: { if !$0 && model.isPianoRollOpen { model.closeEditor() } })
    }
}

/// New Take and Stop, always on the band: the system's tinted glass. On the closed Duo the bar's
/// glass follows the appearance and deepens the tint, so there the capsule is painted.
private struct BandActionStyle: ViewModifier {
    let style: SaudadeStyle
    let isPainted: Bool

    func body(content: Content) -> some View {
        if isPainted {
            content.buttonStyle(Painted(fill: style.bandAction))
        } else {
            content.buttonStyle(.glassProminent).tint(style.bandAction)
        }
    }

    private struct Painted: ButtonStyle {
        let fill: Color
        @Environment(\.isEnabled) private var isEnabled
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .padding(.horizontal, SaudadeSpace.s16)
                .frame(minWidth: SaudadeSize.Phone.hit, minHeight: SaudadeSize.Phone.hit)
                .background(fill, in: Capsule())
                .contentShape(Capsule())
                .opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.8 : 1)
        }
    }
}

/// The bar's icons match the band they float on. On the closed Duo the bar stands beside the
/// song instead, over the canvas, and follows the appearance.
struct BandToolbarScheme: ViewModifier {
    let onDarkBand: Bool

    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            BesideOrAbove(onDarkBand: onDarkBand, content: content)
        } else {
            content.toolbarColorScheme(onDarkBand ? .dark : .light, for: .navigationBar)
        }
    }

    @available(iOS 27.1, *)
    private struct BesideOrAbove: View {
        let onDarkBand: Bool
        let content: Content
        @Environment(\.toolbarVerticalEdge) private var edge
        var body: some View {
            content.toolbarColorScheme(edge != nil ? nil : onDarkBand ? .dark : .light, for: .navigationBar)
        }
    }
}

// MARK: - StyleBand

/// The StyleBand on iPhone (components/StyleBand): 148 pt with the 88 pt sleeve, the liner-note
/// line and the title in `display-xl` (30); 52 pt compact with a small sleeve and the title in
/// `display-s`. At accessibility sizes the title wraps to two lines and the band grows. The
/// band's actions are in the toolbar. Tap the title to rename; tap the meta line for Next Take.
struct PhoneStyleBand: View {
    @Bindable var model: ProjectViewModel
    let compact: Bool
    /// The closed Duo: a smaller sleeve, so more of the song shows.
    var isShort = false
    var onTitle: () -> Void
    var onMeta: () -> Void
    var onImage: (SongImageAction) -> Void = { _ in }
    @Environment(\.dynamicTypeSize) private var typeSize
    private var style: SaudadeStyle { SaudadeStyle(model.project.style) }

    var body: some View {
        Group {
            if compact { compactBand } else { fullBand }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { style.band.ignoresSafeArea(edges: .top) }
        .saudadeStyle(style)
        .animation(SaudadeMotion.themeAnimation, value: style)
    }

    /// At accessibility sizes the sleeve sits above the text, so the meta line and name get the
    /// full width and wrap instead of truncating.
    private var fullBand: some View {
        let sleeve = isShort ? 64 : SaudadeSize.Phone.sleeve
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: SaudadeSpace.s12))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: SaudadeSpace.s16))
        return layout {
            Menu {
                SongImageMenuItems(hasPicture: model.hasPicture, perform: onImage)
            } label: {
                SongSleeve(style: style, image: model.picture)
                    .frame(width: sleeve, height: sleeve)
                    .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.sleeve, style: .continuous))
                    .saudadeShadow(.sleeve, cornerRadius: SaudadeRadius.sleeve)
                    .editablePictureBadge(sleeveSize: sleeve)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Song picture")
            .accessibilityHint("Changes or removes the song's picture")
            VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                Button(action: onMeta) {
                    Text(meta).saudadeFont(.meta).foregroundStyle(style.bandInk2)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2).multilineTextAlignment(.leading)
                        .frame(minHeight: 28, alignment: .bottomLeading)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(metaSpoken)
                .accessibilityHint("Shows the settings for the next take")
                .accessibilityIdentifier("project-subtitle")
                Button(action: onTitle) {
                    Text(model.project.name).saudadeFont(.displayXL).foregroundStyle(style.bandInk)
                        .lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHint("Renames the song")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, SaudadeSpace.s16)
        .padding(.top, isShort ? SaudadeSpace.s4 : SaudadeSpace.s16)
        .padding(.bottom, isShort ? SaudadeSpace.s12 : SaudadeSpace.s16)
        .frame(minHeight: isShort ? 0 : SaudadeSize.Phone.band, alignment: .bottom)
    }

    private var compactBand: some View {
        HStack(spacing: SaudadeSpace.s12) {
            RecordDisc(style: style)
                .frame(width: 32, height: 32)
            Button(action: onTitle) {
                Text(model.project.name).saudadeFont(.displayS).foregroundStyle(style.bandInk).lineLimit(1)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: SaudadeSpace.s8)
            Button(action: onMeta) {
                Text(compactMeta).saudadeFont(.meta).foregroundStyle(style.bandInk2).lineLimit(1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(metaSpoken)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, SaudadeSpace.s16)
        .frame(minHeight: SaudadeSize.Phone.bandCompact)
    }

    private var keyName: String? { model.displayedKey.map { MusicKey.display($0) } }
    private var bpm: Int? { (model.project.tempo ?? model.displayedTempo).map { Int($0.rounded()) } }

    /// `STYLE · KEY · BPM · LENGTH · TAKE` (README › Content and copy).
    private var meta: String {
        var parts = [model.project.style.title]
        if let keyName { parts.append(keyName) }
        if let bpm { parts.append(L("\(bpm) BPM")) }
        parts.append(formatTimecode(model.duration > 0 ? model.duration : model.project.lengthSeconds))
        if let n = model.project.current?.number { parts.append(L("Take \(n)")) }
        return parts.joined(separator: " · ")
    }

    private var compactMeta: String {
        var parts: [String] = []
        if let bpm { parts.append(L("\(bpm) BPM")) }
        parts.append(formatTimecode(model.duration > 0 ? model.duration : model.project.lengthSeconds))
        return parts.joined(separator: " · ")
    }

    private var metaSpoken: String { meta.replacingOccurrences(of: " · ", with: ", ") }
}

// MARK: - Status

/// Status is quiet when things work (README › Content and copy): no "Generator ready". A line on
/// the canvas under the band, only for Starting…, Offline, a whole-song failure, a take being
/// written or an older version being played. Glyph and words, never colour alone.
struct PhoneStatusLine: View {
    @Bindable var model: ProjectViewModel
    var showsListening = true
    var onDetails: () -> Void

    var body: some View {
        Group {
            switch model.status {
            case .starting:
                StatusBanner(.neutral, "Starting…")
            case .loadingModel:
                StatusBanner(.neutral, "Getting the model ready…")
            case .offline(let reason):
                OfflineBanner(reason: reason,
                              onRestart: { Task { try? await model.generator.restart() } },
                              onShowLog: onDetails)
            case .ready where model.isQueued && !model.isGenerating:
                StatusBanner(.neutral, Text(verbatim: ProjectViewModel.WritingState.inLine(model.queuePosition).label),
                             action: .init("Leave the Line", perform: model.cancelGenerate)) {
                    Text("Another song is being written. This one starts as soon as it is done.")
                        .saudadeFont(.caption).foregroundStyle(Color.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("queued-banner")
            case .ready:
                switch model.phase {
                case .generating(let startedAt, _):
                    TimelineView(.periodic(from: startedAt, by: 1)) { timeline in
                        let elapsed = max(Int(timeline.date.timeIntervalSince(startedAt)), 0)
                        StatusBanner(.working, model.writtenUpTo.map { Text("Writing… \(formatTimecode($0)) of \(formatTimecode(model.duration))").monospacedDigit() }
                                               ?? Text("Writing a new take · \(elapsed) s").monospacedDigit(),
                                     action: .init("Stop", perform: model.cancelGenerate)) {
                            if model.queuedTakes > 0 {
                                Text(model.queuedTakes == 1 ? L("1 more take in line") : L("\(model.queuedTakes) more takes in line"))
                                    .saudadeFont(.caption).foregroundStyle(Color.ink2)
                            }
                        }
                    }
                    .accessibilityIdentifier("generating-banner")
                case .failed(let message, let detail, let scope) where scope == nil:
                    StatusBanner(.failure, Text(message),
                                 action: .init("Try Again", perform: model.retry),
                                 secondaryAction: detail != nil ? .init("Details", perform: onDetails) : nil)
                default:
                    listening
                }
            }
        }
    }

    @ViewBuilder private var listening: some View {
        if showsListening, model.isListeningToPastVersion, let version = model.listeningVersion {
            line {
                Image(systemName: "headphones").foregroundStyle(.ink2)
            } text: {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Listening to version \(version.number)")
                    if let reason = model.mixBlocker {
                        Text(verbatim: reason).saudadeFont(.caption).foregroundStyle(.ink2)
                    }
                }
            } actions: {
                Button("Back", action: model.backToCurrentVersion)
                    .accessibilityLabel("Back to Current")
                Button("Restore", action: model.restoreListeningVersion).fontWeight(.semibold)
            }
        }
    }

    private func line<Icon: View, Label: View, Actions: View>(
        @ViewBuilder icon: () -> Icon, @ViewBuilder text: () -> Label,
        @ViewBuilder actions: () -> Actions = { EmptyView() }) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: SaudadeSpace.s8) {
                icon()
                text().foregroundStyle(.ink).lineLimit(2)
                Spacer(minLength: SaudadeSpace.s4)
                HStack(spacing: SaudadeSpace.s4) { actions() }.buttonStyle(.saudadePlain).fixedSize()
            }
            VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                HStack(spacing: SaudadeSpace.s8) {
                    icon()
                    text().foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: SaudadeSpace.s4) { actions() }.buttonStyle(.saudadePlain)
            }
        }
        .saudadeFont(.label)
        .padding(.horizontal, SaudadeSpace.s16)
        .padding(.vertical, SaudadeSpace.s4)
        .frame(minHeight: SaudadeSize.Phone.hit)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline) }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Ruler

/// Time labels above the cards, aligned with the lanes (`ruler`, `ink-3`; hidden at
/// accessibility sizes). 0:00 sits at the left edge, the others are centred on their time.
struct PhoneRuler: View {
    let duration: Double
    var body: some View {
        GeometryReader { geo in
            let step = phoneLabelStep(for: duration)
            let count = Int(duration / step)
            ForEach(0...max(count, 0), id: \.self) { i in
                let t = Double(i) * step
                if t < duration - step * 0.3 || i == 0 {
                    Text(formatTimecode(t)).font(.saudade(.ruler)).monospacedDigit()
                        .foregroundStyle(.ink3)
                        .fixedSize()
                        .position(x: i == 0 ? 12 : CGFloat(t / max(duration, 1)) * geo.size.width,
                                  y: geo.size.height / 2)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
#endif
