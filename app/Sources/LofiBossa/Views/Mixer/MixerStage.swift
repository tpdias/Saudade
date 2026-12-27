import SwiftUI

/// The Mixer on the Mac and the iPad, in the place of the notes: a channel per instrument, then the
/// song's. More channels than fit scroll sideways.
struct MixerStage: View {
    @Bindable var model: ProjectViewModel
    let snapshot: SongSnapshot
    let metrics: StageMetrics
    @State private var levels: MixerLevels
    @Environment(\.saudadeStyle) private var style

    init(model: ProjectViewModel, snapshot: SongSnapshot, metrics: StageMetrics) {
        self.model = model
        self.snapshot = snapshot
        self.metrics = metrics
        _levels = State(initialValue: MixerLevels(model))
    }

    static let widths: ClosedRange<CGFloat> = 136...190
    static let songWidth: CGFloat = 112
    private let gap = SaudadeSpace.s12

    var body: some View {
        GeometryReader { geo in
            let count = CGFloat(snapshot.tracks.count)
            let room = geo.size.width - 2 * SaudadeSpace.s16 - Self.songWidth - gap * count
            let width = min(max(room / max(count, 1), Self.widths.lowerBound), Self.widths.upperBound)
            VStack(spacing: 0) {
                BandSoundRow(model: model, height: metrics.isTouch ? 44 : 30)
                    .padding(.horizontal, SaudadeSpace.s16)
                    .padding(.top, SaudadeSpace.s12)
                ScrollView(.horizontal) {
                    HStack(spacing: gap) {
                        ForEach(snapshot.trackIDs) { id in
                            MixerChannel(model: model, id: id, metrics: metrics, levels: levels).frame(width: width)
                        }
                        SongChannel(model: model, levels: levels).frame(width: Self.songWidth)
                    }
                    .padding(.horizontal, SaudadeSpace.s16)
                    .padding(.vertical, SaudadeSpace.s12)
                    .frame(minWidth: geo.size.width, maxHeight: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
        }
        .background(style.ground)
        .modifier(MixerMetering(model: model))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mixer")
    }
}

/// A track's volume for its fader: what is heard, so with Compare on the one from before.
@MainActor func shownVolume(_ model: ProjectViewModel, _ track: Binding<Track>) -> Binding<Double> {
    Binding(get: { model.shownVolume(track.wrappedValue.id) }, set: { track.wrappedValue.volume = $0 })
}

/// Keeps the levels coming while the Mixer is on screen.
struct MixerMetering: ViewModifier {
    let model: ProjectViewModel
    func body(content: Content) -> some View {
        content.onAppear(perform: model.mixerAppeared).onDisappear(perform: model.mixerDisappeared)
    }
}

extension ProjectViewModel {
    /// Whether a track is heard: not muted, nor silenced by another's Solo or Hear Alone.
    func isAudible(_ track: Track) -> Bool {
        if isHearingAlone, let open = mixerTrack { return track.id == open }
        return !track.isMuted && !isDimmedBySolo(track.id)
    }
    /// One drag in the Mixer is one step of its undo.
    func mixGesture(_ began: Bool) { if began { beginMixGesture() } else { endMixGesture() } }
}

/// One instrument. Its sound comes first: the body of wax, with the ready-made sounds a press away
/// on either side, and the way to its page. Below it a lamp for the volume beside its level, pan,
/// Mute, Solo and Lock.
private struct MixerChannel: View {
    @Bindable var model: ProjectViewModel
    let id: TrackID
    let metrics: StageMetrics
    let levels: MixerLevels

    var body: some View {
        let track = trackBinding(model, id), value = track.wrappedValue
        let isAudible = model.isAudible(value)
        VStack(spacing: SaudadeSpace.s8) {
            Button { model.selectTrack(id) } label: {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        TrackShapeCue(track: id, size: metrics.shapeCue, tint: id.sgNoteColor)
                        name(Text(id.title).foregroundStyle(Color.sgInk), .displayS)
                    }
                    name(Text(verbatim: localizedName(value.instrument)).foregroundStyle(Color.sgInk2), .caption)
                }
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(model.selectedTrack == id ? [.isHeader, .isSelected] : .isHeader)
            sound(isAudible: isAudible)
            Group {
                HStack(spacing: SaudadeSpace.s8) {
                    LavaLampFader(title: L("\(id.title) Volume"), track: id, volume: shownVolume(model, track), isAudible: isAudible,
                                  isPlaying: model.isPlaying, levels: levels, onGesture: model.mixGesture)
                        .frame(width: 72)
                        .help("Volume: drag up or down; Shift for fine steps; double-click resets")
                    LevelLadder(track: id, axis: .vertical, isPlaying: model.isPlaying, levels: levels)
                        .frame(width: 14)
                        .padding(.vertical, 6)
                }
                .frame(minHeight: 90, maxHeight: 150)
                VStack(spacing: 0) {
                    HStack {
                        Text("Pan").foregroundStyle(Color.sgInk2)
                        Spacer(minLength: 4)
                        Text(verbatim: PanTrack.words(value.effects.pan)).foregroundStyle(Color.sgInk).monospacedDigit()
                    }
                    .saudadeFont(.caption).lineLimit(1)
                    .accessibilityHidden(true)
                    PanTrack(title: L("\(id.title) Pan"), track: id, pan: track.effects.pan, onGesture: model.mixGesture)
                        .frame(height: metrics.isTouch ? 44 : 28)
                }
                HStack(spacing: metrics.isTouch ? 0 : SaudadeSpace.s8) {
                    key("Mute \(id.title)", .mute, track.isMuted)
                    key("Solo \(id.title)", .solo, track.isSoloed)
                    key("Lock \(id.title)", .lock, track.isLocked)
                }
            }
            .disabled(model.mixBlocker != nil)
        }
        .padding(SaudadeSpace.s12)
        .modifier(MixerCard(isSelected: model.selectedTrack == id))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mixer-\(id.rawValue)")
    }

    /// The body with its sound's name under it. The arrows go through the ready-made sounds; the
    /// picture itself opens the page, like the button below.
    private func sound(isAudible: Bool) -> some View {
        VStack(spacing: SaudadeSpace.s8) {
            Button { model.openInstrument(id) } label: {
                TrackBody(model: model, id: id, isAudible: isAudible, levels: levels)
                    .frame(minHeight: 80, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(WaxPressStyle())
            .help("Shape this instrument's sound")
            .accessibilityHidden(true)   // the Shape button does the same
            .overlay {
                HStack(spacing: 0) {
                    step(-1, "chevron.left", "Previous sound for \(id.title)")
                    Spacer(minLength: 0)
                    step(1, "chevron.right", "Next sound for \(id.title)")
                }
            }
            name(Text(verbatim: model.soundName(id)).foregroundStyle(Color.sgInk).minimumScaleFactor(0.75), .label, alignment: .center)
                .lineLimit(1)
                .accessibilityHidden(true)
            Button { model.openInstrument(id) } label: { MixerButtonLabel(title: "Shape It") }
                .buttonStyle(MixerButtonStyle(height: metrics.isTouch ? 44 : 30))
                .help("Shape this instrument's sound")
                .accessibilityLabel(L("Shape the sound of \(id.title)"))
                .accessibilityValue(model.soundName(id))
                .accessibilityIdentifier("shape-\(id.rawValue)")
        }
        .disabled(model.mixBlocker != nil)
    }

    private func step(_ way: Int, _ symbol: String, _ title: LocalizedStringKey) -> some View {
        Button { model.stepSound(way, for: id) } label: {
            Image(systemName: symbol).font(.system(size: metrics.isTouch ? 15 : 12, weight: .bold))
                .frame(width: metrics.isTouch ? 44 : 30)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(StepStyle())
        .help(Text(title))
        .accessibilityLabel(Text(title))
        .accessibilityValue(model.soundName(id))
        .accessibilityIdentifier("\(way < 0 ? "previous" : "next")-sound-\(id.rawValue)")
    }

    /// A name shrunk to fit keeps its line's height, so the lamps of all channels stay level.
    private func name(_ text: some View, _ font: SaudadeTextStyle, alignment: Alignment = .leading) -> some View {
        Text(verbatim: " ").saudadeFont(font).hidden().accessibilityHidden(true)
            .frame(maxWidth: .infinity, alignment: alignment)
            .overlay(alignment: alignment) { text.saudadeFont(font) }
    }

    private func key(_ title: LocalizedStringKey, _ kind: StageKeyToggleStyle.Kind, _ isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .toggleStyle(StageKeyToggleStyle(kind: kind, size: metrics.isTouch ? metrics.key : CGSize(width: 30, height: 24)))
            .help(Text(title))
            .frame(maxWidth: metrics.isTouch ? .infinity : nil)
    }
}

/// The arrows over the wax: quiet until pointed at.
private struct StepStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { StyledBody(configuration: configuration) }

    private struct StyledBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused
        @State private var hovered = false
        var body: some View {
            configuration.label
                .foregroundStyle(hovered || configuration.isPressed ? Color.sgInk : Color.sgInk2)
                .scaleEffect(configuration.isPressed ? 0.85 : 1)
                .opacity(isEnabled ? 1 : 0.4)
                .saudadeFocusRing(isFocused, in: RoundedRectangle(cornerRadius: 12, style: .continuous), onStage: true)
                .focusEffectDisabled()
                .onHover { hovered = $0 }
        }
    }
}

/// The wax as a button: an edge under the pointer, and it gives a little when pressed.
struct WaxPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { StyledBody(configuration: configuration) }

    private struct StyledBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hovered = false
        var body: some View {
            configuration.label
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.sgInk.opacity(isEnabled && (hovered || configuration.isPressed) ? 0.35 : 0), lineWidth: 1.5)
                }
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.4), value: configuration.isPressed)
                .focusable(false)
                .onHover { hovered = $0 }
        }
    }
}

