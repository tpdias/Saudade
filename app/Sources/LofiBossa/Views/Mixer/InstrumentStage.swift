import SwiftUI

/// One instrument's page in the Mixer, on the Mac and the iPad: the instruments along the side (on
/// top when it is narrow), the Character pad and the ready-made sounds.
struct InstrumentStage: View {
    @Bindable var model: ProjectViewModel
    let snapshot: SongSnapshot
    let id: TrackID
    let metrics: StageMetrics
    @State private var levels: MixerLevels
    /// The page is simple until asked for more, and stays as it was left.
    @AppStorage("lfb.mixer.shapeItYourself") private var isShapingOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.saudadeStyle) private var style

    init(model: ProjectViewModel, snapshot: SongSnapshot, id: TrackID, metrics: StageMetrics) {
        self.model = model
        self.snapshot = snapshot
        self.id = id
        self.metrics = metrics
        _levels = State(initialValue: MixerLevels(model))
    }

    private var hit: CGFloat { metrics.isTouch ? 44 : 32 }

    var body: some View {
        GeometryReader { geo in
            let isTall = geo.size.width < 720 || geo.size.height > geo.size.width
            let layout = isTall ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                instruments(isTall: isTall)
                page(isTall: isTall, size: geo.size)
            }
        }
        .background(style.ground)
        .modifier(MixerMetering(model: model))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("instrument-page")
    }

    // MARK: The instruments

    private var back: some View {
        Button(action: model.closeInstrument) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 12, weight: .bold))
                Text("Mixer").saudadeFont(.label)
            }
            .foregroundStyle(style.stageGlow)
            .frame(minHeight: hit)
            .padding(.horizontal, SaudadeSpace.s8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .help("Back to all the instruments (Esc)")
        .accessibilityIdentifier("instrument-back")
    }

    private func instruments(isTall: Bool) -> some View {
        let layout = isTall ? AnyLayout(HStackLayout(spacing: SaudadeSpace.s8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: SaudadeSpace.s8))
        return layout {
            back
            ScrollView(isTall ? .horizontal : .vertical) {
                layout { ForEach(snapshot.trackIDs) { tile($0, isTall: isTall) } }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize, axes: isTall ? .horizontal : .vertical)
        }
        .padding(isTall ? .horizontal : .vertical, SaudadeSpace.s12)
        .padding(isTall ? .top : .leading, SaudadeSpace.s12)
        .frame(width: isTall ? nil : 160)
    }

    private func tile(_ track: TrackID, isTall: Bool) -> some View {
        let isAudible = model.isAudible(snapshot.track(track))
        return Button { model.openInstrument(track) } label: {
            HStack(spacing: SaudadeSpace.s8) {
                VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                    HStack(spacing: 6) {
                        TrackShapeCue(track: track, size: metrics.shapeCue, tint: track.sgNoteColor)
                        Text(track.title).saudadeFont(.label).foregroundStyle(Color.sgInk).lineLimit(1)
                    }
                    if !isTall {
                        SoundWaveView(track: track, isAudible: isAudible, isPlaying: model.isSounding, levels: levels,
                                      sound: model.shownSound(track)?.values(for: track), thickness: 4)
                            .frame(height: 36)
                    }
                }
                if !isTall {
                    LevelLadder(track: track, axis: .vertical, isPlaying: model.isSounding, levels: levels).frame(width: 8, height: 60)
                }
            }
            .padding(SaudadeSpace.s8)
            .frame(minHeight: hit)
            .modifier(MixerCard(isSelected: track == id))
            .opacity(isAudible ? 1 : 0.55)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(track.title)
        .accessibilityValue(model.soundName(track))
        .accessibilityAddTraits(track == id ? .isSelected : [])
    }

    // MARK: The page

    private func page(isTall: Bool, size: CGSize) -> some View {
        let isNarrow = size.width < 560
        let layout = isNarrow ? AnyLayout(VStackLayout(spacing: SaudadeSpace.s12)) : AnyLayout(HStackLayout(alignment: .top, spacing: SaudadeSpace.s16))
        return ScrollView {
            VStack(alignment: .leading, spacing: SaudadeSpace.s16) {
                header(isNarrow: isNarrow)
                layout {
                    VStack(spacing: SaudadeSpace.s8) {
                        CharacterPad(model: model, id: id, levels: levels)
                            .frame(height: isTall ? 360 : min(max(size.height * 0.48, 280), 420))
                        PadDescription(model: model, id: id)
                    }
                    choices(columns: isNarrow ? 3 : 2)
                        .frame(maxWidth: isNarrow ? .infinity : min(size.width * 0.34, 300))
                }
                .disabled(model.mixBlocker != nil)
                Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline)
                HStack {
                    shapeItYourself
                    Spacer(minLength: SaudadeSpace.s12)
                    SaveSoundButton(model: model, id: id, height: metrics.isTouch ? 44 : 32)
                }
                if isShapingOpen {
                    VStack(alignment: .leading, spacing: SaudadeSpace.s16) {
                        ShapeItYourself(model: model, id: id, levels: levels, pictureHeight: isTall ? 280 : 220, isWide: !isNarrow,
                                        columns: size.width > 860 ? 2 : 1)
                        Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline)
                        NextRewrite(model: model, id: id).frame(maxWidth: 420, alignment: .leading)
                    }
                    .transition(.opacity)
                }
            }
            .padding(SaudadeSpace.s16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var shapeItYourself: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { isShapingOpen.toggle() }
        } label: {
            HStack(spacing: 6) {
                Text("Shape It Yourself").saudadeFont(.label).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                    .rotationEffect(.degrees(isShapingOpen ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, SaudadeSpace.s4)
        }
        .buttonStyle(MixerButtonStyle(height: metrics.isTouch ? 44 : 32))
        .fixedSize()
        .help("The wave, tone, shape, movement and space of this sound")
        .accessibilityValue(isShapingOpen ? L("Expanded") : L("Collapsed"))
        .accessibilityIdentifier("shape-it-yourself")
    }

    private func header(isNarrow: Bool) -> some View {
        let layout = isNarrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: SaudadeSpace.s8)) : AnyLayout(HStackLayout(spacing: SaudadeSpace.s12))
        return layout {
            HStack(spacing: SaudadeSpace.s8) {
                TrackGlyph(id: id, size: 26, onStage: true)
                Text(id.title).saudadeFont(.displayM).foregroundStyle(Color.sgInk).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                InstrumentChoice(track: trackBinding(model, id), height: hit).disabled(model.mixBlocker != nil)
            }
            if !isNarrow { Spacer(minLength: 0) }
            HStack(spacing: SaudadeSpace.s8) {
                CompareButton(model: model, height: hit)
                HearAloneButton(model: model, height: hit)
            }
            .frame(maxWidth: isNarrow ? .infinity : 280)
        }
    }

    private func choices(columns: Int) -> some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
            Text("Sounds").saudadeFont(.label).foregroundStyle(Color.sgInk2).accessibilityAddTraits(.isHeader)
            SoundButtons(model: model, id: id, columns: columns, height: metrics.isTouch ? 52 : 44)
            if !model.store.savedSounds(for: id).isEmpty {
                MySounds(model: model, id: id, columns: columns, height: metrics.isTouch ? 52 : 44)
            }
            SurpriseButton(model: model, id: id, height: 44)
        }
    }
}

