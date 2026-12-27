import SwiftUI

/// Talk to your song: the conversation (the Mac and iPad inspector's Talk tab, the iPhone Talk
/// sheet, the Duo's Talk panel). Each message's changes are made at once and shown on a card
/// with one Undo; big ones wait for a tap. Read on the device.
struct TalkView: View {
    @Bindable var model: ProjectViewModel
    @State private var draft = ""
    @FocusState private var fieldFocused: Bool
    @Environment(\.saudadeStyle) private var style
    /// Optional: the render tests draw Talk without a session.
    @Environment(AppSession.self) private var session: AppSession?

    private var chat: SongChat { model.chat }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: SaudadeSpace.s12) {
                        if let note = chat.keywordNote {
                            Label(note, systemImage: "info.circle")
                                .saudadeFont(.caption).foregroundStyle(.ink2)
                                .accessibilityIdentifier("talk-keyword-note")
                        }
                        if chat.turns.isEmpty {
                            TalkEmptyState(suggestions: chat.starterSuggestions, send: send)
                        }
                        ForEach(chat.turns) { turn in
                            TalkTurnView(model: model, turn: turn, isLast: turn.id == chat.turns.last?.id, send: send)
                                .id(turn.id)
                                // The tutorial's confetti comes from the newest change.
                                .modifier(TalkTutorialAnchor(isNewest: turn.id == chat.turns.last?.id))
                        }
                    }
                    .padding(SaudadeSpace.s16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: chat.turns.last?.state) { _, state in
                    if let id = chat.turns.last?.id {
                        withAnimation(SaudadeMotion.moveAnimation) { proxy.scrollTo(id, anchor: .bottom) }
                    }
                    if state == .answered, let turn = chat.turns.last { announce(turn) }
                    if case .failed(let why) = state { announce(why) }
                }
            }
            // The tutorial steps aside while a reply is read; its Skip stays, between the
            // messages and the field.
            if let onboarding = session?.onboarding, onboarding.talkIsReading {
                LoneSkip(onboarding: onboarding)
                    .frame(maxWidth: .infinity)
                    .padding(.top, SaudadeSpace.s4)
            }
            inputBar
        }
        .onAppear { chat.prewarm() }
        // ⌘T: focus the field, once the tab (and the inspector) has had a moment to show.
        .task(id: model.focusesTalkField) {
            guard model.focusesTalkField else { return }
            try? await Task.sleep(for: .milliseconds(150))
            fieldFocused = true
            model.focusesTalkField = false
        }
        .accessibilityIdentifier("talk")
    }

    private var inputBar: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
            HStack(spacing: SaudadeSpace.s8) {
                TextField("Ask for a change…", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...4)
                    .saudadeFont(.body)
                    .focused($fieldFocused)
                    .onSubmit { send(draft) }
                    // A field with room for more lines takes Return as a new line: Return sends,
                    // Shift-Return (or Option-Return) starts a new line. On the Mac and on iPad
                    // with a hardware keyboard.
                    .onKeyPress(.return, phases: .down) { press in
                        guard press.modifiers.isDisjoint(with: [.shift, .option]) else { return .ignored }
                        send(draft)
                        return .handled
                    }
                    .submitLabel(.send)
                    .accessibilityLabel("Ask for a change")
                    .accessibilityIdentifier("talk-field")
                Button { send(draft) } label: {
                    Image(systemName: "arrow.up").fontWeight(.semibold)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || chat.isThinking)
                .accessibilityLabel("Send")
                .accessibilityIdentifier("talk-send")
                .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(.leading, SaudadeSpace.s12)
            .padding(SaudadeSpace.s4)
            .saudadeGlass(in: .capsule, interactive: true)
            .onboardingTarget(.talkField)   // usable during the tutorial's Talk step
            Text("Read on this device. Never uploaded.")
                .saudadeFont(.caption).foregroundStyle(.ink2)
                .padding(.leading, SaudadeSpace.s12)
        }
        .padding(.horizontal, SaudadeSpace.s12)
        .padding(.top, SaudadeSpace.s8)
        .padding(.bottom, SaudadeSpace.s12)
    }

    private func send(_ text: String) {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !chat.isThinking else { return }
        draft = ""
        Task { await chat.send(message) }
    }

    private func announce(_ turn: SongChat.Turn) {
        var parts = [turn.reply]
        if let q = turn.outcome.confirmation?.question { parts.append(q) }
        if let q = turn.question { parts.append(q) }
        announce(parts.filter { !$0.isEmpty }.joined(separator: " "))
    }

    private func announce(_ text: String) {
        guard !text.isEmpty else { return }
        var announcement = AttributedString(text)
        announcement.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(announcement).post()
    }
}

