import SwiftUI

#if os(iOS)
/// iPhone's TrackCard (docs/design/saudade/components/TrackCard): a stage-coloured card per
/// instrument, header on top, lane below. The one place tracks are cards, because on a phone
/// each track is a thing you tap into.
///
/// - Header 44: glyph, shape cue, name (`headline`) and instrument (`label`, `stage-ink-2`); on
///   the right Mute, Solo and More, each a 44 × 44 target. Mute and Solo are toggles; Lock,
///   Instrument, Edit Notes and Rewrite are in More. Tap the name for the Track sheet.
/// - Lane 96 with 8 pt notes. Tap to seek; long press then drag to set the loop range (the
///   medium haptic marks the long press).
/// - Muted: lane at 28%, M filled in `stage-ink`. Soloed: S filled in `glow`. Silenced by
///   another solo: the whole card at 55%.
/// - Dynamic Type: the header grows; the lane height stays; at accessibility sizes the
///   instrument moves under the name.
struct PhoneTrackCard: View {
    @Bindable var model: ProjectViewModel
    let id: TrackID
    /// The Duo's outer display: a shorter lane.
    var isShort = false
    /// The Duo in the laptop pose: name, Mute, Solo and More beside the lane, not above it.
    var isRow = false
    /// The lane's height where the cards share out a page (the open Duo).
    var fittedLane: CGFloat?
    var isSelected = false
    var onOpenTrack: () -> Void

