import SwiftUI

/// One message and its answer: a bubble for what was asked, then the turn's blocks in order.
struct TalkTurnView: View {
    @Bindable var model: ProjectViewModel
    let turn: SongChat.Turn
    let isLast: Bool
    let send: (String) -> Void
    @Environment(\.saudadeStyle) private var style

    private var chat: SongChat { model.chat }
    private var isOffline: Bool { if case .offline = model.status { true } else { false } }

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
            // Empty for a note the band left: nobody asked.
            if !turn.message.isEmpty {
                if let selection = turn.selection {
                    Label(selection, systemImage: "selection.pin.in.out")
                        .saudadeFont(.caption).foregroundStyle(.ink2)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                Text(turn.message)
                    .saudadeFont(.body)
                    .foregroundStyle(style.onAccent)
                    .padding(.horizontal, SaudadeSpace.s12).padding(.vertical, SaudadeSpace.s8)
                    .background(style.accent, in: .rect(cornerRadius: 18))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.leading, SaudadeSpace.s28)
                    .accessibilityLabel(L("You asked: \(turn.message)"))
            }

            switch turn.state {
            case .thinking where !turn.blocks.isEmpty:
                ForEach(turn.blocks) { block($0) }
            case .thinking:
                ProducerBubble(text: chat.progress, isThinking: true, isMoving: true)
                    .accessibilityElement(children: .combine)
            case .failed(let why):
                Label { Text(why) } icon: { Image(systemName: "exclamationmark.octagon") }
                    .saudadeFont(.body).foregroundStyle(.statusFailure)
            case .answered:
                ForEach(turn.blocks) { block($0) }
                if chat.meeting == turn.id {
                    Button("End Meeting") { chat.endMeeting(); model.pause() }
                        .buttonStyle(.glass).controlSize(.small)
                        .padding(.leading, TalkFace.inset)
                        .accessibilityIdentifier("talk-end-meeting")
                }
            }
        }
    }

    @ViewBuilder private func block(_ block: ChatBlock) -> some View {
        switch block {
        case .says(.producer, let text, let moment):
            ProducerBubble(text: text, isMoving: isLast && model.isPlaying) {
                if let moment { MomentButton(model: model, moment: moment) }
            }
        case .says(.band(let track), let text, let moment):
            BandBubble(model: model, track: track, text: text, moment: moment)
        case .chords(let chords):
            ChordTiles(model: model, chords: chords).padding(.leading, TalkFace.inset)
        case .lesson(let term):
            LessonCard(model: model, term: term).padding(.leading, TalkFace.inset)
        case .plan:
            if let plan = turn.plan, !plan.ways.isEmpty { WaysCard(model: model, turn: turn.id, plan: plan, isNewest: isLast) }
            else if let plan = turn.plan { PlanCard(model: model, turn: turn.id, plan: plan, isNewest: isLast) }
        case .changes:
            TalkChangeCard(model: model, turn: turn, isNewest: isLast)
        case .nextTakeNote:
            Text("Heard in the next take.").saudadeFont(.caption).foregroundStyle(.ink2)
        case .question(let question, let choices):
            ProducerBubble(text: question)
            if isLast {
                TalkChips(items: choices, more: choices.isEmpty ? nil : { model.focusesTalkField = true }, send: send)
                    .padding(.leading, TalkFace.inset)
            }
        case .newTake:
            if isLast {
                Button("Write New Take") { chat.writeNewTake() }
                    .buttonStyle(.glassProminent)
                    .disabled(!model.canGenerate || model.isGenerating || isOffline)
                    .accessibilityHint("Tempo, key and feel are heard in the next take")
                    .accessibilityIdentifier("talk-new-take")
            }
        case .suggestions(let items):
            if isLast { TalkChips(items: items, send: send).padding(.leading, TalkFace.inset) }
        }
    }
}
