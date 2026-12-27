#if os(iOS)
import SwiftUI

/// The project on the open iPhone Duo, in the two poses its fold divides:
///
/// - **Book** (fold vertical, flat or half folded): the band across the top, then the song (the
///   iPhone's track cards and transport) on the left page and `DuoPanel` on the right.
/// - **Laptop** (fold horizontal, flat or half folded): band and lanes stand above the fold; the
///   transport and the same panel lie under it, where the hands are.
///
/// Every pose has the same controls. Nothing here owns song state, so folding, opening and
/// closing carry everything across.
struct DuoProjectView: View {
    @Bindable var model: ProjectViewModel
    let isLaptop: Bool
    @Environment(AppSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme
    @State private var showExport = false
    @State private var showLog = false
    @State private var showAddTracks = false
    @State private var renaming = false
    @State private var draftName = ""
    @State private var choosingImage = false
    @State private var openTrack: TrackID?
    @AppStorage("lfb.hapticBeat") private var hapticBeat = false

    private var style: SaudadeStyle { SaudadeStyle(model.project.style) }
    private var trackIDs: [TrackID] { model.displayedSnapshot?.trackIDs ?? TrackID.core }

    var body: some View {
        VStack(spacing: 0) {
            band
            if isLaptop {
                DuoPages(axis: .horizontal) {
                    song
                } second: {
                    VStack(spacing: SaudadeSpace.s8) {
                        transport
                        DuoPanel(model: model, isWide: true)
                    }
                    .padding(.horizontal, SaudadeSpace.s16)
                }
            } else {
                DuoPages(axis: .vertical) {
                    VStack(spacing: SaudadeSpace.s8) {
                        song
                        transport.padding(.leading, SaudadeSpace.s16)
                    }
                } second: {
                    DuoPanel(model: model)
                        .padding(.top, SaudadeSpace.s12)
                }
            }
        }
        .background(Color.canvas.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar { toolbar }
        .modifier(BandToolbarScheme(onDarkBand: style == .lofi || colorScheme == .dark))
        .focusedSceneValue(\.projectModel, model)
        .onReceive(NotificationCenter.default.publisher(for: .lfbExport)) { _ in
            if model.displayedSnapshot != nil { showExport = true }
        }
        .onExportRequest(model) { showExport = true }
        // Talk is a tab here, already picked by whoever asked: nothing left to open.
        .onChange(of: model.opensTalk, initial: true) { _, opens in if opens { model.opensTalk = false } }
        .sheet(isPresented: $showExport) { PadExportSheet(model: model) }
        .sheet(isPresented: $showLog) { PadLogSheet(log: model.generator.fullLog) }
        .sheet(isPresented: $showAddTracks) {
            PhoneSheetScaffold(title: L("Add Tracks")) {
                ScrollView { AddTracksPicker(model: model, showsTitle: false) { showAddTracks = false } }
            }
        }
        .songImagePicker(model: model, isChoosing: $choosingImage)
        .alert("Rename Project", isPresented: $renaming) {
            TextField("Name", text: $draftName)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { model.rename(to: draftName) }
        }
        .saudadeStyle(model.project.style)
    }

    // MARK: Band

    /// The title on one page and the actions on the other, so neither lies in the fold.
    private var band: some View {
        Group {
            if isLaptop {
                HStack(spacing: SaudadeSpace.s16) {
                    identity(sleeve: 44)
                    bandActions
                }
                .padding(.horizontal, SaudadeSpace.s16)
                .padding(.bottom, SaudadeSpace.s12)
            } else {
                DuoPages(axis: .vertical) {
                    identity(sleeve: 72).padding(.leading, SaudadeSpace.s16)
                } second: {
                    HStack(spacing: SaudadeSpace.s8) {
                        SongCharacter(model: model).frame(width: 76, height: 76)
                        Spacer(minLength: 0)
                        bandActions
                    }
                }
                .frame(height: 96)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .foregroundStyle(style.bandInk)
        .background { style.band.ignoresSafeArea(edges: [.top, .horizontal]) }
        .animation(SaudadeMotion.themeAnimation, value: style)
        .accessibilityElement(children: .contain)
    }

    private func identity(sleeve: CGFloat) -> some View {
        HStack(spacing: SaudadeSpace.s12) {
            Menu {
                SongImageMenuItems(hasPicture: model.hasPicture) { model.perform($0, choosing: $choosingImage) }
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
                Text(verbatim: model.bandMeta).saudadeFont(.meta).foregroundStyle(style.bandInk2)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .accessibilityIdentifier("project-subtitle")
                Button(action: startRename) {
                    Text(verbatim: model.project.name).saudadeFont(isLaptop ? .displayS : .displayXL)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Renames the song")
                .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
        }
    }

    private var bandActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: SaudadeSpace.s8) { BandActions(model: model) }.fixedSize()
            HStack(spacing: SaudadeSpace.s8) { BandActions(model: model) }.fixedSize()
                .environment(\.bandActionsIconOnly, true)
        }
    }

    // MARK: Song

    /// The track cards, or the Mixer's channels in their place; the panel stays beside them.
    private var song: some View {
        VStack(spacing: 0) {
            PhoneStatusLine(model: model, onDetails: { showLog = true })
            if SaudadeTextStyle.showsRuler(at: typeSize), !isLaptop, !model.isMixerOpen {
                PhoneRuler(duration: model.duration)
                    .padding(.leading, SaudadeSpace.s16)
                    .frame(height: SaudadeSize.ruler)
            } else {
                Spacer().frame(height: SaudadeSpace.s8)
            }
            GeometryReader { geo in
                ScrollView {
                    if model.isMixerOpen {
                        MixerRows(model: model, onSongMix: model.showSongMix)
                            .padding(.leading, isLaptop ? 0 : SaudadeSpace.s16)
                    } else {
                        VStack(spacing: SaudadeSpace.s8) {
                            ForEach(trackIDs) { card($0, height: geo.size.height) }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
            }
        }
        .padding(.leading, isLaptop ? SaudadeSpace.s16 : 0)
        .padding(.trailing, isLaptop ? SaudadeSpace.s16 : 0)
    }

    /// The cards share the page's height; past what fits (added tracks, large text) they scroll.
    private func card(_ id: TrackID, height: CGFloat) -> some View {
        let count = CGFloat(trackIDs.count)
        let each = (height - SaudadeSpace.s8 * (count - 1)) / count
        let header = isLaptop ? 0 : SaudadeSize.Phone.trackCardHeader
        return PhoneTrackCard(model: model, id: id, isShort: true,
                              isRow: isLaptop && !typeSize.isAccessibilitySize,
                              fittedLane: min(max(each - header, isLaptop ? 48 : 28), SaudadeSize.Phone.trackCardLane),
                              isSelected: openTrack == id || (model.isPianoRollOpen && model.editingTrack == id),
                              onOpenTrack: { openTrack = id })
            .padding(.leading, isLaptop ? 0 : SaudadeSpace.s16)
            .popover(isPresented: Binding(get: { openTrack == id }, set: { if !$0, openTrack == id { openTrack = nil } })) {
                PhoneTrackSheet(model: model, id: id, onEditNotes: {
                    openTrack = nil
                    model.openEditor(for: id)
                })
                .frame(width: 360, height: 480)
                .saudadeStyle(model.project.style)
            }
    }

    /// Sound and Versions are tabs of the panel, always in sight: the transport doesn't repeat
    /// them. Its Mixer button swaps the cards for the channels and back.
    private var transport: some View {
        PhoneTransport(model: model, onMixer: { model.isMixerOpen ? model.closeMixer() : model.openMixer() })
    }

    // MARK: Toolbar

    private func startRename() { draftName = model.project.name; renaming = true }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button(action: model.undo) { Label("Undo", systemImage: "arrow.uturn.backward") }
                .disabled(!model.canUndo || model.isGenerating)
                .accessibilityLabel(model.undoTitle.map { L("Undo \($0)") } ?? L("Undo"))
                .accessibilityIdentifier("undo")
            Button(action: model.redo) { Label("Redo", systemImage: "arrow.uturn.forward") }
                .disabled(!model.canRedo || model.isGenerating)
                .accessibilityLabel(model.redoTitle.map { L("Redo \($0)") } ?? L("Redo"))
            Button { showExport = true } label: { Label("Export", systemImage: "square.and.arrow.up") }
                .disabled(model.displayedSnapshot == nil || model.isGenerating)
                .accessibilityIdentifier("export")
            Menu {
                if model.canChangeTracks && !model.addableTracks.isEmpty {
                    Button("Add Tracks…", systemImage: "plus") { showAddTracks = true }
                        .disabled(model.writingBlocker != nil)
                }
                Button("Rename", systemImage: "pencil", action: startRename)
                Button("Duplicate", systemImage: "plus.square.on.square") {
                    session.open(session.store.duplicate(model.project))
                }
                Button("Copy Seed", systemImage: "doc.on.doc", action: model.copySeedToPasteboard)
                    .disabled(model.displaySeed == nil)
                if HapticSupport.isAvailable {
                    Toggle("Haptic Beat", systemImage: "hand.tap", isOn: $hapticBeat)
                }
                Divider()
                Button("Delete", systemImage: "trash", role: .destructive) { session.delete(model.project.id) }
            } label: { Label("More", systemImage: "ellipsis") }
                .accessibilityIdentifier("more")
        }
    }
}
#endif
