import SwiftUI

/// The Mixer on the Mac and the iPad, in a tray under the song's rows (which have Mute, Solo and
/// Lock): a column per instrument, then the song's. More than fit scroll sideways.
struct MixerTray: View {
    @Bindable var model: ProjectViewModel
    let snapshot: SongSnapshot
    let metrics: StageMetrics
    @State private var levels: MixerLevels

    init(model: ProjectViewModel, snapshot: SongSnapshot, metrics: StageMetrics) {
        self.model = model
        self.snapshot = snapshot
        self.metrics = metrics
        _levels = State(initialValue: MixerLevels(model))
    }

    /// The narrowest a column gets: beside the clay and its two arrows, the fader needs more on touch.
    static func columnMin(isStacked: Bool, isTouch: Bool) -> CGFloat { isTouch && !isStacked ? 152 : 136 }
    /// What the arrows, the fader and the margins take in a column with the clay beside the fader.
    static func besideMeter(isTouch: Bool) -> CGFloat {
        2 * MixerChannel.arrow(isTouch) + MixerChannel.rail(isTouch) + MixerChannel.railGap(isTouch) + SaudadeSpace.s12
    }
    static func meterWidth(column: CGFloat, isStacked: Bool, isTouch: Bool) -> CGFloat {
        isStacked ? 48 : min(max(column * 0.18, 22), column - besideMeter(isTouch: isTouch), 56)
    }
    /// What a column needs besides its clay and its fader.
    private var fixedHeight: CGFloat { metrics.isTouch ? 160 : 116 }

    /// How high the song's rows are above the tray: all of them, lower when it is tight. When even
    /// that is too much they scroll in `visible`.
    static func lanes(_ count: Int, in height: CGFloat, metrics: StageMetrics) -> (lane: CGFloat, visible: CGFloat) {
        let tray: CGFloat = metrics.isTouch ? 340 : 300, least: CGFloat = metrics.isTouch ? 44 : 30
        let room = max(height - tray, 2.5 * least), count = CGFloat(max(count, 1))
        let lane = min(max((room / count).rounded(.down), least), metrics.laneCompact)
        return (lane, min(lane * count, room))
    }

    var body: some View {
        VStack(spacing: 0) {
            BandSoundRow(model: model, height: metrics.isTouch ? 44 : 28)
                .padding(.horizontal, SaudadeSpace.s12)
                .padding(.vertical, SaudadeSpace.s8)
            TrayLine()
            GeometryReader { geo in
                let song = min(max(geo.size.width * 0.13, 112), 160)
                let share = (geo.size.width - song) / CGFloat(max(snapshot.tracks.count, 1))
                // The clay over the fader in a narrow column, if it is high enough; else beside it.
                let isStacked = share < 220 && geo.size.height - fixedHeight > 230
                let width = max(share, Self.columnMin(isStacked: isStacked, isTouch: metrics.isTouch))
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(snapshot.trackIDs) { id in
                            MixerChannel(model: model, id: id, metrics: metrics, levels: levels, isStacked: isStacked,
                                         meterWidth: Self.meterWidth(column: width, isStacked: isStacked, isTouch: metrics.isTouch)).frame(width: width)
                                .overlay(alignment: .trailing) { TrayLine(axis: .vertical) }
                        }
                        SongChannel(model: model, levels: levels, metrics: metrics).frame(width: song)
                    }
                    .frame(height: geo.size.height)
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
        }
        .modifier(MixerTrayGround())
        .modifier(MixerMetering(model: model))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mixer")
    }
}

/// The ground under the song's rows, a step lighter than theirs, with a line between the two.
struct MixerTrayGround: ViewModifier {
    func body(content: Content) -> some View {
        MixerPaletteReader { palette, _ in
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(palette.tray.color)
                .overlay(alignment: .top) { Rectangle().fill(Color.sgLineStrong).frame(height: SaudadeStroke.hairline) }
        }
    }
}

