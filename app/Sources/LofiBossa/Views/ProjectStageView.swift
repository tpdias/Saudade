import SwiftUI

/// The Project screen on the Mac (README "Project screen"): StyleBand, ruler, track rows (or
/// compact rows and the piano roll or the Mixer), transport. The band carries the title, so the window
/// toolbar hides its own and floats over the band. The iPad shows the same `ProjectScreen`.
struct ProjectStageView: View {
    @Bindable var model: ProjectViewModel
    @Binding var showInspector: Bool
    @State private var showExportSheet = false
    @State private var renaming = false
    @State private var draftName = ""

    private var snapshot: SongSnapshot? { model.displayedSnapshot }

    var body: some View {
        ProjectScreen(model: model, metrics: .mac,
                      onRename: { draftName = model.project.name; renaming = true },
                      onShowLog: showLog)
            // Take the height the window offers, never demand more. The split view asks for the
            // minimum height at almost no width, where a banner's message (it wraps, never
            // truncates) is one letter a line: with a banner up, the screen came out three
            // windows tall, its title and transport off the edges.
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .sheet(isPresented: $showExportSheet) { ExportSheetView(model: model) }
            .alert("Rename Song", isPresented: $renaming) {
                TextField("Name", text: $draftName)
                Button("Cancel", role: .cancel) {}
                Button("Rename") { model.rename(to: draftName) }
            }
            .focusedSceneValue(\.projectModel, model)   // lets the menu bar act on this project
            .navigationTitle(model.project.name)
            .modifier(HiddenToolbarBackground())
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    // ⌘Z / ⇧⌘Z live in the Edit menu (AppCommands), which can also name what it undoes.
                    Button(action: model.undo) { Image(systemName: "arrow.uturn.backward") }
                        .disabled(!model.canUndo).help(model.undoTitle.map { L("Undo \($0) (⌘Z)") } ?? L("Undo (⌘Z)"))
                        .accessibilityLabel("Undo")
                    Button(action: model.redo) { Image(systemName: "arrow.uturn.forward") }
                        .disabled(!model.canRedo).help(model.redoTitle.map { L("Redo \($0) (⇧⌘Z)") } ?? L("Redo (⇧⌘Z)"))
                        .accessibilityLabel("Redo")
                    Button { showExportSheet = true } label: { Label("Export", systemImage: "square.and.arrow.up") }
                        .disabled(snapshot == nil).help("Export… (⌘E)")
                    InspectorToggleButton(isShown: $showInspector)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .lfbExport)) { _ in
                if snapshot != nil { showExportSheet = true }
            }
            .onExportRequest(model) { showExportSheet = true }
    }

    private func showLog() {
        #if os(macOS)
        let panel = NSAlert()
        panel.messageText = "Generator Log"
        panel.informativeText = model.generator.fullLog.isEmpty ? L("No output yet.") : model.generator.fullLog
        panel.addButton(withTitle: L("Copy"))
        panel.addButton(withTitle: "OK")
        if panel.runModal() == .alertFirstButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(model.generator.fullLog, forType: .string)
        }
        #endif
    }
}

/// The window toolbar floats over the band: its background is hidden where the system allows.
private struct HiddenToolbarBackground: ViewModifier {
    func body(content: Content) -> some View {
        #if os(macOS)
        // The window title would sit on the band in the system's black (unreadable on the
        // dark Lo-Fi band); the band's own big title already names the song. The title is
        // still the window's name (Window menu, Mission Control).
        content.toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .toolbar(removing: .title)
        #else
        content.toolbarBackground(.hidden, for: .navigationBar)
        #endif
    }
}

// MARK: - The screen (Mac and iPad)

/// Band, banners, stage and transport, shared by the Mac and the iPad. The band compacts to
/// 56 pt when the screen is short, or the piano roll or the Mixer is open.
struct ProjectScreen: View {
    @Bindable var model: ProjectViewModel
    var metrics: StageMetrics = .current
    var onRename: () -> Void = {}
    var onShowLog: () -> Void = {}
    @State private var height: CGFloat = 800
    @State private var choosingImage = false