    @State private var loopAnchor: Double?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.saudadeStyle) private var style
    @Environment(\.colorSchemeContrast) private var contrast

    private var track: Track { model.displayedSnapshot?.track(id) ?? Track(id: id, instrument: id.defaultInstrument) }
    private var binding: Binding<Track> { trackBinding(model, id) }
    private var isRewriting: Bool { model.rewritingTrack == id }
    private var isDimmed: Bool { model.isDimmedBySolo(id) }
    private var duration: Double { max(model.duration, 1) }
    private var isEmpty: Bool { track.notes.isEmpty && !isRewriting }
    private var hasSong: Bool { model.displayedSnapshot != nil }
    private var laneHeight: CGFloat { fittedLane ?? (isShort ? 64 : SaudadeSize.Phone.trackCardLane) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous) }

    var body: some View {
        Group {
            if isRow {
                HStack(spacing: 0) {
                    header.frame(width: 264)
                    lane
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    lane
                }
            }
        }
        .background(style.stage, in: shape)
        .overlay {
            if isSelected {
                shape.strokeBorder(style.glow, lineWidth: SaudadeStroke.playhead)
            } else if contrast == .increased {
                shape.strokeBorder(Color.stageLineStrong, lineWidth: 1)
            }
        }
        .overlay { LaneFlash(isOn: model.flashing.contains(id)).clipShape(shape) }
        .opacity(isDimmed || model.isAside(id) ? 0.55 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("track-card-\(id.rawValue)")
    }

    // MARK: Header

    /// At accessibility sizes the name and instrument get the full width and the keys move to a
    /// row of their own underneath, so nothing has to truncate.
    private var header: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            titleButton
            HStack(spacing: 0) { controls }
        }
        .padding(.leading, SaudadeSpace.s12)
        .padding(.trailing, SaudadeSpace.s4)
        .frame(minHeight: SaudadeSize.Phone.trackCardHeader)
    }

    private var titleButton: some View {
            Button(action: onOpenTrack) { title }
                .buttonStyle(.plain)
                .contextMenu { moreItems }
                .accessibilityLabel("\(id.title), \(localizedName(track.instrument))")
                .accessibilityValue(statusValue)
                .accessibilityHint("Shows instrument, volume and effects")
                .accessibilityAction(named: "Edit Notes") { model.openEditor(for: id) }
                .accessibilityAction(named: isRewriting ? L("Stop Rewriting") : L("Rewrite")) { rewriteOrStop() }
    }

    @ViewBuilder private var controls: some View {
            Button { model.openInstrument(id) } label: {
                SoundPicture(track: id, sound: track.sound)
                    .frame(width: 30, height: 16)
                    .frame(width: 40, height: 32)
                    .background(Color.stageInk.opacity(0.1), in: RoundedRectangle(cornerRadius: SaudadeRadius.control, style: .continuous))
                    .frame(width: SaudadeSize.Phone.hit, height: SaudadeSize.Phone.hit)
                    .contentShape(Rectangle())
            }
                .buttonStyle(PhonePressStyle())
                .environment(\.colorScheme, .dark)
                .accessibilityLabel(L("Shape the sound of \(id.title)"))
                .accessibilityValue(model.soundName(id))
                .accessibilityIdentifier("shape-\(id.rawValue)")
                .disabled(!hasSong || !model.canOpenMixer)
            Toggle(isOn: binding.isMuted) { Text("M").accessibilityHidden(true) }
                .toggleStyle(PhoneStageKeyStyle(onFill: .stageInk, onInk: style.stage))
                .accessibilityLabel("Mute \(id.title)")
                .accessibilityIdentifier("mute-\(id.rawValue)")
                .accessibilityHint(model.mixBlocker ?? "")
                .disabled(model.mixBlocker != nil)
            Toggle(isOn: binding.isSoloed) { Text("S").accessibilityHidden(true) }
                .toggleStyle(PhoneStageKeyStyle(onFill: style.glow, onInk: style.onGlow))
                .accessibilityLabel("Solo \(id.title)")
                .accessibilityIdentifier("solo-\(id.rawValue)")
                .accessibilityHint(model.mixBlocker ?? "")
                .disabled(model.mixBlocker != nil)
            Menu { moreItems } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(Color.stageInk2)
                    .frame(width: SaudadeSize.Phone.hit, height: SaudadeSize.Phone.hit)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More for \(id.title)")
            .accessibilityIdentifier("track-more-\(id.rawValue)")
    }

    private var title: some View {
        HStack(spacing: SaudadeSpace.s8) {
            Glyph(id.glyph, line: .stageInk, accent: id.stageColor)
                .font(.system(size: 20))
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: SaudadeSpace.s4) {
                    TrackShapeCue(track: id, onStage: true)
                    Text(id.title).saudadeFont(.headline).foregroundStyle(Color.stageInk)
                        .lineLimit(2)
                    if track.isLocked {
                        Image(systemName: "lock.fill").font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.stageInk2)
                    }
                }
                if !isRow {
                    Text(localizedName(track.instrument)).saudadeFont(.label).foregroundStyle(Color.stageInk2)
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: SaudadeSize.Phone.hit, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var moreItems: some View {
        if let reason = model.mixBlocker ?? model.noteEditBlocker(for: id) { Text(verbatim: reason) }
        Toggle(isOn: binding.isLocked) {
            Label("Lock for Next Take", systemImage: "lock")
        }
        .disabled(model.mixBlocker != nil)
        Picker(selection: binding.instrument) {
            ForEach(id.instruments, id: \.name) { Text(localizedName($0.name)).tag($0.name) }
        } label: {
            Label("Instrument", systemImage: "pianokeys.inverse")
        }
        .pickerStyle(.menu)
        .disabled(model.mixBlocker != nil)
        Divider()
        Button("Edit Notes", systemImage: "pianokeys") { model.openEditor(for: id) }
            .disabled(!hasSong || model.noteEditBlocker(for: id) != nil)
        Button(isRewriting ? L("Stop Rewriting") : L("Rewrite"),
               systemImage: isRewriting ? "stop" : "arrow.triangle.2.circlepath", action: rewriteOrStop)
            .disabled(!isRewriting && (model.isGeneratorBusy || !hasSong || model.status != .ready || model.isListeningToPastVersion || model.writingBlocker != nil))
        Button("Track Settings", systemImage: "slider.horizontal.3", action: onOpenTrack)
    }

    private func rewriteOrStop() {
        if isRewriting { model.cancelRewrite() } else { model.rewrite(id) }
    }

    // MARK: Lane

    private var lane: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                if !hasSong || isEmpty { PhoneHatch(color: .stageLine) }
                if model.isLoopEnabled || loopAnchor != nil, let range = model.loopRange {
                    Rectangle().fill(style.glow.opacity(0.14))
                        .overlay(alignment: .leading) { Rectangle().fill(style.glow).frame(width: SaudadeStroke.playhead) }
                        .overlay(alignment: .trailing) { Rectangle().fill(style.glow).frame(width: SaudadeStroke.playhead) }
                        .frame(width: max(CGFloat((range.upperBound - range.lowerBound) / duration) * w, 2))
                        .offset(x: CGFloat(range.lowerBound / duration) * w)
                }
                PhoneLaneNotes(notes: track.notes, duration: duration, color: id.stageColor,
                               thickness: isShort ? 6 : SaudadeSize.Touch.note, track: id)
                    .overlay {
                        if !track.isMuted {
                            NoteGlowLayer(notes: track.notes, color: id.stageColor, isDrums: id == .drums) { n, size in
                                PhoneLaneGeometry.rect(for: n, in: track.notes, size: size, duration: duration,
                                                       thickness: isShort ? 6 : SaudadeSize.Touch.note)
                            }
                        }
                    }
                    .opacity(isRewriting && model.rewritingRange == nil ? 0.2 : (track.isMuted ? 0.28 : 1))
                    .allowsHitTesting(false)
                if let mark = model.talkMark, mark.tracks.contains(id) {
                    TalkMarkFrame(text: mark.text, color: id.stageColor, ground: style.stage, x: CGFloat(mark.range.lowerBound / duration) * w,
                                  width: CGFloat((mark.range.upperBound - mark.range.lowerBound) / duration) * w, laneWidth: w)
                }
                if hasSong && !model.isWritingStart {
                    Rectangle().fill(Color.playhead).frame(width: SaudadeStroke.playhead)
                        .offset(x: min(max(CGFloat(model.position / duration) * w - 1, 0), w - SaudadeStroke.playhead))
                        .accessibilityHidden(true)
                }
                if model.isWritingStart { SweepView(color: id.stageColor) }
                overlayPill
                    .frame(width: w, height: geo.size.height)
            }
            .animation(.easeOut(duration: 0.3), value: model.talkMark)
            .contentShape(Rectangle())
            .gesture(laneGesture(width: w))
        }
        .frame(height: laneHeight)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: isRow ? 0 : SaudadeRadius.card,
                                          bottomTrailingRadius: SaudadeRadius.card,
                                          topTrailingRadius: isRow ? SaudadeRadius.card : 0,
                                          style: .continuous))
        .accessibilityElement()
        .accessibilityLabel(L("\(id.title) lane, \(track.notes.count) notes"))
        .accessibilityValue(L("Playhead at \(formatTimecode(model.position))"))
        .accessibilityAdjustableAction { direction in
            model.nudgePlayhead(by: direction == .increment ? 5 : -5)
        }
    }

    @ViewBuilder private var overlayPill: some View {
        if isRewriting {
            if let range = model.rewritingRange {
                GeometryReader { geo in
                    SweepView(color: id.stageColor)
                        .frame(width: CGFloat((range.upperBound - range.lowerBound) / duration) * geo.size.width)
                        .offset(x: CGFloat(range.lowerBound / duration) * geo.size.width)
                }
            } else {
                SweepView(color: id.stageColor)
            }
            stagePill {
                ProgressView().controlSize(.small).tint(.stageInk)
                Text("Rewriting…")
                pillButton("Stop", action: model.cancelRewrite)
            }
        } else if hasSong && isEmpty && !model.isGenerating {
            stagePill {
                Text("No notes")
                pillButton("Write") { model.rewrite(id) }
                    .disabled(model.isGeneratorBusy || model.status != .ready || model.writingBlocker != nil)
            }
        } else if case .failed(let message, _, let scope) = model.phase, scope == id {
            stagePill {
                Image(systemName: "xmark.octagon.fill").foregroundStyle(Color.statusFailure)
                Text(message).lineLimit(1)
                pillButton("Try Again", action: model.retry)
            }
        }
    }

    /// A word to tap in the pill, with a finger's 44 pt around it.
    private func pillButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).fontWeight(.semibold).foregroundStyle(style.glow).saudadeHitTarget()
        }
    }

    private func stagePill<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: SaudadeSpace.s8) { content() }
            .saudadeFont(.caption)
            .foregroundStyle(Color.stageInk)
            .buttonStyle(.plain)
            .padding(.horizontal, SaudadeSpace.s12)
            .frame(minHeight: 32)
            .background(style.transport, in: RoundedRectangle(cornerRadius: SaudadeRadius.tile, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: SaudadeRadius.tile, style: .continuous)
                .strokeBorder(Color.stageLine, lineWidth: SaudadeStroke.hairline))
    }

    /// Tap seeks; long press then drag sets the loop range.
    private func laneGesture(width: CGFloat) -> some Gesture {
        let seconds: (CGFloat) -> Double = { x in min(max(Double(x / max(width, 1)) * duration, 0), duration) }
        let loopDrag = LongPressGesture(minimumDuration: 0.35)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                guard case .second(true, let drag?) = value else { return }
                if loopAnchor == nil {
                    loopAnchor = seconds(drag.startLocation.x)
                    PhoneHaptics.medium()
                }
                let a = loopAnchor ?? 0, b = seconds(drag.location.x)
                let lo = min(a, b), hi = max(a, b)
                model.setLoopRange(lo...max(hi, min(lo + 0.5, duration)))
            }
            .onEnded { _ in loopAnchor = nil }
        return loopDrag.exclusively(before: SpatialTapGesture().onEnded { tap in
            guard hasSong else { return }
            model.seek(to: seconds(tap.location.x))
        })
    }

    private var statusValue: String {
        var parts: [String] = []
        if isDimmed { parts.append(L("silenced by another solo")) }
        if track.isLocked { parts.append(L("locked")) }
        if isRewriting { parts.append(L("rewriting")) }
        if hasSong && isEmpty { parts.append(L("no notes")) }
        return parts.joined(separator: ", ")
    }
}