/// Between the parts of the tray, like between the song's rows.
struct TrayLine: View {
    var axis = Axis.horizontal
    var body: some View {
        Rectangle().fill(Color.sgLine)
            .frame(width: axis == .vertical ? SaudadeStroke.hairline : nil, height: axis == .horizontal ? SaudadeStroke.hairline : nil)
            .allowsHitTesting(false)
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

/// One instrument: the clay its sound looks like, with the ready-made sounds a press away on either
/// side; its volume beside its level; pan; and the sound's name, which opens its page.
struct MixerChannel: View {
    @Bindable var model: ProjectViewModel
    let id: TrackID
    let metrics: StageMetrics
    let levels: MixerLevels
    /// The clay over the fader, not beside it.
    let isStacked: Bool
    let meterWidth: CGFloat
    private var isSelected: Bool { model.selectedTrack == id }

    static func arrow(_ isTouch: Bool) -> CGFloat { isTouch ? 44 : 26 }
    static func rail(_ isTouch: Bool) -> CGFloat { isTouch ? 44 : 24 }
    /// On touch the level comes in over the rail's empty side, which is only there for the finger.
    static func railGap(_ isTouch: Bool) -> CGFloat { isTouch ? -6 : SaudadeSpace.s8 }

    var body: some View {
        let track = trackBinding(model, id), value = track.wrappedValue
        let isAudible = model.isAudible(value)
        let layout = isStacked ? AnyLayout(VStackLayout(spacing: SaudadeSpace.s8)) : AnyLayout(HStackLayout(spacing: 0))
        VStack(spacing: 0) {
            header(value)
            layout {
                sound(isAudible: isAudible)
                fader(track, isAudible: isAudible)
            }
            .frame(maxHeight: .infinity)
            pan(track)
            TrayLine()
            soundName
        }
        .disabled(model.mixBlocker != nil)
        .background { if isSelected { MixerPaletteReader { palette, _ in palette.selected.color } } }
        .overlay(alignment: .top) { if isSelected { SelectedEdge() } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mixer-\(id.rawValue)")
    }

    private func header(_ track: Track) -> some View {
        Button { model.selectTrack(id) } label: {
            HStack(spacing: 4) {
                // A narrow column gives up the drawing before the name; the shape stays.
                ViewThatFits(in: .horizontal) {
                    name { TrackGlyph(id: id, size: metrics.isTouch ? 22 : 18, onStage: true) }
                    name { TrackShapeCue(track: id, size: 10, tint: id.sgNoteColor) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: "\(Int((model.shownVolume(id) * 100).rounded()))").saudadeFont(.readout).foregroundStyle(Color.sgInk2)
                    .accessibilityHidden(true)   // the fader says it
            }
            .padding(.horizontal, SaudadeSpace.s12)
            .frame(minHeight: metrics.isTouch ? 44 : 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: localizedName(track.instrument)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(id.title)
        .accessibilityValue(localizedName(track.instrument))
        .accessibilityAddTraits(isSelected ? [.isHeader, .isSelected] : .isHeader)
    }

    private func name(@ViewBuilder _ mark: () -> some View) -> some View {
        HStack(spacing: 6) {
            mark()
            Text(id.title).saudadeFont(.headline).foregroundStyle(Color.sgInk).lineLimit(1).minimumScaleFactor(0.75)
        }
    }

    /// The arrows go through the ready-made sounds; the clay itself opens the page, like the name below.
    private func sound(isAudible: Bool) -> some View {
        let layout = isStacked ? AnyLayout(ZStackLayout()) : AnyLayout(VStackLayout(spacing: 0))
        return layout {
            wax(isAudible: isAudible)
            // Over the edges of the clay, or under it where it needs the width.
            HStack(spacing: 0) {
                step(-1, "chevron.left", "Previous sound for \(id.title)")
                if isStacked { Spacer(minLength: 0) }
                step(1, "chevron.right", "Next sound for \(id.title)")
            }
            .frame(maxHeight: isStacked ? .infinity : metrics.isTouch ? 44 : 26)
        }
        .padding(.top, SaudadeStroke.playhead)
    }

    private func wax(isAudible: Bool) -> some View {
        Button { model.openInstrument(id) } label: {
            TrackBody(model: model, id: id, isAudible: isAudible, levels: levels, ground: isSelected ? \.selected : \.tray,
                      sides: isStacked ? (metrics.isTouch ? 32 : 20) : 0)
                .frame(maxWidth: .infinity, minHeight: 56, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(WaxPressStyle())
        .help("Shape this instrument's sound")
        .accessibilityHidden(true)   // the name below does the same
    }

    private func fader(_ track: Binding<Track>, isAudible: Bool) -> some View {
        HStack(spacing: isStacked ? SaudadeSpace.s8 : Self.railGap(metrics.isTouch)) {
            VolumeRail(title: L("\(id.title) Volume"), track: id, volume: shownVolume(model, track), axis: .vertical,
                       isAudible: isAudible, onGesture: model.mixGesture)
                .frame(width: Self.rail(metrics.isTouch))
                .help("Volume: drag up or down; Shift for fine steps; double-click resets")
            LevelLadder(track: id, axis: .vertical, isPlaying: model.isPlaying, levels: levels)
                .frame(width: meterWidth)
                .allowsHitTesting(false)
                .padding(.vertical, 6)
        }
        .padding(.trailing, isStacked ? 0 : SaudadeSpace.s12)
        .frame(minHeight: 72, maxHeight: 260)
    }

    private func pan(_ track: Binding<Track>) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Pan").foregroundStyle(Color.sgInk2)
                Spacer(minLength: 4)
                Text(verbatim: PanTrack.words(track.wrappedValue.effects.pan)).foregroundStyle(Color.sgInk).monospacedDigit()
            }
            .saudadeFont(.caption).lineLimit(1)
            .accessibilityHidden(true)
            PanTrack(title: L("\(id.title) Pan"), track: id, pan: track.effects.pan, onGesture: model.mixGesture)
                .frame(height: metrics.isTouch ? 44 : 24)
        }
        .padding(.horizontal, SaudadeSpace.s12)
        .padding(.top, SaudadeSpace.s8)
        .padding(.bottom, metrics.isTouch ? 0 : 6)
    }

    private var soundName: some View {
        Button { model.openInstrument(id) } label: { TrayRowLabel(title: "Sound", value: model.soundName(id)) }
            .buttonStyle(TrayRowStyle(height: metrics.isTouch ? 44 : 34))
            .help("Shape this instrument's sound")
            .accessibilityLabel(L("Shape the sound of \(id.title)"))
            .accessibilityValue(model.soundName(id))
            .accessibilityIdentifier("shape-\(id.rawValue)")
    }

    private func step(_ way: Int, _ symbol: String, _ title: LocalizedStringKey) -> some View {
        Button { model.stepSound(way, for: id) } label: {
            Image(systemName: symbol).font(.system(size: metrics.isTouch ? 15 : 11, weight: .bold))
                .frame(width: Self.arrow(metrics.isTouch))
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(StepStyle())
        .help(Text(title))
        .accessibilityLabel(Text(title))
        .accessibilityValue(model.soundName(id))
        .accessibilityIdentifier("\(way < 0 ? "previous" : "next")-sound-\(id.rawValue)")
    }
}

/// Over the selected column, as at the side of the selected row.
private struct SelectedEdge: View {
    @Environment(\.saudadeStyle) private var style
    var body: some View { Rectangle().fill(style.stageGlow).frame(height: SaudadeStroke.playhead).allowsHitTesting(false) }
}

/// The last row of a column: what it is, what it is set to, and that it leads on.
private struct TrayRowLabel: View {
    let title: LocalizedStringKey
    var value: String?
    var body: some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(value == nil ? Color.sgInk : .sgInk2)
            Spacer(minLength: 4)
            if let value { Text(verbatim: value).foregroundStyle(Color.sgInk).minimumScaleFactor(0.75) }
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.sgInk2)
        }
        .saudadeFont(.label).lineLimit(1)
    }
}

/// A row of the tray as a button. Picked: the wash, and a check at its end.
struct TrayRowStyle: ButtonStyle {
    var height: CGFloat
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
            HStack(spacing: 6) {
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                if isOn { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(style.stageGlow) }
            }
            .foregroundStyle(Color.sgInk)
            .padding(.horizontal, SaudadeSpace.s12)
            .frame(maxWidth: .infinity, minHeight: height)
            .background {
                if isOn { style.wash }
                Color.sgInk.opacity(configuration.isPressed ? 0.12 : hovered ? 0.06 : 0)
            }
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.4)
            .saudadeFocusRing(isFocused, in: Rectangle(), onStage: true)
            .focusEffectDisabled()
            .onHover { hovered = $0 }
        }
    }
}