    private var snapshot: SongSnapshot? { model.displayedSnapshot }
    private var bandCompact: Bool { model.isPianoRollOpen || model.isMixerOpen || height < SaudadeSize.bandCollapseBelowHeight - 52 }

    var body: some View {
        VStack(spacing: 0) {
            StyleBand(title: model.project.name, meta: model.bandMeta, compactMeta: model.bandMetaCompact,
                      isCompact: bandCompact, onRename: onRename,
                      sleeveImage: model.picture, hasOwnPicture: model.hasPicture,
                      onImage: { model.perform($0, choosing: $choosingImage) }) {
                BandActions(model: model)
            }
            .songImagePicker(model: model, isChoosing: $choosingImage)
            // The character, top right of the band above its actions: writes while the song is
            // being written, nods along while it plays. Not on the compact band, where there's no room above the actions.
            .overlay(alignment: .topTrailing) {
                if !bandCompact {
                    SongCharacter(model: model)
                        .frame(height: 84)
                        .padding(.top, SaudadeSpace.s12)
                        .padding(.trailing, SaudadeSpace.contentInset)
                        .transition(.opacity)
                }
            }
            banner
            Group {
                if let snapshot {
                    StageView(model: model, snapshot: snapshot, metrics: metrics)
                } else {
                    EmptyStage(model: model, metrics: metrics)
                }
            }
            .stageAppearance()
            StageTransport(model: model, metrics: metrics)
        }
        .background(alignment: .top) {
            // The band's colour runs up under the (glass) toolbar.
            VStack(spacing: 0) { model.project.style == .lofi ? SaudadeStyle.lofi.band : SaudadeStyle.bossa.band; Color.canvas }
                .ignoresSafeArea()
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
        .saudadeStyle(model.project.style)
    }

    @ViewBuilder private var banner: some View {
        if model.isListeningToPastVersion, let v = model.listeningVersion {
            ListeningBanner(version: v, reason: model.mixBlocker, onBack: model.backToCurrentVersion, onRestore: model.restoreListeningVersion)
        }
        switch model.status {
        case .offline(let reason):
            OfflineBanner(reason: reason, onRestart: { Task { try? await model.generator.restart() } },
                          onShowLog: onShowLog)
        case .ready:
            // A track's failed rewrite too: the lanes here only show the rewrite while it runs.
            if case .failed(let message, let detail, _) = model.phase {
                GenerationErrorBanner(message: message, detail: detail, onRetry: model.retry)
            }
        case .starting, .loadingModel:
            EmptyView()   // the band's meta line and the transport say Starting… / Getting the model ready…
        }
    }
}

/// Up to three band actions: the style switch, Extend, and the one primary, Generate New Take
/// (Stop while writing).
struct BandActions: View {
    /// Optional: the render tests draw this screen without a session.
    @Environment(AppSession.self) private var session: AppSession?
    @Bindable var model: ProjectViewModel
    @Environment(\.bandActionsIconOnly) private var iconOnly

    private var waiting: Bool { !model.status.acceptsJobs || model.writingBlocker != nil }

    /// Why the model can't take a job yet (or the tutorial is showing), or nil.
    private var modelReason: String? {
        if let reason = model.writingBlocker { return reason }
        return switch model.status {
        case .offline: L("The model isn't available on this device.")
        case .starting, .loadingModel: L("The model is getting ready. This works in a moment.")
        case .ready: nil
        }
    }

    /// Why Extend is greyed out (its tooltip then), or nil when it can be used.
    private var extendReason: String? {
        if let modelReason { return modelReason }
        guard let snapshot = model.project.currentSnapshot else { return L("Generate a take first, then extend it.") }
        if model.isGeneratorBusy { return L("Wait for the take being written.") }
        if model.listeningVersionID != nil { return L("Go back to the current version to extend it.") }
        if snapshot.lengthSeconds >= ProjectViewModel.maxSongLength - 1 { return L("The song is already 3:00, the longest it can be.") }
        return nil
    }

    /// Why Generate is greyed out, or nil when it can be used.
    private var generateReason: String? {
        if let modelReason { return modelReason }
        if !model.canGenerate { return L("Every track is locked. Unlock one to write a new take.") }
        if model.isGeneratorBusy && !model.canQueueTake { return L("Wait for the change being written.") }
        return nil
    }