// MARK: - Empty state

private struct TalkEmptyState: View {
    let suggestions: [String]
    let send: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
            Text("Talk to your song")
                .saudadeFont(.displayS).foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Ask for a change in your own words. You hear it at once, and each change can be undone.")
                .saudadeFont(.body).foregroundStyle(.ink2)
                .fixedSize(horizontal: false, vertical: true)
            TalkChips(items: suggestions, send: send)
        }
        .onboardingTarget(.talk)   // the tutorial's Talk step
        .padding(.top, SaudadeSpace.s20)
    }
}

/// Short requests to tap: they are sent as written.
private struct TalkChips: View {
    let items: [String]
    let send: (String) -> Void

    var body: some View {
        WrapLayout(spacing: SaudadeSpace.s8) {
            ForEach(items, id: \.self) { item in
                Button(item) { send(item) }
                    .buttonStyle(TalkChipStyle())
                    .saudadeFont(.label)
                    .accessibilityHint("Sends this request")
            }
        }
    }
}

/// A glass chip whose label keeps its full colour when the window isn't the active one (the
/// system glass button greys it, so the chips looked disabled); greyed only when disabled.
private struct TalkChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ChipBody(configuration: configuration)
    }

    private struct ChipBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.dynamicTypeSize) private var typeSize

        /// A capsule; at the accessibility text sizes a rounded rectangle, since a long chip's
        /// words wrap there (up to three lines) and a capsule would cut into them.
        private var shape: AnyShape {
            typeSize.isAccessibilitySize ? AnyShape(RoundedRectangle(cornerRadius: 14, style: .continuous)) : AnyShape(Capsule())
        }

        var body: some View {
            configuration.label
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                .multilineTextAlignment(.leading)
                .foregroundStyle(Color.ink)
                .padding(.horizontal, SaudadeSpace.s12)
                .padding(.vertical, 6)
                .glassEffect(.regular.interactive(), in: shape)
                .contentShape(shape)
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .opacity(isEnabled ? 1 : 0.45)
        }
    }
}

// MARK: - One turn

private struct TalkTurnView: View {
    @Bindable var model: ProjectViewModel
    let turn: SongChat.Turn
    let isLast: Bool
    let send: (String) -> Void
    @Environment(\.saudadeStyle) private var style

