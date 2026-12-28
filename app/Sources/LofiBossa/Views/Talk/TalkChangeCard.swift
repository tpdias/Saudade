import SwiftUI

/// What a turn changed, one row each ("Drums volume  75 → 60"), and its Undo. A turn that asks
/// first shows the question and its two buttons instead of (or after) the rows.
struct TalkChangeCard: View {
    @Bindable var model: ProjectViewModel
    let turn: SongChat.Turn
    /// The newest card has its buttons; older ones a quieter text Undo, so they don't read as
    /// disabled copies of it.
    let isNewest: Bool
    @Environment(\.saudadeStyle) private var style

    private var chat: SongChat { model.chat }
    private var made: [AppliedChange] { turn.outcome.made }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(turn.outcome.applied) { change in
                TalkChangeRow(model: model, change: change)
                Divider().overlay(Color.hairline)
            }
            if turn.state == .thinking, let waiting = turn.waiting {
                TalkWaitingRow(text: waiting)
                Divider().overlay(Color.hairline)
            }
            if let confirm = turn.outcome.confirmation {
                VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                    Text(confirm.question).saudadeFont(.headline).foregroundStyle(.ink)
                    HStack(spacing: SaudadeSpace.s8) {
                        Button(confirm.button) { chat.confirm(turn.id) }
                            .buttonStyle(.glassProminent)
                            .accessibilityIdentifier("talk-confirm")
                        Button("Not Now") { chat.notNow(turn.id) }
                            .buttonStyle(.glass)
                    }
                }
                .padding(.vertical, SaudadeSpace.s12)
            }
            if isNewest, turn.state == .answered, let before = turn.mixBefore, let song = model.displayedSnapshot {
                let own = MixState(song)
                TalkSwitch(options: [(L("Before"), before), (L("After"), own)], selected: model.talkMix ?? own) { model.listen(toMix: $0, own: own) }
                    .padding(.top, SaudadeSpace.s8)
            }
            if isNewest, turn.canUndo { buttons } else if !made.isEmpty { footer }
        }
        .padding(.horizontal, SaudadeSpace.s12)
        .saudadeGlass(in: .rect(cornerRadius: 18))
        .opacity(turn.isUndone ? 0.55 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilitySummary)
    }

    /// Less, More and Undo, all in words. Below each other when the words don't fit side by side.
    private var buttons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: SaudadeSpace.s8) { buttonList }
            VStack(spacing: SaudadeSpace.s8) { buttonList }
        }
        .padding(.vertical, SaudadeSpace.s8)
    }

    @ViewBuilder private var buttonList: some View {
        if chat.canAdjust(turn) {
            wide(L("Less (change)")) { chat.adjust(turn.id, .less) }
                .disabled(!chat.canAdjust(turn, .less))
                .accessibilityLabel(L("Less of this change"))
                .accessibilityIdentifier("talk-less")
            wide(L("More (change)")) { chat.adjust(turn.id, .more) }
                .disabled(!chat.canAdjust(turn, .more))
                .accessibilityLabel(L("More of this change"))
                .accessibilityIdentifier("talk-more")
        }
        wide(L("Undo")) { chat.undo(turn.id) }
            .accessibilityLabel(L("Undo these changes"))
            .accessibilityIdentifier("talk-undo")
    }

    private func wide(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).saudadeFont(.label).lineLimit(1).fixedSize()
                .frame(maxWidth: .infinity, minHeight: StageMetrics.current.isTouch ? 32 : 20)
        }
        .buttonStyle(.glass)
    }

    private var footer: some View {
        HStack {
            Text(turn.isUndone ? L("Undone") : made.count == 1 ? L("1 change") : L("\(made.count) changes"))
                .saudadeFont(.caption).foregroundStyle(.ink2)
            Spacer()
            if turn.canUndo {
                Button("Undo") { chat.undo(turn.id) }
                    .buttonStyle(.borderless)
                    .saudadeFont(.label)
                    .foregroundStyle(style.accent)
                    .help("Takes back these changes, and every change asked for after them")
                    .accessibilityLabel(L("Undo these changes"))
                    .accessibilityIdentifier("talk-undo")
            }
        }
        .padding(.vertical, SaudadeSpace.s8)
    }

    private var accessibilitySummary: String {
        let rows = turn.outcome.applied.map { c in
            [c.label, c.before.map { L("from \($0)") }, c.after.map { c.kind == .skipped ? $0 : L("to \($0)") }]
                .compactMap { $0 }.joined(separator: " ")
        }
        return ([L("Changes")] + rows + (turn.isUndone ? [L("Undone")] : [])).joined(separator: ", ")
    }
}