    var body: some View {
        Button { model.extend() } label: { Label("Extend", systemImage: "arrow.right.to.line") }
            .buttonStyle(.saudadeBand())
            .labelStyle(iconOnly ? AnyLabelStyle(IconOnlyLabelStyle()) : AnyLabelStyle(TitleAndIconLabelStyle()))
            .disabled(!model.canExtend || waiting)
            .help(extendReason ?? L("Continue the song for \(Int(ProjectViewModel.extendStep)) more seconds (up to 3:00)"))
            .accessibilityHint(extendReason ?? "")
            .accessibilityIdentifier("extend")
            .accessibilityInputLabels(["Extend", "Continue the song", "Make it longer"])
        if model.isGenerating {
            Button(action: model.cancelGenerate) { Label("Stop", systemImage: "stop.fill") }
                .buttonStyle(.saudadeBand())
                .labelStyle(iconOnly ? AnyLabelStyle(IconOnlyLabelStyle()) : AnyLabelStyle(TitleAndIconLabelStyle()))
                .help("Stop writing; your current take stays")
                .accessibilityIdentifier("generate-stop")
        } else if model.isQueued {
            Button(action: model.cancelGenerate) {
                Label(model.queuePosition.map { L("#\($0) in line") } ?? L("In line"), systemImage: "hourglass")
            }
            .buttonStyle(.saudadeBand())
            .labelStyle(iconOnly ? AnyLabelStyle(IconOnlyLabelStyle()) : AnyLabelStyle(TitleAndIconLabelStyle()))
            .help("Waiting for its turn; click to leave the line.")
            .accessibilityIdentifier("generate-queued")
            .accessibilityLabel(model.queuePosition.map { L("Waiting in line, number \($0). Click to leave the line.") } ?? L("Waiting in line"))
        }
        let lining = model.isGenerating || model.isQueued
        Button(action: model.generate) {
            Label(lining ? (model.queuedTakes > 0 ? L("Queue Another Take (\(model.queuedTakes) waiting)") : L("Queue Another Take"))
                         : (model.project.hasGenerated ? L("Generate New Take") : L("Generate")),
                  systemImage: lining ? "text.line.last.and.arrowtriangle.forward" : "sparkles")
        }
        .buttonStyle(.saudadeBand(primary: !lining))
        .labelStyle(iconOnly && lining ? AnyLabelStyle(IconOnlyLabelStyle()) : AnyLabelStyle(TitleAndIconLabelStyle()))
        // Not during the tutorial: ⌘↩ would write a take under it.
        .keyboardShortcut(session?.onboarding.allowsWriting == false ? nil : KeyboardShortcut(.return, modifiers: .command))
        .disabled(waiting || !model.canGenerate || (model.isGeneratorBusy && !model.canQueueTake))
        .help(generateReason ?? (lining ? L("Line up another take; it starts when the ones before it are done (⌘↩)")
              : model.lockedTracks.isEmpty ? L("Write a new take of every track (⌘↩)")
              : L("Write a new take around the locked tracks (⌘↩)")))
        .accessibilityHint(generateReason ?? "")
        .accessibilityIdentifier("generate")
        .accessibilityInputLabels(["Generate", "Generate new take", "Write music", "Queue another take"])
    }
}

private struct ListeningBanner: View {
    let version: Version
    /// What can't be done meanwhile, and how to.
    let reason: String?
    let onBack: () -> Void
    let onRestore: () -> Void
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        HStack(spacing: SaudadeSpace.s12) {
            Image(systemName: "waveform").foregroundStyle(style.accent)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: SaudadeSpace.s12) {
                    Text("Listening to version \(version.number)").saudadeFont(.headline).foregroundStyle(Color.ink)
                    Text(version.kind.title).saudadeFont(.label).foregroundStyle(Color.ink2).lineLimit(1)
                }
                if let reason {
                    Text(verbatim: reason).saudadeFont(.caption).foregroundStyle(Color.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            Button("Back to Current", action: onBack).buttonStyle(.saudadeSecondary)
            Button("Restore This Version", action: onRestore).buttonStyle(.saudadePrimary)
        }
        .padding(.horizontal, SaudadeSpace.contentInset)
        .padding(.vertical, SaudadeSpace.s8)
        .background(style.wash)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }
}

// MARK: - Empty project

private struct EmptyStage: View {
    @Bindable var model: ProjectViewModel
    let metrics: StageMetrics
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        VStack(spacing: 0) {
            style.ground.frame(height: metrics.ruler)
            ForEach(TrackID.core) { id in
                HStack(spacing: 0) {
                    HStack(spacing: 6) {
                        TrackGlyph(id: id, size: metrics.isTouch ? 22 : 18, onStage: true)
                        Text(id.title).saudadeFont(.headline).foregroundStyle(Color.sgInk)
                        Spacer()
                    }
                    .padding(.horizontal, SaudadeSpace.s12)
                    .frame(width: metrics.tagWidth, alignment: .leading)
                    Rectangle().fill(Color.sgLine).frame(width: 1)
                    ZStack {
                        style.ground
                        if model.isGenerating {
                            WritingWave(color: id.sgNoteColor, startedAt: model.writeStartedAt)
                        }
                        // Waiting for the model on an empty song; a song already there (the
                        // tutorial's) isn't drawn as being written.
                        if model.isGenerating || (model.status == .starting && model.project.currentSnapshot == nil) {
                            WriteHead(startedAt: model.writeStartedAt)
                        }
                    }
                    .clipped()
                }
                .frame(minHeight: metrics.laneMin)
                .overlay(alignment: .bottom) { Rectangle().fill(Color.sgLine).frame(height: 1) }
            }
        }
        .background(style.ground)
        .overlay {
            if model.isQueued {
                QueueCard(position: model.queuePosition)
            } else if !model.isGenerating {
                VStack(spacing: SaudadeSpace.s12) {
                    Text("Nothing written yet").saudadeFont(.displayM).foregroundStyle(Color.sgInk)
                    Text("Generate writes piano, guitar, bass and drums.")
                        .saudadeFont(.body).foregroundStyle(Color.sgInk2)
                }
                .multilineTextAlignment(.center)
                .padding(SaudadeSpace.s24)
            }
        }
    }
}

