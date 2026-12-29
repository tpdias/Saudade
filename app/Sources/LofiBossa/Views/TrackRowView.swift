import SwiftUI

/// One instrument on the Mac and iPad stage (components/TrackRow): a tag column on the stage,
/// then its NoteLane. No card; rows are separated by `stage-line`. Sizes come from `metrics`.
///
/// States are derived, never stored:
///   selected    the track the menu commands act on: a 2 pt glow edge and the wash on the tag
///   muted       the lane at 28%, the name stays full; the M key filled
///   soloed      the S key filled with the glow; other tracks dim to 28%
///   locked      the lock key filled; Generate keeps the track; the lane is unchanged
///   writing     the write head crosses the lane; the tag shows progress (or "Kept")
///   empty       no notes: a one-click "Write <track>"
/// Keyboard, with the tag focused: M, S, L toggle mute, solo and lock; R rewrites; Return edits.
struct TrackRowView: View {
    @Binding var track: Track
    let duration: Double
    /// The stretch of the song the lane shows (the stage's timeline zoom).
    var window = TimelineWindow()
    var grid: BeatGrid? = nil
    var metrics: StageMetrics = .current
    /// What its sound is called, once it isn't as recorded.
    var soundName: String? = nil
    var isSelected = false
    var isDimmedBySolo = false
    var isRewriting = false
    var rewritingRange: ClosedRange<Double>? = nil   // set when only part of the track is rewritten
    /// The whole song is being written; locked tracks are kept.
    var isGeneratingSong = false
    /// A long take written in parts: its notes are shown up to here, the rest is still being written.
    var writtenUpTo: Double? = nil
    /// When the current write began (nil while the generator is starting).
    var writeStartedAt: Date? = nil
    var isGeneratorBusy = false
    /// Why a rewrite can't be asked for under the tutorial (nil = it can).
    var writingBlocker: String? = nil
    /// This track's place in the rewrite line (1 = next), nil = not waiting.
    var rewriteSlot: Int? = nil
    var compact = false                       // true while the piano roll or the Mixer is open
    /// Why the mix, or this track's notes, can't be changed right now (nil = they can).
    var mixBlocker: String? = nil
    var editBlocker: String? = nil
    var onSeek: (Double) -> Void = { _ in }
    /// Opens the piano roll on this track.
    var onSelect: () -> Void = {}
    /// Makes this the selected track (the one the Track menu acts on).
    var onFocusTrack: () -> Void = {}
    /// What a click on the tag does; nil: selects the track.
    var onTapTag: (() -> Void)? = nil
    /// Opens the instrument's page in the Mixer.
    var onShapeSound: () -> Void = {}
    var onRewrite: () -> Void = {}
    var onCancelRewrite: () -> Void = {}
    var onResetEffects: () -> Void = {}
    var onRemove: (() -> Void)? = nil
    /// Moves the playhead by whole beats (the lane's adjustable action).
    var onNudgePlayhead: (Int) -> Void = { _ in }
    // Section editing (see SectionSelectable)
    var sectionSelection: ClosedRange<Double>? = nil
    /// The part Talk just changed.
    var talkMark: TalkMark? = nil
    var sectionsEnabled = false
    var canPasteSection = false
    var sectionBarBelow = false
    var showsSectionLabels = false
    var onSelectSection: (Double, Double) -> Void = { _, _ in }
    var onMoveSection: (Double) -> Void = { _ in }
    var onSectionAction: (SectionAction) -> Void = { _ in }

    @State private var hovered = false
    @FocusState private var tagFocused: Bool
    @Environment(\.saudadeStyle) private var style

    private var isWritingLane: Bool { (isRewriting && rewritingRange == nil) || (isGeneratingSong && !track.isLocked && writtenUpTo == nil) }
    private var isEmpty: Bool { track.notes.isEmpty && !isWritingLane && !isRewriting }
    private var laneOpacity: Double {
        if isWritingLane { return 0.2 }
        return track.isMuted || isDimmedBySolo ? 0.28 : 1
    }
    private var showsTools: Bool { metrics.isTouch || hovered || tagFocused }