/// The part of the message that is still being worked out.
private struct TalkWaitingRow: View {
    let text: String
    private var track: TrackID? { OfflineChat.track(in: text) }

    var body: some View {
        HStack(spacing: SaudadeSpace.s8) {
            Group {
                if let track { TrackShapeCue(track: track, size: 9) } else { ProgressView().controlSize(.mini) }
            }
            .frame(width: 14)
            Text(text).saudadeFont(.label).foregroundStyle(.ink2).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Finding…").saudadeFont(.caption).foregroundStyle(.ink2).fixedSize()
        }
        .frame(minHeight: 32)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("talk-waiting")
    }
}

struct TalkChangeRow: View {
    @Bindable var model: ProjectViewModel
    let change: AppliedChange
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        HStack(spacing: SaudadeSpace.s8) {
            icon.frame(width: 14)
            Text(change.label)
                .saudadeFont(.label)
                .foregroundStyle(change.kind == .skipped ? .ink2 : .ink)
                .strikethrough(change.kind == .skipped, color: .ink3)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            // The readout keeps to one line; the label wraps first. A skip reason may wrap.
            Text(value)
                .saudadeFont(change.kind == .skipped ? .caption : .readout)
                .monospacedDigit()
                .foregroundStyle(.ink2)
                .multilineTextAlignment(.trailing)
                .lineLimit(change.kind == .skipped ? 3 : 1)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: change.kind != .skipped, vertical: true)
        }
        .frame(minHeight: 32)
    }

    @ViewBuilder private var icon: some View {
        if change.kind == .writing, isWriting, let track = change.track {
            Circle().fill(track.inkColor).frame(width: 8, height: 8)
                .opacity(pulse ? 0.25 : 1)
                .onAppear {
                    guard !reduceMotion else { return }
                    withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { pulse = true }
                }
                .accessibilityHidden(true)
        } else if let track = change.track {
            TrackShapeCue(track: track, size: 9)
        } else {
            Image(systemName: Self.symbol(change.action))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.ink2)
                .accessibilityHidden(true)
        }
    }

    /// Writing jobs show where they are now: writing, in line, or done.
    private var isWriting: Bool {
        guard let track = change.track else { return model.isGenerating || model.isQueued }
        return model.rewritingTrack == track || model.rewriteSlot(of: track) != nil
    }

    private var value: String {
        // Two names side by side leave no room for the label.
        if change.action == .sound, change.kind == .mix, let after = change.after { return after }
        if change.kind == .writing {
            if let track = change.track {
                if model.rewritingTrack == track { return L("Writing") }
                if let slot = model.rewriteSlot(of: track) {
                    return L("#\(slot + (model.isGenerating || model.rewritingTrack != nil ? 1 : 0)) in line")
                }
                return L("Done")
            }
            if model.isGenerating { return change.after ?? L("Writing") }
            if model.isQueued { return L("In line") }
            return L("Done")
        }
        switch (change.before, change.after) {
        case let (b?, a?): return "\(b) → \(a)"
        case let (nil, a?): return a
        default: return ""
        }
    }

    static func symbol(_ action: ChatAction) -> String {
        switch action {
        case .tempo: "metronome"
        case .key, .mode: "music.note"
        case .busyness, .noteLength: "chart.bar"
        case .groove: "waveform.path"
        case .dynamics, .volume, .mute, .unmute: "speaker.wave.2"
        case .background: "cloud.rain"
        case .vinyl: "record.circle"
        case .wobble, .pump, .tape, .warmth, .reverb, .echo, .grit: "dial.medium"
        case .sound, .synth, .start, .fade, .punch, .shimmer, .tremble, .width, .low, .high: "waveform"
        case .rewrite, .newTake, .style: "sparkles"
        case .extend: "arrow.right.to.line"
        case .addTrack, .removeTrack: "plus.square.on.square"
        case .rename: "pencil"
        case .undo: "arrow.uturn.backward"
        }
    }
}