// MARK: - Ruler, playhead, loop range, track rows

private struct StageView: View {
    @Bindable var model: ProjectViewModel
    let snapshot: SongSnapshot
    let metrics: StageMetrics
    @State private var dragStart: Double?
    @State private var stageSize = CGSize(width: 1000, height: 600)
    @FocusState private var stageFocused: Bool
    @Environment(\.saudadeStyle) private var style
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var duration: Double { max(snapshot.lengthSeconds, 1) }
    private var laneX: CGFloat { metrics.tagWidth + 1 }
    private var window: TimelineWindow { model.timeline }
    private var rulerHeight: CGFloat { SaudadeTextStyle.showsRuler(at: dynamicTypeSize) ? metrics.ruler : 8 }

    /// The rows above the Mixer: how high each is, and all that show.
    private var mixerLanes: (lane: CGFloat, visible: CGFloat) {
        MixerTray.lanes(snapshot.tracks.count, in: stageSize.height - rulerHeight, metrics: metrics)
    }
    /// The playhead ends with the rows, above the piano roll or the Mixer.
    private var overlayHeight: CGFloat? {
        if model.isMixerOpen { return rulerHeight + mixerLanes.visible }
        return model.isPianoRollOpen ? rulerHeight + CGFloat(snapshot.tracks.count) * metrics.laneCompact : nil
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ruler
                    .timelineZoomGestures(model: model, laneX: laneX)
                if model.isPianoRollOpen {
                    VStack(spacing: 0) {
                        ForEach(snapshot.trackIDs) { id in row(id, compact: true, index: 0) }
                    }
                    .timelineZoomGestures(model: model, laneX: laneX)
                    if let track = model.editingTrack {
                        PianoRollView(model: model, track: track).chromeAppearance()
                    }
                } else if model.isMixerOpen {
                    let lanes = mixerLanes
                    ScrollView(.vertical) {
                        VStack(spacing: 0) {
                            ForEach(snapshot.trackIDs) { id in row(id, compact: true, index: 0, laneHeight: lanes.lane) }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: lanes.visible)
                    .timelineZoomGestures(model: model, laneX: laneX)
                    if let id = model.mixerTrack {
                        InstrumentTray(model: model, id: id, metrics: metrics)
                    } else {
                        MixerTray(model: model, snapshot: snapshot, metrics: metrics)
                    }
                } else {
                    Group {
                        if snapshot.tracks.count > 4 {
                            ScrollView(.vertical) { trackRows }
                        } else {
                            trackRows
                        }
                    }
                    .timelineZoomGestures(model: model, laneX: laneX)
                }
            }
            overlay
                .frame(height: overlayHeight, alignment: .top)
        }
        .background(style.ground)
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { stageSize = $0 }
        // Section shortcuts. Handled here, not as Edit-menu key equivalents, because Cut/Copy/Paste
        // there belong to the text fields and must keep working in them.
        .saudadeFocusContainer(stageFocused)
        .focusable()
        .focused($stageFocused)
        .focusEffectDisabled()
        .onKeyPress(phases: .down, action: handleKey)
        .onChange(of: model.sectionSelection) { _, selection in
            if selection != nil { stageFocused = true }
        }
        .onAppear { model.applyLaunchStageZoom() }
    }

    @State private var showAddTracks = false

    private var trackRows: some View {
        VStack(spacing: 0) {
            ForEach(Array(snapshot.trackIDs.enumerated()), id: \.element) { i, id in
                row(id, compact: false, index: i)
                    .zIndex(model.sectionSelection?.track == id ? 1 : 0)
            }
            if model.canChangeTracks && !model.addableTracks.isEmpty {
                Button { showAddTracks = true } label: {
                    Label("Add Tracks", systemImage: "plus")
                        .saudadeFont(.label)
                        .foregroundStyle(Color.sgInk2)
                        .padding(.horizontal, SaudadeSpace.s12)
                        .frame(maxWidth: .infinity, minHeight: metrics.isTouch ? 44 : 32, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showAddTracks, arrowEdge: .bottom) {
                    AddTracksPicker(model: model) { showAddTracks = false }
                        .chromeAppearance()
                }
                .disabled(model.writingBlocker != nil)
                .help(model.writingBlocker ?? L("Add keys, lead or vibes tracks written to fit the song"))
                .accessibilityIdentifier("add-track")
            }
        }
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        let command = press.modifiers.contains(.command)
        let shift = press.modifiers.contains(.shift)
        let beat = snapshot.beatGrid?.beat ?? 0.5
        if !command, press.key == .leftArrow || press.key == .rightArrow {
            let dir: Double = press.key == .rightArrow ? 1 : -1
            if shift, let sel = model.sectionSelection, model.canEditSections {
                model.selectSection(track: sel.track, from: sel.range.lowerBound,
                                    to: max(sel.range.upperBound + dir * ProjectViewModel.sectionGrid, sel.range.lowerBound))
            } else {
                model.nudgePlayhead(by: dir * beat)
            }
            return .handled
        }
        guard model.canEditSections, !model.isMixerOpen else { return .ignored }
        if model.sectionSelection != nil {
            switch press.key {
            case .escape: model.clearSectionSelection(); return .handled
            case .delete, .macDelete, .deleteForward: model.deleteSection(); return .handled
            default: break
            }
        }
        guard command else { return .ignored }
        switch press.characters.lowercased() {
        case "x" where model.sectionSelection != nil: model.cutSection(); return .handled
        case "c" where model.sectionSelection != nil: model.copySection(); return .handled
        case "d" where model.sectionSelection != nil: model.duplicateSection(); return .handled
        case "v" where model.canPasteSection: model.pasteSection(); return .handled
        default: return .ignored
        }
    }

    private func row(_ id: TrackID, compact: Bool, index: Int, laneHeight: CGFloat? = nil) -> some View {
        let beat = snapshot.beatGrid?.beat ?? 0.5
        var metrics = metrics
        if let laneHeight { metrics.laneCompact = laneHeight }
        return TrackRowView(
            track: trackBinding(model, id), duration: duration, window: window, grid: snapshot.beatGrid,
            metrics: metrics,
            soundName: model.shownSound(id) == nil ? nil : model.soundName(id),
            isSelected: model.isPianoRollOpen ? model.editingTrack == id : model.selectedTrack == id,
            isDimmedBySolo: model.isDimmedBySolo(id) || model.isAside(id),
            isRewriting: model.rewritingTrack == id,
            rewritingRange: model.rewritingTrack == id ? model.rewritingRange : nil,
            isGeneratingSong: model.isGenerating,
            writtenUpTo: model.writtenUpTo,
            writeStartedAt: model.writeStartedAt,
            isGeneratorBusy: model.isGeneratorBusy && !model.canQueueRewrite,
            writingBlocker: model.writingBlocker,
            rewriteSlot: model.rewriteSlot(of: id),
            compact: compact,
            mixBlocker: model.mixBlocker,
            editBlocker: model.noteEditBlocker(for: id),
            onSeek: { model.clearSectionSelection(); model.seek(to: $0) },   // a click anywhere else deselects
            onSelect: { model.openEditor(for: id) },
            onFocusTrack: { model.selectTrack(id) },
            // With an instrument's page open, a click on another goes to its page.
            onTapTag: model.mixerTrack == nil ? nil : { model.openInstrument(id) },
            onShapeSound: { model.openInstrument(id) },
            onRewrite: { model.rewrite(id) },
            onCancelRewrite: { if model.rewritingTrack == id { model.cancelRewrite() } else { model.dequeueRewrite(id) } },
            onResetEffects: { model.resetTrackEffects(for: id) },
            onRemove: TrackID.optional.contains(id) && model.canChangeTracks ? { model.removeTrack(id) } : nil,
            onNudgePlayhead: { model.nudgePlayhead(by: Double($0) * beat) },
            sectionSelection: model.sectionSelection?.track == id ? model.sectionSelection?.range : nil,
            talkMark: model.talkMark?.tracks.contains(id) == true ? model.talkMark : nil,
            sectionsEnabled: model.canEditSections,
            canPasteSection: model.canPasteSection,
            sectionBarBelow: index == 0,
            showsSectionLabels: !metrics.isTouch && stageSize.width >= 1000,
            onSelectSection: { model.selectSection(track: id, from: $0, to: $1) },
            onMoveSection: { model.moveSection(by: $0) },
            onSectionAction: { action in
                switch action {
                case .cut: model.cutSection()
                case .copy: model.copySection()
                case .paste: model.pasteSection(onto: id)
                case .delete: model.deleteSection()
                case .duplicate: model.duplicateSection()
                case .useAsLoop: model.useSectionAsLoop()
                case .rewrite: model.rewriteSection()
                case .clear: model.clearSectionSelection()
                }
            }
        )
        .overlay { LaneFlash(isOn: model.flashing.contains(id)) }
    }

    private var ruler: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: laneX)
            GeometryReader { geo in
                Canvas { ctx, size in
                    guard SaudadeTextStyle.showsRuler(at: dynamicTypeSize) else { return }
                    TimelineRuler.drawTicks(&ctx, size: size, duration: duration, window: window, style: metrics.rulerStyle,
                                            grid: snapshot.beatGrid)
                }
                .contentShape(Rectangle())
                .gesture(rangeDrag(width: geo.size.width))
            }
        }
        .frame(height: rulerHeight)
        .background(style.ground)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.sgLineStrong).frame(height: 1) }
        .accessibilityElement()
        .accessibilityLabel("Timeline")
        .accessibilityValue("\(formatTimecode(model.position)) of \(formatTimecode(duration))")
        .accessibilityHint("Drag to set the loop range")
        .accessibilityAdjustableAction { direction in
            model.nudgePlayhead(by: direction == .increment ? 5 : -5)
        }
    }

    private func time(atX x: CGFloat, width: CGFloat) -> Double {
        min(max(window.time(atX: x, width: width, duration: duration), 0), duration)
    }

    private func rangeDrag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { g in
                if dragStart == nil { dragStart = time(atX: g.startLocation.x, width: width) }
                let a = dragStart ?? 0
                let b = time(atX: g.location.x, width: width)
                model.setLoopRange(min(a, b)...max(a, b, min(a, b) + 0.5))
            }
            .onEnded { _ in dragStart = nil }
            .exclusively(before: SpatialTapGesture().onEnded { tap in
                model.tapRuler(at: time(atX: tap.location.x, width: width))
            })
    }

    /// Loop range (a 6 pt glow capsule in the ruler and a faint tint over the lanes) and the
    /// playhead (2 pt with a 10 pt glow halo), mapped through the zoom and kept inside the lanes.
    private var overlay: some View {
        GeometryReader { geo in
            let laneW = max(geo.size.width - laneX, 1)
            ZStack(alignment: .topLeading) {
                if let range = model.loopRange {
                    let w = max(window.width(of: range.upperBound - range.lowerBound, width: laneW, duration: duration), 6)
                    let x = window.x(for: range.lowerBound, width: laneW, duration: duration)
                    Capsule().fill(style.stageGlow.opacity(model.isLoopEnabled ? 1 : 0.45))
                        .frame(width: w, height: 6)
                        .offset(x: x, y: rulerHeight - 8)
                    if model.isLoopEnabled {
                        style.stageGlow.opacity(0.08)
                            .frame(width: w)
                            .padding(.top, rulerHeight)
                            .offset(x: x)
                    }
                }
                let px = window.x(for: min(model.position, duration), width: laneW, duration: duration)
                Rectangle().fill(style.stageGlow.opacity(0.35)).frame(width: 10).blur(radius: 4).offset(x: px - 5)
                Rectangle().fill(Color.sgPlayhead).frame(width: SaudadeStroke.playhead).offset(x: px - 1)
            }
            .frame(width: laneW + 1, alignment: .topLeading)
            .clipped()
            .offset(x: laneX)
        }
        .allowsHitTesting(false)
    }
}