/// The whole song: its level, and the way to its mix.
private struct SongChannel: View {
    let model: ProjectViewModel
    let levels: MixerLevels

    var body: some View {
        VStack(spacing: SaudadeSpace.s8) {
            Text("Song").saudadeFont(.displayS).foregroundStyle(Color.sgInk)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: SaudadeSpace.s8) {
                ForEach(0..<2, id: \.self) { _ in
                    LevelLadder(track: nil, axis: .vertical, isPlaying: model.isPlaying, levels: levels).frame(width: 18)
                }
            }
            .frame(minHeight: 90, maxHeight: .infinity)
            .padding(.vertical, 6)
            Button {
                model.showSongMix()
                NotificationCenter.default.post(name: .lfbShowInspector, object: nil)
            } label: { MixerButtonLabel(title: "Song Mix") }
                .buttonStyle(MixerButtonStyle(height: SaudadePlatform.current.isTouch ? 44 : 30))
                .help("Warmth, vinyl, tape and the rest of the whole song's sound")
                .accessibilityIdentifier("song-mix")
        }
        .padding(SaudadeSpace.s12)
        .modifier(MixerCard())
        .accessibilityElement(children: .contain)
    }
}

struct MixerButtonLabel: View {
    let title: LocalizedStringKey
    var body: some View {
        HStack(spacing: 4) {
            Text(title).saudadeFont(.label).lineLimit(1).minimumScaleFactor(0.8)
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.sgInk2)
        }
    }
}

/// The full-width buttons in the Mixer: a rounded rectangle on the card.
struct MixerButtonStyle: ButtonStyle {
    var height: CGFloat
    /// Picked: filled with the style's glow.
    var isOn = false

    func makeBody(configuration: Configuration) -> some View { StyledBody(configuration: configuration, height: height, isOn: isOn) }

    private struct StyledBody: View {
        let configuration: ButtonStyleConfiguration
        let height: CGFloat
        let isOn: Bool
        @Environment(\.saudadeStyle) private var style
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused
        @State private var hovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: SaudadeRadius.tile, style: .continuous)
            configuration.label
                .foregroundStyle(isOn ? style.onStageGlow : Color.sgInk)
                .padding(.horizontal, SaudadeSpace.s8)
                .frame(maxWidth: .infinity, minHeight: height)
                .background(shape.fill(isOn ? style.stageGlow : Color.sgInk.opacity(configuration.isPressed ? 0.18 : hovered ? 0.13 : 0.08)))
                .contentShape(shape)
                .opacity(isEnabled ? 1 : 0.4)
                .saudadeFocusRing(isFocused, in: shape, onStage: true)
                .focusEffectDisabled()
                .onHover { hovered = $0 }
        }
    }
}
