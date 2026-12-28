import SwiftUI

/// Talk to your song: the conversation (the Mac and iPad inspector's Talk tab, the iPhone Talk
/// sheet, the Duo's Talk panel). Each message's changes are made at once and shown on a card
/// with one Undo; big ones wait for a tap. Read on the device.
struct TalkView: View {
    @Bindable var model: ProjectViewModel
    @State private var draft = ""
    /// What the draft would do, when that is sure.
    @State private var understood: [ChatChange] = []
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
                // Someone speaks up in a Band Meeting.
                .onChange(of: chat.turns.last?.said.count) { old, _ in
                    guard let turn = chat.turns.last, chat.meeting == turn.id || turn.plan != nil, (old ?? 0) > 0 else { return }
                    withAnimation(SaudadeMotion.moveAnimation) { proxy.scrollTo(turn.id, anchor: .bottom) }
                    if case .says(_, let text, _)? = turn.said.last { announce(text) }
                }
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
            if let note = chat.currentNote { TalkNoteRow(chat: chat, note: note) }
            if let section = model.sectionSelection, model.mixBlocker == nil { TalkPartChip(model: model, section: section) }
            if !understood.isEmpty { TalkUnderstoodLine(model: model, changes: understood) }
            inputBar
        }
        // Read when the typing rests.
        .task(id: draft) {
            guard !draft.isEmpty else { understood = []; return }
            try? await Task.sleep(for: .milliseconds(180))
            if !Task.isCancelled { understood = chat.understood(draft) }
        }
        .onAppear { chat.prewarm() }
        // What Talk plays only to compare ends with it.
        .onDisappear { chat.endMeeting(); model.hearInTalk(nil) }
        // ⌘T: focus the field, once the tab (and the inspector) has had a moment to show.
        .task(id: model.focusesTalkField) {
            guard model.focusesTalkField else { return }
            try? await Task.sleep(for: .milliseconds(150))
            fieldFocused = true
            model.focusesTalkField = false
        }
        // A container of its own, or its name takes the place of the field's and the buttons' own.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk")
    }

    private var inputBar: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
            HStack(spacing: SaudadeSpace.s8) {
                TextField("Talk to the band…", text: $draft, axis: .vertical)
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
                    .accessibilityLabel("Talk to the band")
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
            HStack(spacing: SaudadeSpace.s8) {
                Text("Read on this device. Never uploaded.")
                    .saudadeFont(.caption).foregroundStyle(.ink2)
                Spacer(minLength: 0)
                TalkMenu(chat: chat)
            }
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
        understood = []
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
            CharacterView(art: .vibing).frame(height: 88)
            Text("Talk to your song")
                .saudadeFont(.displayS).foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Ask for a change, or ask a question, in your own words. The band knows the notes, and each change can be undone.")
                .saudadeFont(.body).foregroundStyle(.ink2)
                .fixedSize(horizontal: false, vertical: true)
            TalkChips(items: suggestions, send: send)
        }
        .onboardingTarget(.talk)   // the tutorial's Talk step
        .padding(.top, SaudadeSpace.s20)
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