extension ProjectViewModel {
    /// When the current write began, for the write head; nil while the generator is starting.
    var writeStartedAt: Date? {
        switch phase {
        case .generating(let startedAt, _): startedAt
        case .rewriting(_, let startedAt): startedAt
        default: nil
        }
    }
}

// MARK: - Song settings (opened from the inspector)

struct SongSettingsPopover: View {
    @Bindable var model: ProjectViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
            Text("Key and Feel").saudadeFont(.displayS).foregroundStyle(Color.ink)
            LabeledContent {
                Picker("Key", selection: Binding(
                    get: { model.project.key ?? "Auto" },
                    set: { model.setKey($0 == "Auto" ? nil : $0) })
                ) {
                    Text(model.project.key == nil ? model.displayedKey.map { L("Auto (\(MusicKey.display($0)))") } ?? L("Auto") : L("Auto"))
                        .tag("Auto")
                    ForEach(MusicKey.names, id: \.self) { Text(verbatim: MusicKey.display($0)).tag($0) }
                }
                .labelsHidden().fixedSize()
            } label: { Text("Key").saudadeFont(.body) }
            Toggle("Strict key", isOn: Binding(get: { model.project.isStrictKey }, set: { model.setStrictKey($0) }))
                .checkboxToggleStyle()
                .help("Forbid notes outside the key")
            ValueSlider(title: "Note Length", value: Binding(get: { model.project.songNoteLength }, set: { model.setNoteLength($0) }),
                        defaultValue: Project.defaultNoteLength,
                        help: "How long new notes are, short to long. Tracks can override it in their effects.",
                        accessibilityIdentifier: "noteLength")
            MusicSettingsSection(model: model)
        }
        .padding(SaudadeSpace.s16)
        .frame(width: 300)
    }
}