/// The arrows over the clay: quiet until pointed at.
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

/// The clay as a button: an edge under the pointer, and it gives a little when pressed.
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
    let metrics: StageMetrics

    var body: some View {
        VStack(spacing: 0) {
            Text("Song").saudadeFont(.headline).foregroundStyle(Color.sgInk)
                .frame(maxWidth: .infinity, minHeight: metrics.isTouch ? 44 : 36, alignment: .leading)
                .padding(.horizontal, SaudadeSpace.s12)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 6) {
                ForEach(0..<2, id: \.self) { _ in
                    LevelLadder(track: nil, axis: .vertical, isPlaying: model.isPlaying, levels: levels).frame(maxWidth: 36)
                }
            }
            .frame(maxHeight: .infinity)
            .padding(.horizontal, SaudadeSpace.s12)
            .padding(.vertical, SaudadeSpace.s8)
            TrayLine()
            Button {
                model.showSongMix()
                NotificationCenter.default.post(name: .lfbShowInspector, object: nil)
            } label: { TrayRowLabel(title: "Song Mix") }
                .buttonStyle(TrayRowStyle(height: metrics.isTouch ? 44 : 34))
                .help("Warmth, vinyl, tape and the rest of the whole song's sound")
                .accessibilityIdentifier("song-mix")
        }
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

/// The full-width buttons in the Mixer: outlined, like the keys of a track.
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
            let shape = RoundedRectangle(cornerRadius: SaudadePlatform.current.isTouch ? SaudadeRadius.tile : SaudadeRadius.control, style: .continuous)
            configuration.label
                .foregroundStyle(isOn ? style.onStageGlow : Color.sgInk)
                .padding(.horizontal, SaudadeSpace.s8)
                .frame(maxWidth: .infinity, minHeight: height)
                .background(shape.fill(isOn ? style.stageGlow : Color.sgInk.opacity(configuration.isPressed ? 0.12 : hovered ? 0.06 : 0)))
                .overlay { if !isOn { shape.strokeBorder(Color.sgLineStrong, lineWidth: SaudadeStroke.control).allowsHitTesting(false) } }
                .contentShape(shape)
                .opacity(isEnabled ? 1 : 0.4)
                .saudadeFocusRing(isFocused, in: shape, onStage: true)
                .focusEffectDisabled()
                .onHover { hovered = $0 }
        }
    }
}
