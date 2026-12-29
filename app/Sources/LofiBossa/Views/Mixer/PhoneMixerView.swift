#if os(iOS)
import SwiftUI

/// The Mixer on the iPhone: a page of its own over the song, a row per instrument, with the
/// transport still floating at the bottom.
struct PhoneMixerView: View {
    @Bindable var model: ProjectViewModel
    @State private var showSongMix = false

    var body: some View {
        ScrollView {
            VStack(spacing: SaudadeSpace.s8) {
                OlderVersionNote(model: model)
                MixerRows(model: model, onSongMix: { showSongMix = true })
            }
            .padding(SaudadeSpace.s16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.canvas)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PhoneTransport(model: model)
                .padding(.horizontal, SaudadeSpace.s16)
                .padding(.bottom, SaudadeSpace.s4)
        }
        .navigationTitle("Mixer")
        .navigationSubtitle(model.project.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { MixerUndoItems(model: model) }
        .navigationDestination(isPresented: Binding(get: { model.mixerTrack != nil }, set: { if !$0 { model.closeInstrument() } })) {
            PhoneInstrumentView(model: model)
        }
        .sheet(isPresented: $showSongMix) {
            PhoneSoundSheet(model: model)
                .modifier(MixerSheet())
        }
        .saudadeStyle(model.project.style)
    }
}

private struct MixerUndoItems: ToolbarContent {
    let model: ProjectViewModel
    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button(action: model.undo) { Image(systemName: "arrow.uturn.backward") }
                .disabled(!model.canUndo)
                .accessibilityLabel(model.undoTitle.map { L("Undo \($0)") } ?? L("Undo"))
                .accessibilityIdentifier("mixer-undo")
            Button(action: model.redo) { Image(systemName: "arrow.uturn.forward") }
                .disabled(!model.canRedo)
                .accessibilityLabel(model.redoTitle.map { L("Redo \($0)") } ?? L("Redo"))
                .accessibilityIdentifier("mixer-redo")
        }
    }
}

/// One instrument's page on the iPhone, over the Mixer.
struct PhoneInstrumentView: View {
    @Bindable var model: ProjectViewModel
    /// The page's instrument stays while it slides away.
    @State private var last: TrackID = .piano
    /// Everything fits under the pad where the screen allows it (not on the closed Duo at 300 pt).
    @State private var padHeight: CGFloat = 300

    var body: some View {
        let id = model.mixerTrack ?? last
        ScrollView {
            VStack(spacing: SaudadeSpace.s12) {
                OlderVersionNote(model: model)
                PhoneInstrumentPage(model: model, id: id, showsInstruments: true,
                                    // My Sounds takes a row of its own.
                                    padHeight: model.store.savedSounds(for: id).isEmpty ? padHeight : max(padHeight - 60, 200))
            }
            .padding(SaudadeSpace.s16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { padHeight = min(max($0 - 350, 200), 320) }
        .background(Color.canvas)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PhoneTransport(model: model)
                .padding(.horizontal, SaudadeSpace.s16)
                .padding(.bottom, SaudadeSpace.s4)
        }
        .navigationTitle(id.title)
        .navigationSubtitle(localizedName(model.displayedSnapshot?.track(id).instrument ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { MixerUndoItems(model: model) }
        .navigationDestination(isPresented: $model.isShapingSound) { PhoneShapeView(model: model, id: id) }
        .onChange(of: model.mixerTrack, initial: true) { _, new in if let new { last = new } }
        .saudadeStyle(model.project.style)
    }
}

/// "Shape It Yourself" on the iPhone, after the instrument's page.
struct PhoneShapeView: View {
    @Bindable var model: ProjectViewModel
    let id: TrackID

    var body: some View {
        ScrollView {
            VStack(spacing: SaudadeSpace.s12) {
                OlderVersionNote(model: model)
                PhoneShapePage(model: model, id: id)
            }
            .padding(SaudadeSpace.s16)
        }
        .background(Color.canvas)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PhoneTransport(model: model)
                .padding(.horizontal, SaudadeSpace.s16)
                .padding(.bottom, SaudadeSpace.s4)
        }
        .navigationTitle("Shape It Yourself")
        .navigationSubtitle(id.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { MixerUndoItems(model: model) }
        .saudadeStyle(model.project.style)
    }
}

/// The five sections and the next rewrite, on the iPhone and on one page of the open Duo.
struct PhoneShapePage: View {
    let model: ProjectViewModel
    let id: TrackID
    var isWide = false
    @State private var levels: MixerLevels

    init(model: ProjectViewModel, id: TrackID, isWide: Bool = false) {
        self.model = model
        self.id = id
        self.isWide = isWide
        _levels = State(initialValue: MixerLevels(model))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s16) {
            ShapeItYourself(model: model, id: id, levels: levels, pictureHeight: 210, isWide: isWide, showsSave: true)
            Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline)
            NextRewrite(model: model, id: id)
        }
        .padding(SaudadeSpace.s12)
        .modifier(MixerCard())
        .environment(\.colorScheme, .dark)
        .modifier(MixerMetering(model: model))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shape-page")
    }
}

/// The Character pad and the ready-made sounds, on the iPhone and on one page of the open Duo.
struct PhoneInstrumentPage: View {
    @Bindable var model: ProjectViewModel
    let id: TrackID
    /// The other instruments, to go straight to them. Not where the channels are beside the page.
    let showsInstruments: Bool
    /// nil: the pad beside the sounds takes the height there is (the Duo as a laptop).
    let padHeight: CGFloat?
    @State private var levels: MixerLevels
    @Environment(\.dynamicTypeSize) private var typeSize

