import SwiftUI

/// One instrument's page in the Mixer, on the Mac and the iPad, in the same tray under the song's
/// rows: the Character pad, the ready-made sounds and "Shape It Yourself". The rows above go to the
/// other instruments. All three side by side where there is room; else the last two take turns, and
/// in a narrow window they are under each other.
struct InstrumentTray: View {
    @Bindable var model: ProjectViewModel
    let id: TrackID
    let metrics: StageMetrics
    @State private var levels: MixerLevels
    /// The page is simple until asked for more, and stays as it was left.
    @AppStorage("lfb.mixer.shapeItYourself") private var isShapingOpen = false
    @Environment(\.saudadeStyle) private var style

    init(model: ProjectViewModel, id: TrackID, metrics: StageMetrics) {
        self.model = model
        self.id = id
        self.metrics = metrics
        _levels = State(initialValue: MixerLevels(model))
    }

    private var hit: CGFloat { metrics.isTouch ? 44 : 28 }

    var body: some View {
        GeometryReader { geo in
            let isNarrow = geo.size.width < 620, isWide = geo.size.width >= 1000
            VStack(spacing: 0) {
                header(isNarrow: isNarrow, isWide: isWide)
                TrayLine()
                if isNarrow {
                    ScrollView {
                        VStack(spacing: 0) {
                            pad.frame(height: min(max(geo.size.height * 0.75, 240), 380))
                            TrayLine()
                            if isShapingOpen { shaping(showsSave: true) } else { sounds }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                } else {
                    HStack(spacing: 0) {
                        pad
                        TrayLine(axis: .vertical)
                        if isWide || !isShapingOpen { column { sounds }.frame(width: isWide ? 200 : 240) }
                        if isWide { TrayLine(axis: .vertical) }
                        if isWide || isShapingOpen {
                            column { shaping(showsSave: !isWide) }.frame(width: isWide ? 440 : min(max(geo.size.width * 0.53, 340), 440))
                        }
                    }
                }
            }
        }
        .modifier(MixerTrayGround())
        .modifier(MixerMetering(model: model))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("instrument-page")
    }

    private func column(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView { content() }.scrollBounceBehavior(.basedOnSize)
    }

    // MARK: Its name, and the way back

    private func header(isNarrow: Bool, isWide: Bool) -> some View {
        let layout = isNarrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: SaudadeSpace.s4)) : AnyLayout(HStackLayout(spacing: SaudadeSpace.s8))
        return layout {
            HStack(spacing: SaudadeSpace.s8) {
                back
                TrayLine(axis: .vertical).frame(height: 20)
                TrackGlyph(id: id, size: metrics.isTouch ? 22 : 18, onStage: true)
                Text(id.title).saudadeFont(.headline).foregroundStyle(Color.sgInk).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                InstrumentChoice(track: trackBinding(model, id), height: hit).disabled(model.mixBlocker != nil)
            }
            if !isNarrow { Spacer(minLength: 0) }
            HStack(spacing: SaudadeSpace.s8) {
                if !isWide { shapeItYourself }
                CompareButton(model: model, height: hit)
                HearAloneButton(model: model, height: hit)
            }
            .fixedSize(horizontal: !isNarrow, vertical: false)
        }
        .padding(.horizontal, SaudadeSpace.s12)
        .padding(.vertical, SaudadeSpace.s8)
    }

    private var back: some View {
        Button(action: model.closeInstrument) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 12, weight: .bold))
                Text("Mixer").saudadeFont(.label)
            }
            .foregroundStyle(style.stageGlow)
            .frame(minHeight: hit)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .help("Back to all the instruments (Esc)")
        .accessibilityIdentifier("instrument-back")
    }

    private var shapeItYourself: some View {
        Button { isShapingOpen.toggle() } label: {
            Text("Shape It Yourself").saudadeFont(.label).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, SaudadeSpace.s4)
        }
        .buttonStyle(MixerButtonStyle(height: hit, isOn: isShapingOpen))
        .help("The wave, tone, shape, movement and space of this sound")
        .accessibilityValue(isShapingOpen ? L("Expanded") : L("Collapsed"))
        .accessibilityIdentifier("shape-it-yourself")
    }

    // MARK: Its columns

    private var pad: some View {
        VStack(spacing: 0) {
            CharacterPad(model: model, id: id, levels: levels, cornerRadius: 0)
            PadDescription(model: model, id: id)
                .padding(.horizontal, SaudadeSpace.s12)
                .padding(.vertical, SaudadeSpace.s8)
        }
        .background(style.ground)
        .disabled(model.mixBlocker != nil)
    }

    private var sounds: some View {
        let row: CGFloat = metrics.isTouch ? 44 : 34
        return VStack(alignment: .leading, spacing: 0) {
            Text("Sounds").saudadeFont(.label).foregroundStyle(Color.sgInk2).accessibilityAddTraits(.isHeader)
                .padding(.horizontal, SaudadeSpace.s12)
                .frame(minHeight: row)
            TrayLine()
            SoundButtons(model: model, id: id, columns: 1, height: row, isList: true).disabled(model.mixBlocker != nil)
            if !model.store.savedSounds(for: id).isEmpty {
                MySounds(model: model, id: id, columns: 1, height: row, isList: true)
            }
            VStack(spacing: SaudadeSpace.s8) {
                SurpriseButton(model: model, id: id, height: hit).disabled(model.mixBlocker != nil)
                SaveSoundButton(model: model, id: id, height: hit, maxWidth: .infinity)
            }
            .padding(SaudadeSpace.s12)
        }
    }

    private func shaping(showsSave: Bool) -> some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
            ShapeItYourself(model: model, id: id, levels: levels, pictureHeight: metrics.isTouch ? 200 : 150, showsSave: showsSave)
            TrayLine()
            NextRewrite(model: model, id: id)
        }
        .padding(SaudadeSpace.s12)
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
    /// Rows with a line between them, not a grid of buttons.
    var isList = false

    var body: some View {
        let shown = model.shownSound(id) ?? TrackSound()
        let picked = model.savedSound(id) == nil ? shown.readyMade(for: id) : nil
        SoundChoices(columns: columns, isList: isList) {
            ForEach(ReadyMadeSound.all(for: id), id: \.name) { sound in
                Button { model.pickSound(sound, for: id) } label: {
                    Text(verbatim: sound.title).saudadeFont(.label).lineLimit(2).minimumScaleFactor(0.8)
                        .multilineTextAlignment(isList ? .leading : .center)
                }
                .modifier(SoundChoiceStyle(height: height, isOn: sound == picked, isList: isList))
                .accessibilityAddTraits(sound == picked ? .isSelected : [])
                .accessibilityIdentifier("sound-\(sound.name)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ready-made sounds")
    }
}

/// Sounds to pick from: a grid of buttons, or rows.
struct SoundChoices<Content: View>: View {
    let columns: Int
    let isList: Bool
    @ViewBuilder let content: Content
    var body: some View {
        if isList {
            VStack(spacing: 0) { content }
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: SaudadeSpace.s8), count: columns), spacing: SaudadeSpace.s8) { content }
        }
    }
}

struct SoundChoiceStyle: ViewModifier {
    let height: CGFloat
    let isOn: Bool
    let isList: Bool
    func body(content: Content) -> some View {
        if isList {
            content.buttonStyle(TrayRowStyle(height: height, isOn: isOn)).overlay(alignment: .bottom) { TrayLine() }
        } else {
            content.buttonStyle(MixerButtonStyle(height: height, isOn: isOn))
        }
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
