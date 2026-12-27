import SwiftUI

/// The note an instrument left: one dim line above the field, to open or put away.
struct TalkNoteRow: View {
    let chat: SongChat
    let note: TalkNote

    private var text: String {
        if case .says(_, let text, _) = ChatAnswers.line(note.fact, by: note.track) { text } else { "" }
    }

    var body: some View {
        HStack(spacing: SaudadeSpace.s8) {
            Button { chat.openNote() } label: {
                HStack(alignment: .firstTextBaseline, spacing: SaudadeSpace.s8) {
                    TrackShapeCue(track: note.track, size: 9)
                    Text("\(Text(note.track.title).foregroundStyle(note.track.inkColor)) \(text)").saudadeFont(.caption).foregroundStyle(.ink2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .saudadeHitTarget()
            .accessibilityLabel("\(note.track.title). \(text)")
            .accessibilityHint("Opens it in the chat, with what could change")
            .accessibilityIdentifier("talk-note")
            Button { chat.dismissNote() } label: { Image(systemName: "xmark").imageScale(.small) }
                .buttonStyle(.borderless)
                .foregroundStyle(.ink2)
                .saudadeHitTarget()
                .accessibilityLabel("Dismiss")
                .accessibilityIdentifier("talk-note-dismiss")
        }
        .padding(.horizontal, SaudadeSpace.s20)
        .padding(.top, SaudadeSpace.s8)
    }
}

/// Talk's own menu: its notes, what it remembers, and the chat itself.
struct TalkMenu: View {
    let chat: SongChat
    @State private var showsMemory = false

    var body: some View {
        @Bindable var taste = chat.taste
        Menu {
            Toggle("Notes From the Band", isOn: $taste.leavesNotes)
            Button("What the Band Remembers…") { showsMemory = true }
            Divider()
            Button("Clear Chat", role: .destructive) { chat.clear() }
                .disabled(chat.turns.isEmpty || chat.isThinking)
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .menuIndicator(.hidden)
        .fixedSize()
        .saudadeHitTarget()
        .accessibilityLabel("Chat options")
        .accessibilityIdentifier("talk-menu")
        .popover(isPresented: $showsMemory) { TalkMemoryPanel(taste: chat.taste) }
    }
}

/// What the Band Remembers: everything it has learned, in plain words.
struct TalkMemoryPanel: View {
    @Bindable var taste: TalkTaste

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
                Text("What the band remembers").saudadeFont(.displayS).foregroundStyle(.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Plans offer first what you tend to keep. It stays on this device.")
                    .saudadeFont(.body).foregroundStyle(.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("Remember what I keep", isOn: $taste.isOn)
                    .saudadeFont(.body)
                    .accessibilityIdentifier("talk-remember")
                if taste.liked.isEmpty, taste.disliked.isEmpty {
                    Text("Nothing yet.").saudadeFont(.body).foregroundStyle(.ink2)
                } else {
                    list("You tend to keep", taste.liked)
                    list("You tend to take back", taste.disliked)
                }
                Button("Forget All", role: .destructive) { taste.clear() }
                    .buttonStyle(.glass)
                    .disabled(taste.scores.isEmpty)
                    .accessibilityIdentifier("talk-forget")
            }
            .padding(SaudadeSpace.s20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 280, idealWidth: 320, minHeight: 260, idealHeight: 340)
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier("talk-memory")
    }

    @ViewBuilder private func list(_ title: LocalizedStringKey, _ lines: [String]) -> some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                Text(title).saudadeFont(.label).foregroundStyle(.ink2).accessibilityAddTraits(.isHeader)
                ForEach(lines, id: \.self) { Text($0).saudadeFont(.body).foregroundStyle(.ink) }
            }
        }
    }
}

/// "Talk", with a dot while a note waits.
enum TalkBadge {
    static func title(hasNote: Bool) -> Text {
        hasNote ? Text("\(Text("Talk")) \(Text(verbatim: "•"))").accessibilityLabel(Text("Talk, the band left a note")) : Text("Talk")
    }
}