/// The seed in mono, with the dice (a random seed every time) and Copy.
struct SeedField: View {
    @Bindable var model: ProjectViewModel
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        HStack(spacing: SaudadeSpace.s4) {
            Button {
                if model.isDiceOn, let current = model.displaySeed { model.pinSeed(current) }
                else { model.clearPinnedSeed() }
            } label: {
                Image(systemName: "dice").foregroundStyle(model.isDiceOn ? style.accent : Color.ink2)
            }
            .buttonStyle(.plain).help(model.isDiceOn ? L("Random seed every time") : L("Seed kept; click for a random one"))
            .accessibilityLabel("Random seed")
            .accessibilityValue(model.isDiceOn ? L("On") : L("Off"))

            TextField("Random", text: Binding(
                get: { focused ? text : (model.displaySeed.map(String.init) ?? "") },
                set: { text = $0 }
            ), onCommit: {
                if let v = UInt32(text) { model.pinSeed(v) }
                focused = false
            })
            .textFieldStyle(.plain).font(.saudade(.readout)).multilineTextAlignment(.trailing)
            .focused($focused)
            .onChange(of: focused) { if $0 { text = model.displaySeed.map(String.init) ?? "" } }
            .accessibilityLabel("Seed")

            Button { model.copySeedToPasteboard() } label: { Image(systemName: "doc.on.doc") }
                .buttonStyle(.plain).foregroundStyle(Color.ink2)
                .disabled(model.displaySeed == nil).help("Copy Seed (⇧⌘C)")
                .accessibilityLabel("Copy seed")
        }
    }
}