    private var chat: SongChat { model.chat }
    private var isOffline: Bool { if case .offline = model.status { true } else { false } }

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
            Text(turn.message)
                .saudadeFont(.body)
                .foregroundStyle(style.onAccent)
                .padding(.horizontal, SaudadeSpace.s12).padding(.vertical, SaudadeSpace.s8)
                .background(style.accent, in: .rect(cornerRadius: 18))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, SaudadeSpace.s28)
                .accessibilityLabel(L("You asked: \(turn.message)"))

            switch turn.state {
            case .thinking:
                HStack(spacing: SaudadeSpace.s8) {
                    ProgressView().controlSize(.small)
                    Text("Reading the request…").saudadeFont(.label).foregroundStyle(.ink2)
                }
                .accessibilityElement(children: .combine)
            case .failed(let why):
                Label { Text(why) } icon: { Image(systemName: "exclamationmark.octagon") }
                    .saudadeFont(.body).foregroundStyle(.statusFailure)
            case .answered:
                answered
            }
        }
    }

    @ViewBuilder private var answered: some View {
        let hasCard = !turn.outcome.applied.isEmpty || turn.outcome.confirmation != nil
        // With a card the card is the answer (the reply line repeats it, for VoiceOver).
        if !hasCard, !turn.reply.isEmpty {
            Text(turn.reply).saudadeFont(.body).foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        if hasCard {
            TalkChangeCard(model: model, turn: turn, isNewest: isLast)
        }
        if hasCard, turn.outcome.heardInNextTake, !turn.isUndone {
            Text("Heard in the next take.").saudadeFont(.caption).foregroundStyle(.ink2)
        }
        if let question = turn.question {
            Text(question).saudadeFont(.body).foregroundStyle(.ink)
            if isLast { TalkChips(items: turn.choices, send: send) }
        }
        if isLast, turn.outcome.heardInNextTake, !turn.isUndone, turn.outcome.confirmation == nil {
            Button("Write New Take") { chat.writeNewTake() }
                .buttonStyle(.glassProminent)
                .disabled(!model.canGenerate || model.isGenerating || isOffline)
                .accessibilityHint("Tempo, key and feel are heard in the next take")
                .accessibilityIdentifier("talk-new-take")
        }
        if isLast, !turn.suggestions.isEmpty, turn.question == nil {
            TalkChips(items: turn.suggestions, send: send)
        }
    }
}

// MARK: - The change card

/// What a turn changed, one row each ("Drums volume  75 → 60"), and its Undo. A turn that asks
/// first shows the question and its two buttons instead of (or after) the rows.
private struct TalkChangeCard: View {
    @Bindable var model: ProjectViewModel
    let turn: SongChat.Turn
    /// The newest card's Undo is a button; older ones are a quieter text button, so they don't
    /// read as disabled copies of it.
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
            if !made.isEmpty { footer }
        }
        .padding(.horizontal, SaudadeSpace.s12)
        .saudadeGlass(in: .rect(cornerRadius: 18))
        .opacity(turn.isUndone ? 0.55 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilitySummary)
    }

    private var footer: some View {
        HStack {
            Text(turn.isUndone ? L("Undone") : made.count == 1 ? L("1 change") : L("\(made.count) changes"))
                .saudadeFont(.caption).foregroundStyle(.ink2)
            Spacer()
            if turn.canUndo {
                undoButton
                    .accessibilityLabel(L("Undo these changes"))
                    .accessibilityIdentifier("talk-undo")
            }
        }
        .padding(.vertical, SaudadeSpace.s8)
    }

    @ViewBuilder private var undoButton: some View {
        if isNewest {
            Button("Undo") { chat.undo(turn.id) }
                .buttonStyle(.glassProminent)
                .controlSize(.small)
        } else {
            Button("Undo") { chat.undo(turn.id) }
                .buttonStyle(.borderless)
                .saudadeFont(.label)
                .foregroundStyle(style.accent)
                .help("Takes back these changes, and every change asked for after them")
        }
    }

    private var accessibilitySummary: String {
        let rows = turn.outcome.applied.map { c in
            [c.label, c.before.map { L("from \($0)") }, c.after.map { c.kind == .skipped ? $0 : L("to \($0)") }]
                .compactMap { $0 }.joined(separator: " ")
        }
        return ([L("Changes")] + rows + (turn.isUndone ? [L("Undone")] : [])).joined(separator: ", ")
    }
}

private struct TalkChangeRow: View {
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

/// Marks the newest turn as the tutorial's Talk target, once the empty state (the target until
/// then) has gone.
private struct TalkTutorialAnchor: ViewModifier {
    let isNewest: Bool
    func body(content: Content) -> some View {
        if isNewest { content.onboardingTarget(.talk) } else { content }
    }
}