/// Diagonal hatching for a lane with no notes.
struct PhoneHatch: View {
    let color: Color
    var body: some View {
        Canvas { ctx, size in
            var x: CGFloat = -size.height
            while x < size.width {
                var path = Path()
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                ctx.stroke(path, with: .color(color), lineWidth: 1)
                x += 10
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Floating transport

/// The floating glass transport (components/Transport, iPhone): 64 pt, `radius-card`, system
/// glass tinted with the transport colour so it reads as the end of the stage. Back to start,
/// the 56 pt play disc and Loop on the left; the time (`timecode`, current in `stage-ink`,
/// duration in `stage-ink-2`); the Mixer and Versions on the right. No generator state when all is
/// well. At accessibility sizes the time shows the current time only.
struct PhoneTransport: View {
    @Bindable var model: ProjectViewModel
    /// Opens the Mixer (closes it, on the open Duo). nil in the Mixer itself.
    var onMixer: (() -> Void)? = nil
    /// nil where Versions is already on screen (the open Duo) and in the Mixer.
    var onVersions: (() -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.saudadeStyle) private var style

    private var hasSong: Bool { model.displayedSnapshot != nil }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous) }

    var body: some View {
        HStack(spacing: SaudadeSpace.s4) {
            Button { model.seek(to: model.loopRange?.lowerBound ?? 0) } label: {
                Image(systemName: "backward.end.fill")
            }
            .buttonStyle(PhoneStageIconStyle())
            .disabled(!hasSong)
            .accessibilityLabel("Back to Start")

            Button {
                model.togglePlay()
                PhoneHaptics.light()
            } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
            }
            .buttonStyle(.saudadePlayDisc)
            .disabled(!hasSong)
            .accessibilityLabel(model.isPlaying ? L("Pause") : L("Play"))
            .accessibilityIdentifier("play")

            Button {
                model.toggleLoop()
                PhoneHaptics.selection()
            } label: {
                Image(systemName: "repeat")
            }
            .buttonStyle(PhoneStageIconStyle(isOn: model.isLoopEnabled))
            .disabled(model.loopRange == nil)
            .contextMenu {
                if model.loopRange != nil {
                    Button("Clear Loop", systemImage: "xmark", action: model.clearLoop)
                }
            }
            .accessibilityLabel("Loop")
            .accessibilityValue(model.isLoopEnabled ? L("On") : L("Off"))
            .accessibilityAddTraits(model.isLoopEnabled ? .isSelected : [])

            time
                .padding(.leading, SaudadeSpace.s4)
            Spacer(minLength: 0)

            if let onMixer {
                Button(action: onMixer) { Image(systemName: "slider.vertical.3") }
                    .buttonStyle(PhoneStageIconStyle(isOn: model.isMixerOpen))
                    .disabled(!model.canOpenMixer)
                    .accessibilityLabel("Mixer")
                    .accessibilityHint("The sound of each instrument and of the whole song")
                    .accessibilityAddTraits(model.isMixerOpen ? .isSelected : [])
                    .accessibilityIdentifier("mixer")
            }
            if let onVersions {
                Button(action: onVersions) { Image(systemName: "clock.arrow.circlepath") }
                    .buttonStyle(PhoneStageIconStyle())
                    .accessibilityLabel("Versions")
                    .accessibilityIdentifier("versions")
            }
        }
        .padding(.horizontal, SaudadeSpace.s4)
        .frame(minHeight: SaudadeSize.Phone.transport)
        .saudadeGlass(in: shape, tint: style.transport.opacity(0.82), solid: style.transport, edge: Color.stageLineStrong)
        .environment(\.colorScheme, .dark)   // the transport continues the stage: dark in every appearance
        .modifier(Invitation(model: model, onMixer: onMixer, hasVersions: onVersions != nil))
    }

    /// The Mixer's invitation, where there is a button for it.
    private struct Invitation: ViewModifier {
        let model: ProjectViewModel
        let onMixer: (() -> Void)?
        let hasVersions: Bool
        func body(content: Content) -> some View {
            if let onMixer {
                content.mixerInvitation(model, fromEnd: SaudadeSpace.s4 + SaudadeSize.Phone.hit / 2 + (hasVersions ? SaudadeSize.Phone.hit + SaudadeSpace.s4 : 0), open: onMixer)
            } else { content }
        }
    }

    private var time: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(formatTimecode(model.position))
                .saudadeFont(.timecode)
                .foregroundStyle(Color.stageInk)
                .monospacedDigit()
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            if !typeSize.isAccessibilitySize {
                Text(formatTimecode(model.duration))
                    .saudadeFont(.meta)
                    .foregroundStyle(Color.stageInk2)
                    .monospacedDigit()
            }
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Time")
        .accessibilityValue(L("\(formatTimecode(model.position)) of \(formatTimecode(model.duration))"))
        .accessibilityAdjustableAction { direction in
            model.nudgePlayhead(by: direction == .increment ? 5 : -5)
        }
        .accessibilityIdentifier("transport-time")
    }
}
#endif