// MARK: - Shared with the iPhone and the Duo

/// The instrument that plays the part, as a menu.
struct InstrumentChoice: View {
    @Binding var track: Track
    let height: CGFloat

    var body: some View {
        Menu {
            Picker("Instrument", selection: $track.instrument) {
                ForEach(track.id.instruments, id: \.name) { Text(localizedName($0.name)).tag($0.name) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: localizedName(track.instrument)).saudadeFont(.label).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(Color.sgInk2)
            .frame(minHeight: height)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel("Instrument")
        .accessibilityValue(localizedName(track.instrument))
    }
}

/// The ready-made sounds as buttons; a tap is heard at once.
struct SoundButtons: View {
    let model: ProjectViewModel
    let id: TrackID
    let columns: Int
    let height: CGFloat

    var body: some View {
        let shown = model.shownSound(id) ?? TrackSound()
        let picked = model.savedSound(id) == nil ? shown.readyMade(for: id) : nil
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: SaudadeSpace.s8), count: columns), spacing: SaudadeSpace.s8) {
            ForEach(ReadyMadeSound.all(for: id), id: \.name) { sound in
                Button { model.pickSound(sound, for: id) } label: {
                    Text(verbatim: sound.title).saudadeFont(.label).lineLimit(2).minimumScaleFactor(0.8)
                        .multilineTextAlignment(.center)
                }
                .buttonStyle(MixerButtonStyle(height: height, isOn: sound == picked))
                .accessibilityAddTraits(sound == picked ? .isSelected : [])
                .accessibilityIdentifier("sound-\(sound.name)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ready-made sounds")
    }
}

struct SurpriseButton: View {
    let model: ProjectViewModel
    let id: TrackID
    let height: CGFloat
    var body: some View {
        Button { model.surprise(id) } label: { MixerSymbolLabel(title: "Surprise Me", symbol: "dice") }
            .buttonStyle(MixerButtonStyle(height: height))
            .help("Somewhere new on the pad; Undo brings the last sound back")
            .accessibilityIdentifier("surprise-me")
    }
}

struct CompareButton: View {
    let model: ProjectViewModel
    let height: CGFloat
    var help: LocalizedStringKey = "Hear the sound as it was when you opened this page"
    var body: some View {
        Button(action: model.toggleCompare) { MixerSymbolLabel(title: "Compare", symbol: "arrow.left.arrow.right") }
            .buttonStyle(MixerButtonStyle(height: height, isOn: model.isComparing))
            .disabled(!model.isComparing && !model.canCompare)
            .help(help)
            .accessibilityAddTraits(model.isComparing ? .isSelected : [])
            .accessibilityHint(help)
            .accessibilityIdentifier("compare")
    }
}

struct HearAloneButton: View {
    let model: ProjectViewModel
    let height: CGFloat
    var body: some View {
        Button(action: model.toggleHearAlone) { MixerSymbolLabel(title: "Hear Alone", symbol: "ear") }
            .buttonStyle(MixerButtonStyle(height: height, isOn: model.isHearingAlone))
            .help("Only this instrument, until you leave the page")
            .accessibilityAddTraits(model.isHearingAlone ? .isSelected : [])
            .accessibilityHint("Only this instrument, until you leave the page")
            .accessibilityIdentifier("hear-alone")
    }
}

private struct MixerSymbolLabel: View {
    let title: LocalizedStringKey
    let symbol: String
    /// Three of these share an iPhone's width: the words alone, all the same size.
    @Environment(\.mixerButtonsAreCompact) private var isCompact
    var body: some View {
        HStack(spacing: 6) {
            if !isCompact { Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).accessibilityHidden(true) }
            Text(title).saudadeFont(.label).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

extension EnvironmentValues {
    @Entry var mixerButtonsAreCompact = false
}