struct ModelPopup: View {
    @Bindable var model: ProjectViewModel
    var body: some View {
        Picker("Model", selection: Binding(get: { model.project.model }, set: { model.setModel($0) })) {
            ForEach(NoteModel.allCases) { choice in
                if choice == .fineTuned && !model.hasFinetunedForStyle {
                    Text("Not available for \(model.project.style.title) yet").tag(choice).disabled(true)
                } else {
                    Text(choice.title).tag(choice)
                }
            }
        }
        .pickerStyle(.menu).labelsHidden().fixedSize()
        .help(model.hasFinetunedForStyle
              ? L("Which weights write the notes (a testing control)")
              : L("\(model.project.style.title) has no fine-tuned model yet, so the pretrained one is used"))
    }
}


/// "#2 in line": shown over an empty song that is waiting for another song's write to end.
struct QueueCard: View {
    let position: Int?
    @Environment(\.saudadeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: SaudadeSpace.s8) {
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { i in
                    TimelineView(.animation(paused: reduceMotion)) { tl in
                        let t = reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate
                        Circle().fill(style.stageGlow)
                            .frame(width: 8, height: 8)
                            .opacity(0.35 + 0.65 * (0.5 + 0.5 * sin(t * 3 - Double(i) * 0.9)))
                    }
                }
            }
            Text(position.map { L("#\($0) in line") } ?? L("In line"))
                .saudadeFont(.displayM).foregroundStyle(Color.sgInk)
            Text("Another song is being written. This one starts as soon as it is done.")
                .saudadeFont(.body).foregroundStyle(Color.sgInk2)
        }
        .multilineTextAlignment(.center)
        .padding(SaudadeSpace.s24)
        .accessibilityElement(children: .combine)
    }
}


