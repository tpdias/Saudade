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
        .toolbar {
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
        .sheet(isPresented: $showSongMix) {
            PhoneSoundSheet(model: model)
                .modifier(MixerSheet())
        }
        .saudadeStyle(model.project.style)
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
    @State private var openTrack: TrackID?

    init(model: ProjectViewModel, onSongMix: @escaping () -> Void) {
        self.model = model
        self.onSongMix = onSongMix
        _levels = State(initialValue: MixerLevels(model))
    }

    var body: some View {
        VStack(spacing: SaudadeSpace.s8) {
            if let snapshot = model.displayedSnapshot {
                ForEach(snapshot.trackIDs) { id in
                    MixerRow(model: model, id: id, levels: levels, onOpen: { openTrack = id })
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
        .sheet(item: $openTrack) { id in
            PhoneSheetScaffold(title: L("\(id.title) Effects")) { PhoneTrackEffectsPage(model: model, id: id) }
                .modifier(MixerSheet())
                .saudadeStyle(model.project.style)
        }
    }

    private var song: some View {
        VStack(spacing: SaudadeSpace.s12) {
            HStack(spacing: SaudadeSpace.s12) {
                Text("Song").saudadeFont(.displayS).foregroundStyle(Color.sgInk)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button(action: onSongMix) { MixerButtonLabel(title: "Song Mix") }
                    .buttonStyle(MixerButtonStyle(height: SaudadeSize.Phone.hit))
                    .frame(maxWidth: 180)
                    .accessibilityHint("The sound of the whole song, and what plays behind it")
                    .accessibilityIdentifier("song-mix")
            }
            BeadMeter(track: nil, axis: .horizontal, isPlaying: model.isPlaying, levels: levels).frame(height: 8)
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
                                Text(id.title).saudadeFont(.displayS).foregroundStyle(Color.sgInk)
                            }
                            Text(verbatim: localizedName(value.instrument)).saudadeFont(.caption).foregroundStyle(Color.sgInk2)
                        }
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        SoundWaveView(track: id, isAudible: isAudible, isPlaying: model.isPlaying, levels: levels, thickness: 4)
                            .frame(width: 58, height: 32)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.sgInk2)
                    }
                    .frame(minHeight: SaudadeSize.Phone.hit)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PhonePressStyle(scale: 0.98))
                .accessibilityLabel(L("\(id.title) Effects"))
                .accessibilityValue(localizedName(value.instrument))
                HStack(spacing: 0) {
                    key(L("Mute \(id.title)"), Text(verbatim: "M"), track.isMuted)
                    key(L("Solo \(id.title)"), Text(verbatim: "S"), track.isSoloed, fill: style.glow, ink: style.onGlow)
                    key(L("Lock \(id.title)"), Image(systemName: value.isLocked ? "lock.fill" : "lock.open"), track.isLocked)
                }
                .disabled(model.mixBlocker != nil)
            }
            bottom {
                WaxVolumeSlider(title: L("\(id.title) Volume"), track: id, volume: track.volume, isAudible: isAudible,
                                onGesture: model.mixGesture)
                    .frame(height: SaudadeSize.Phone.hit)
                PanTrack(title: L("\(id.title) Pan"), track: id, pan: track.effects.pan, onGesture: model.mixGesture)
                    .frame(width: isLarge ? nil : 104, height: SaudadeSize.Phone.hit)
            }
            .disabled(model.mixBlocker != nil)
            BeadMeter(track: id, axis: .horizontal, isPlaying: model.isPlaying, levels: levels).frame(height: 6)
        }
        .padding(SaudadeSpace.s12)
        .modifier(MixerCard())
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