    init(model: ProjectViewModel, id: TrackID, showsInstruments: Bool, padHeight: CGFloat?) {
        self.model = model
        self.id = id
        self.showsInstruments = showsInstruments
        self.padHeight = padHeight
        _levels = State(initialValue: MixerLevels(model))
    }

    var body: some View {
        Group {
            if let padHeight {
                VStack(spacing: SaudadeSpace.s12) {
                    if showsInstruments { instruments }
                    pad.frame(height: padHeight)
                    choices
                }
            } else {
                HStack(alignment: .top, spacing: SaudadeSpace.s12) {
                    pad
                    ScrollView { choices }.scrollBounceBehavior(.basedOnSize)
                }
            }
        }
        .padding(SaudadeSpace.s12)
        .modifier(MixerCard())
        .environment(\.colorScheme, .dark)
        .modifier(MixerMetering(model: model))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("instrument-page")
    }

    private var pad: some View {
        VStack(spacing: SaudadeSpace.s8) {
            CharacterPad(model: model, id: id, levels: levels).disabled(model.mixBlocker != nil)
            PadDescription(model: model, id: id)
        }
    }

    private var instruments: some View {
        HStack(spacing: SaudadeSpace.s4) {
            ForEach(model.displayedSnapshot?.trackIDs ?? []) { track in
                Button { model.openInstrument(track) } label: {
                    TrackGlyph(id: track, size: 24, onStage: true).frame(maxWidth: .infinity)
                }
                .buttonStyle(InstrumentTabStyle(isOn: track == id))
                .accessibilityLabel(track.title)
                .accessibilityAddTraits(track == id ? .isSelected : [])
            }
        }
    }

    private var choices: some View {
        let isLarge = typeSize.isAccessibilitySize
        let row = isLarge ? AnyLayout(VStackLayout(spacing: SaudadeSpace.s8)) : AnyLayout(HStackLayout(spacing: SaudadeSpace.s8))
        return VStack(spacing: SaudadeSpace.s12) {
            SoundButtons(model: model, id: id, columns: isLarge ? 1 : 3, height: 48).disabled(model.mixBlocker != nil)
            if !model.store.savedSounds(for: id).isEmpty {
                MySounds(model: model, id: id, columns: isLarge ? 1 : 3, height: 48)
            }
            row {
                SurpriseButton(model: model, id: id, height: SaudadeSize.Phone.hit).disabled(model.mixBlocker != nil)
                CompareButton(model: model, height: SaudadeSize.Phone.hit)
                HearAloneButton(model: model, height: SaudadeSize.Phone.hit)
            }
            .environment(\.mixerButtonsAreCompact, !isLarge)
            Button { model.isShapingSound = true } label: { MixerButtonLabel(title: "Shape It Yourself") }
                .buttonStyle(MixerButtonStyle(height: SaudadeSize.Phone.hit))
                .accessibilityIdentifier("shape-it-yourself")
        }
    }
}

struct InstrumentTabStyle: ButtonStyle {
    let isOn: Bool
    @Environment(\.saudadeStyle) private var style
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: SaudadeRadius.tile, style: .continuous)
        configuration.label
            .frame(minHeight: SaudadeSize.Phone.hit)
            .background(shape.fill(Color.sgInk.opacity(isOn ? 0.14 : 0)))
            .overlay { if isOn { shape.strokeBorder(style.stageGlow, lineWidth: 2) } }
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

private struct MixerSheet: ViewModifier {
    func body(content: Content) -> some View {
        content
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }
}

/// The channels as rows, then the whole song's: on the iPhone's Mixer and on one page of the open
/// Duo. Dark in every appearance, like the track cards.
struct MixerRows: View {
    @Bindable var model: ProjectViewModel
    let onSongMix: () -> Void
    @State private var levels: MixerLevels

    init(model: ProjectViewModel, onSongMix: @escaping () -> Void) {
        self.model = model
        self.onSongMix = onSongMix
        _levels = State(initialValue: MixerLevels(model))
    }