/// Shows or hides the inspector; sits at the right end of the window's toolbar.
struct InspectorToggleButton: View {
    @Binding var isShown: Bool

    var body: some View {
        Button { isShown.toggle() } label: { Image(systemName: "sidebar.trailing") }
            .help("Show or hide the inspector (⌥⌘I)")
            .accessibilityLabel("Inspector")
            .accessibilityIdentifier("inspector-toggle")
    }
}

/// A label style picked at run time (the band's actions go to icons when the band is tight).
struct AnyLabelStyle: LabelStyle {
    private let make: (Configuration) -> AnyView
    init<S: LabelStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

/// A track of the song on screen; what changes goes through the model, one setter each.
@MainActor func trackBinding(_ model: ProjectViewModel, _ id: TrackID) -> Binding<Track> {
    Binding(
        get: { model.displayedSnapshot?.track(id) ?? Track(id: id, instrument: id.defaultInstrument) },
        set: { new in
            let old = model.displayedSnapshot?.track(id)
            if new.isMuted != old?.isMuted { model.setMuted(new.isMuted, for: id) }
            if new.isSoloed != old?.isSoloed { model.setSoloed(new.isSoloed, for: id) }
            if new.volume != old?.volume { model.setVolume(new.volume, for: id) }
            if new.instrument != old?.instrument { model.setInstrument(new.instrument, for: id) }
            if new.effects != old?.effects { model.setTrackEffects(new.effects, for: id) }
            if new.busyness != old?.busyness { model.setTrackBusyness(new.busyness, for: id) }
            if new.noteLength != old?.noteLength { model.setTrackNoteLength(new.noteLength, for: id) }
            if new.isLocked != old?.isLocked { model.setLocked(new.isLocked, for: id) }
        })
}