    var body: some View {
        HStack(spacing: 0) {
            tag
            Rectangle().fill(Color.sgLine).frame(width: SaudadeStroke.hairline)
            lane
        }
        .frame(height: compact ? metrics.laneCompact : nil)
        .frame(minHeight: compact ? nil : metrics.laneMin)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.sgLine).frame(height: SaudadeStroke.hairline) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(track.id.title) track")
    }

    // MARK: Tag column

    private var tag: some View {
        VStack(alignment: .leading, spacing: metrics.isTouch ? 10 : 4) {   // on touch, 44 pt between the rows of buttons
            HStack(spacing: 6) {
                TrackGlyph(id: track.id, size: metrics.isTouch ? 22 : 18, onStage: true)
                Text(track.id.title)
                    .saudadeFont(.headline)
                    .foregroundStyle(Color.sgInk)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                keys
            }
            if !compact {
                HStack(spacing: 4) {
                    instrumentMenu
                    Spacer(minLength: 0)
                    tools.opacity(showsTools ? 1 : 0)
                        .overlay(alignment: .trailing) {
                            if let soundName, !showsTools {
                                Text(verbatim: soundName).saudadeFont(.caption).foregroundStyle(track.id.sgNoteColor)
                                    .lineLimit(1).minimumScaleFactor(0.75)
                                    .allowsHitTesting(false)
                            }
                        }
                }
                volumeOrProgress
            }
        }
        .padding(.horizontal, metrics.isTouch ? 10 : SaudadeSpace.s12)
        .padding(.vertical, compact ? 0 : (metrics.isTouch ? 6 : SaudadeSpace.s8))
        .frame(width: metrics.tagWidth)
        .frame(maxHeight: .infinity)
        .background(tagBackground)
        .overlay(alignment: .leading) {
            if isSelected { Rectangle().fill(style.stageGlow).frame(width: SaudadeStroke.playhead) }
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture(perform: onTapTag ?? onFocusTrack)
        .saudadeFocusContainer(tagFocused)
        .focusable()
        .focused($tagFocused)
        .focusEffectDisabled()
        .saudadeFocusRing(tagFocused, in: Rectangle(), onStage: true)
        .onChange(of: tagFocused) { _, focused in if focused { onFocusTrack() } }
        .onKeyPress(phases: .down, action: handleTagKey)
        .contextMenu { tagMenu }
        .accessibilityAction(named: track.isMuted ? L("Unmute") : L("Mute")) { track.isMuted.toggle() }
        .accessibilityAction(named: track.isSoloed ? L("Unsolo") : L("Solo")) { track.isSoloed.toggle() }
        .accessibilityAction(named: "Edit Notes", onSelect)
        .accessibilityAction(named: "Rewrite") { if !isGeneratorBusy, writingBlocker == nil { onRewrite() } }
    }

    private var tagBackground: some View {
        ZStack {
            style.ground
            if isSelected { style.wash }
            if hovered { Color.sgInk.opacity(0.06) }
        }
    }

    private var keys: some View {
        HStack(spacing: metrics.isTouch ? 8 : 4) {
            Toggle(isOn: $track.isLocked) { Text("Lock") }
                .toggleStyle(StageKeyToggleStyle(kind: .lock, size: metrics.key))
                .help(mixBlocker ?? (track.isLocked ? L("Locked: the next Generate keeps this track (L)")
                                                    : L("Lock to keep this track on the next Generate (L)")))
                .accessibilityHint("A locked track stays as it is on the next Generate")
            Toggle(isOn: $track.isMuted) { Text("Mute") }
                .toggleStyle(StageKeyToggleStyle(kind: .mute, size: metrics.key))
                .help(mixBlocker ?? L("Mute (M)"))
            Toggle(isOn: $track.isSoloed) { Text("Solo") }
                .toggleStyle(StageKeyToggleStyle(kind: .solo, size: metrics.key))
                .help(mixBlocker ?? L("Solo (S)"))
        }
        .disabled(mixBlocker != nil)
    }

    private var instrumentMenu: some View {
        Menu {
            Picker("Instrument", selection: $track.instrument) {
                ForEach(track.id.instruments, id: \.name) { Text(localizedName($0.name)).tag($0.name) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 3) {
                Text(localizedName(track.instrument)).lineLimit(1).truncationMode(.tail)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .saudadeFont(.label)
            .foregroundStyle(Color.sgInk2)
            .frame(minHeight: metrics.isTouch ? SaudadeSize.Touch.hit : nil)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        // On a touch screen at a large text size the name is cut ("Electric Pi…") rather than
        // pushing the whole tag column past the edge of the screen.
        .fixedSize(horizontal: !metrics.isTouch, vertical: true)
        .padding(.vertical, metrics.isTouch ? (metrics.iconButton - SaudadeSize.Touch.hit) / 2 : 0)   // 44 pt to hit, laid out as one of the tools
        .disabled(mixBlocker != nil)
        .help(mixBlocker ?? "")
        .accessibilityLabel("Instrument")
        .accessibilityValue(localizedName(track.instrument))
    }

    private var tools: some View {
        HStack(spacing: metrics.isTouch ? 8 : 2) {
            Button(action: onShapeSound) {
                SoundPicture(track: track.id, sound: track.sound).frame(width: metrics.iconButton - 6, height: metrics.iconButton * 0.5)
            }
                .buttonStyle(StageIconButtonStyle(size: metrics.iconButton, isOn: track.sound != nil))
                .disabled(mixBlocker != nil || writingBlocker != nil)
                .help(mixBlocker ?? writingBlocker ?? L("Shape this instrument's sound"))
                .accessibilityLabel(L("Shape the sound of \(track.id.title)"))
                .accessibilityValue(soundName ?? localizedName("Natural"))
            if isRewriting || rewriteSlot != nil {
                Button(action: onCancelRewrite) { Image(systemName: isRewriting ? "stop.fill" : "hourglass") }
                    .buttonStyle(StageIconButtonStyle(size: metrics.iconButton))
                    .help(isRewriting ? "Stop rewriting" : "Waiting in line; click to leave")
                    .accessibilityLabel(isRewriting ? "Stop rewriting \(track.id.title)" : "Leave the line for \(track.id.title)")
            } else {
                Button(action: onRewrite) { Image(systemName: "arrow.triangle.2.circlepath") }
                    .buttonStyle(StageIconButtonStyle(size: metrics.iconButton))
                    .disabled(isGeneratorBusy || writingBlocker != nil)
                    .help(writingBlocker ?? L("Rewrite this part to fit the others (R)"))
                    .accessibilityLabel("Rewrite \(track.id.title)")
            }
        }
    }

    @ViewBuilder private var volumeOrProgress: some View {
        if let slot = rewriteSlot, !isRewriting {
            Label("#\(slot) in line", systemImage: "hourglass")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.sgInk2)
                .frame(height: 16)
        } else if isWritingLane || isRewriting || (isGeneratingSong && track.isLocked) {
            TagWriteProgress(track: track.id, startedAt: writeStartedAt, expected: isGeneratingSong ? 40 : 5,
                             isKept: isGeneratingSong && track.isLocked)
                .frame(height: 16)
        } else {
            HStack(spacing: 6) {
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 10)).foregroundStyle(Color.sgInk2)
                    .accessibilityHidden(true)
                if showsTools || metrics.isTouch {
                    Slider(value: $track.volume, in: 0...1)
                        .controlSize(.mini)
                        .tint(track.id.sgNoteColor)
                        .disabled(mixBlocker != nil)
                        .help(mixBlocker ?? "")
                        .accessibilityLabel("\(track.id.title) volume")
                        .accessibilityValue("\(Int(track.volume * 100)) percent")
                } else {
                    Spacer(minLength: 0)
                }
                Text(verbatim: "\(Int((track.volume * 100).rounded()))")
                    .saudadeFont(.readout).foregroundStyle(Color.sgInk2)
                    .frame(width: 28, alignment: .trailing)
                    .accessibilityHidden(true)
            }
            .frame(height: metrics.isTouch ? 24 : 16)
        }
    }

    @ViewBuilder private var tagMenu: some View {
        if let reason = mixBlocker ?? editBlocker { Text(verbatim: reason) }
        Button { onSelect() } label: { Label("Edit Notes", systemImage: "pianokeys") }
            .disabled(editBlocker != nil)
        Button { onRewrite() } label: { Label("Rewrite \(track.id.title)", systemImage: "arrow.triangle.2.circlepath") }
            .disabled(isGeneratorBusy || writingBlocker != nil)
        if isRewriting {
            Button { onCancelRewrite() } label: { Label("Stop Rewriting", systemImage: "stop") }
        }
        Divider()
        Group {
            Toggle("Lock", isOn: $track.isLocked)
            Toggle("Mute", isOn: $track.isMuted)
            Toggle("Solo", isOn: $track.isSoloed)
            Divider()
            Picker("Instrument", selection: $track.instrument) {
                ForEach(track.id.instruments, id: \.name) { Text(localizedName($0.name)).tag($0.name) }
            }
            Button(action: onShapeSound) { Label("Shape Sound…", systemImage: "waveform.path") }.disabled(writingBlocker != nil)
            Button("Reset Effects", action: onResetEffects).disabled(track.effects.isNeutral)
        }
        .disabled(mixBlocker != nil)
        if let onRemove {
            Divider()
            Button(role: .destructive, action: onRemove) { Label("Remove Track", systemImage: "minus.circle") }
        }
    }

    private func handleTagKey(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        switch press.key {
        case .return: onSelect(); return .handled
        default: break
        }
        switch Self.tagKey(press.characters, mixBlocked: mixBlocker != nil, canRewrite: !isGeneratorBusy && writingBlocker == nil) {
        case .mute: track.isMuted.toggle(); StageHaptics.impactLight()
        case .solo: track.isSoloed.toggle(); StageHaptics.impactLight()
        case .lock: track.isLocked.toggle(); StageHaptics.impactLight()
        case .rewrite: onRewrite()
        case nil: return .ignored
        }
        return .handled
    }

    enum TagKey { case mute, solo, lock, rewrite }

    /// What a letter does on the focused track; nil when it does nothing now.
    nonisolated static func tagKey(_ characters: String, mixBlocked: Bool, canRewrite: Bool) -> TagKey? {
        switch characters.lowercased() {
        case "m": mixBlocked ? nil : .mute
        case "s": mixBlocked ? nil : .solo
        case "l": mixBlocked ? nil : .lock
        case "r": canRewrite ? .rewrite : nil
        default: nil
        }
    }

    // MARK: Lane

    private var lane: some View {
        ZStack {
            style.ground
            NoteLaneView(notes: track.notes, duration: duration, window: window,
                         color: track.id.sgNoteColor, onSeek: onSeek, grid: grid,
                         glows: !track.isMuted && !isDimmedBySolo, isDrums: track.id == .drums, track: track.id,
                         noteThickness: SaudadeSize.noteThickness(), dimsAhead: true)
                .opacity(laneOpacity)
                .accessibilityHidden(true)
            if isWritingLane {
                WritingWave(color: track.id.sgNoteColor, startedAt: writeStartedAt, expected: isGeneratingSong ? 40 : 5)
                WriteHead(startedAt: writeStartedAt, expected: isGeneratingSong ? 40 : 5)
            } else if isRewriting, let range = rewritingRange {
                rangeWriteOverlay(range)
            } else if let writtenUpTo, writtenUpTo < duration - 0.5 {
                rangeWriteOverlay(writtenUpTo...duration)
            }
            if let talkMark {
                GeometryReader { geo in
                    TalkMarkFrame(text: talkMark.text, color: track.id.sgNoteColor, ground: style.ground,
                                  x: window.x(for: talkMark.range.lowerBound, width: geo.size.width, duration: duration),
                                  width: window.width(of: talkMark.range.upperBound - talkMark.range.lowerBound, width: geo.size.width, duration: duration),
                                  laneWidth: geo.size.width)
                }
            }
            if isEmpty { EmptyLane(trackName: track.id.title, action: onRewrite).disabled(writingBlocker != nil) }
        }
        .animation(.easeOut(duration: 0.3), value: talkMark)
        .clipped()   // zoomed in, notes past the edges stay inside the lane
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onSelect)   // double-click opens the piano roll
        .help(editBlocker ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(track.id.title)
        .accessibilityValue(laneAccessibilityValue)
        .accessibilityHint("Swipe up or down to move the playhead by a beat")
        .accessibilityAdjustableAction { direction in
            onNudgePlayhead(direction == .increment ? 1 : -1)
        }
        .accessibilityChartDescriptor(NoteContourDescriptor(title: track.id.title, notes: track.notes, duration: duration))
        // After the lane became one element, so the section bar's buttons stay reachable.
        .modifier(SectionSelectable(
            track: track.id, duration: duration, selection: sectionSelection,
            isEnabled: sectionsEnabled && !compact, canPaste: canPasteSection,
            grid: ProjectViewModel.sectionGrid, window: window,
            barBelow: sectionBarBelow, showsBarLabels: showsSectionLabels, writingBlocker: writingBlocker,
            onSelect: onSelectSection, onMove: onMoveSection, onAction: onSectionAction))
    }

    /// "42 notes, muted, selected 0:28 to 0:44".
    private var laneAccessibilityValue: String {
        var parts = [L("\(track.notes.count) notes")]
        if track.isMuted { parts.append(L("muted")) }
        if track.isSoloed { parts.append(L("soloed")) }
        if track.isLocked { parts.append(L("locked")) }
        if isWritingLane || isRewriting { parts.append(L("writing")) }
        if let s = sectionSelection {
            parts.append(L("selected \(formatTimecode(s.lowerBound)) to \(formatTimecode(s.upperBound))"))
        }
        return parts.joined(separator: ", ")
    }

    /// The write head over just the stretch being rewritten; the rest of the lane stays as it is.
    private func rangeWriteOverlay(_ range: ClosedRange<Double>) -> some View {
        GeometryReader { geo in
            let x = window.x(for: range.lowerBound, width: geo.size.width, duration: duration)
            let w = max(window.width(of: range.upperBound - range.lowerBound, width: geo.size.width, duration: duration), 2)
            ZStack {
                style.ground.opacity(0.75)
                WriteHead(startedAt: writeStartedAt, expected: 5)
            }
            .frame(width: w)
            .clipped()
            .offset(x: x)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Keys

/// Mute, solo and lock keys on the stage: toggles with state, not colours. Off is a 1 pt
/// `stage-line-strong` outline; on fills (mute `stage-ink-2`, solo `stageGlow`, lock `stage-ink`).
struct StageKeyToggleStyle: ToggleStyle {
    enum Kind { case mute, solo, lock }
    var kind: Kind
    var size = CGSize(width: 24, height: 20)

    func makeBody(configuration: Configuration) -> some View {
        StyledBody(configuration: configuration, kind: kind, size: size)
    }

    private struct StyledBody: View {
        let configuration: Configuration
        let kind: Kind
        let size: CGSize
        @Environment(\.saudadeStyle) private var style
        @Environment(\.isFocused) private var isFocused
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let on = configuration.isOn
            let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
            Button {
                configuration.isOn.toggle()
                StageHaptics.impactLight()
            } label: {
                symbol
                    .font(.system(size: size.height >= 30 ? 13 : 10, weight: .bold))
                    .foregroundStyle(on ? onInk : Color.sgInk2)
                    .frame(width: size.width, height: size.height)
                    .background(shape.fill(on ? fill : .clear))
                    .overlay(shape.strokeBorder(on ? .clear : Color.sgLineStrong, lineWidth: SaudadeStroke.control))
                    .saudadeHitTarget(shape)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .opacity(isEnabled ? 1 : 0.4)
            .saudadeFocusRing(isFocused, in: shape, onStage: true)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
            }
        }

        @ViewBuilder private var symbol: some View {
            switch kind {
            case .mute: Text(verbatim: "M")
            case .solo: Text(verbatim: "S")
            case .lock: Image(systemName: configuration.isOn ? "lock.fill" : "lock.open")
            }
        }

        private var fill: Color {
            switch kind {
            case .mute: .sgInk2
            case .solo: style.stageGlow
            case .lock: .sgInk
            }
        }

        private var onInk: Color {
            switch kind {
            case .solo: style.onStageGlow
            case .mute, .lock: style.ground
            }
        }
    }
}

// MARK: - Small pieces

/// A track's shape cue and glyph (Saudade's own for the core four, an SF Symbol for keys, lead
/// and vibes), standing alone: no tile. In chrome they take `track-<name>-ink`; on the stage the
/// stage colour.
struct TrackGlyph: View {
    let id: TrackID
    var size: CGFloat = 26
    var onStage = false

    private var color: Color { onStage ? id.sgNoteColor : id.inkColor }

    var body: some View {
        HStack(spacing: max(size * 0.14, 2)) {
            TrackShapeCue(track: id, size: max(size * 0.46, 8), tint: color)
            Glyph(id.glyph, line: color)
                .font(.system(size: id.glyph.isSystem ? size * 0.55 : size * 0.78))
        }
        .frame(height: size)
        .accessibilityHidden(true)
    }
}

/// A lane with no notes: a quiet line and a one-click "Write <track>".
struct EmptyLane: View {
    let trackName: String
    let action: () -> Void
    @Environment(\.saudadeStyle) private var style
    var body: some View {
        HStack(spacing: 8) {
            Text("No notes").saudadeFont(.label).foregroundStyle(Color.sgInk2)
            Button("Write \(trackName)", action: action)
                .buttonStyle(.plain)
                .saudadeFont(.label)
                .foregroundStyle(style.stageGlow)
        }
        .padding(.horizontal, 12).frame(height: 28)
    }
}

/// Soft coloured band that travels across a lane while it is written (the iPhone and Duo cards;
/// the Mac and iPad stage use `WriteHead`). Honours Reduce Motion by holding a static tint.
struct SweepView: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        if reduceMotion {
            color.opacity(0.18)
        } else {
            TimelineView(.animation) { timeline in
                GeometryReader { geo in
                    let t = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
                    LinearGradient(colors: [.clear, color.opacity(0.32), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: geo.size.width * 0.35)
                        .offset(x: -geo.size.width * 0.35 + (geo.size.width * 1.35) * t)
                }
            }
            .allowsHitTesting(false)
        }
    }
}