    var body: some View {
        VStack(spacing: SaudadeSpace.s8) {
            if let snapshot = model.displayedSnapshot {
                BandSoundRow(model: model, height: SaudadeSize.Phone.hit)
                    .padding(SaudadeSpace.s12)
                    .modifier(MixerCard())
                ForEach(snapshot.trackIDs) { id in
                    MixerRow(model: model, id: id, levels: levels, onOpen: { model.openInstrument(id) })
                }
            } else {
                Text("Each instrument gets its channel here once the song is written.")
                    .saudadeFont(.body).foregroundStyle(Color.sgInk2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(SaudadeSpace.s24)
                    .modifier(MixerCard())
            }
            song
        }
        .environment(\.colorScheme, .dark)
        .modifier(MixerMetering(model: model))
    }

    private var song: some View {
        VStack(spacing: SaudadeSpace.s12) {
            HStack(spacing: SaudadeSpace.s12) {
                Text("Song").saudadeFont(.headline).foregroundStyle(Color.sgInk)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button(action: onSongMix) { MixerButtonLabel(title: "Song Mix") }
                    .buttonStyle(MixerButtonStyle(height: SaudadeSize.Phone.hit))
                    .frame(maxWidth: 180)
                    .accessibilityHint("The sound of the whole song, and what plays behind it")
                    .accessibilityIdentifier("song-mix")
            }
            LevelLadder(track: nil, axis: .horizontal, isPlaying: model.isPlaying, levels: levels).frame(height: 8)
        }
        .padding(SaudadeSpace.s12)
        .modifier(MixerCard())
        .accessibilityElement(children: .contain)
    }
}

/// One instrument in two lines: who it is, its wave and its keys; then volume and pan.
private struct MixerRow: View {
    @Bindable var model: ProjectViewModel
    let id: TrackID
    let levels: MixerLevels
    let onOpen: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        let track = trackBinding(model, id), value = track.wrappedValue
        let isAudible = model.isAudible(value), isLarge = typeSize.isAccessibilitySize
        let top = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: SaudadeSpace.s8)) : AnyLayout(HStackLayout(spacing: SaudadeSpace.s4))
        let bottom = isLarge ? AnyLayout(VStackLayout(spacing: SaudadeSpace.s4)) : AnyLayout(HStackLayout(spacing: SaudadeSpace.s12))
        VStack(spacing: SaudadeSpace.s8) {
            top {
                Button(action: onOpen) {
                    HStack(spacing: SaudadeSpace.s8) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 6) {
                                TrackShapeCue(track: id, size: 12, tint: id.sgNoteColor)
                                Text(id.title).saudadeFont(.headline).foregroundStyle(Color.sgInk)
                            }
                            Text(verbatim: model.shownSound(id) == nil ? localizedName(value.instrument) : model.soundName(id))
                                .saudadeFont(.caption).foregroundStyle(Color.sgInk2)
                        }
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        TrackBody(model: model, id: id, isAudible: isAudible, levels: levels, radius: 15)
                            .frame(width: 64, height: 44)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.sgInk2)
                    }
                    .frame(minHeight: SaudadeSize.Phone.hit)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PhonePressStyle(scale: 0.98))
                .accessibilityLabel(L("Shape the sound of \(id.title)"))
                .accessibilityValue("\(localizedName(value.instrument)), \(model.soundName(id))")
                .accessibilityIdentifier("shape-\(id.rawValue)")
                HStack(spacing: 0) {
                    key(L("Mute \(id.title)"), Text(verbatim: "M"), track.isMuted)
                    key(L("Solo \(id.title)"), Text(verbatim: "S"), track.isSoloed, fill: style.glow, ink: style.onGlow)
                    key(L("Lock \(id.title)"), Image(systemName: value.isLocked ? "lock.fill" : "lock.open"), track.isLocked)
                }
                .disabled(model.mixBlocker != nil)
            }
            bottom {
                HStack(spacing: SaudadeSpace.s4) {
                    Image(systemName: "speaker.wave.2.fill").font(.system(size: 12)).foregroundStyle(Color.sgInk2)
                    VolumeRail(title: L("\(id.title) Volume"), track: id, volume: shownVolume(model, track), axis: .horizontal,
                               isAudible: isAudible, onGesture: model.mixGesture)
                        .frame(height: SaudadeSize.Phone.hit)
                    Text(verbatim: "\(Int((model.shownVolume(id) * 100).rounded()))").saudadeFont(.readout).foregroundStyle(Color.sgInk2)
                        .frame(minWidth: 28, alignment: .trailing)
                        .accessibilityHidden(true)
                }
                PanTrack(title: L("\(id.title) Pan"), track: id, pan: track.effects.pan, onGesture: model.mixGesture)
                    .frame(width: isLarge ? nil : 104, height: SaudadeSize.Phone.hit)
            }
            .disabled(model.mixBlocker != nil)
            LevelLadder(track: id, axis: .horizontal, isPlaying: model.isPlaying, levels: levels).frame(height: 6)
        }
        .padding(SaudadeSpace.s12)
        .modifier(MixerCard(isSelected: model.mixerTrack == id))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mixer-\(id.rawValue)")
    }

    private func key(_ title: String, _ symbol: some View, _ isOn: Binding<Bool>, fill: Color = .stageInk, ink: Color = .stage) -> some View {
        Toggle(isOn: isOn) { symbol.accessibilityHidden(true) }
            .toggleStyle(PhoneStageKeyStyle(onFill: fill, onInk: ink))
            .accessibilityLabel(title)
    }
}
#endif
