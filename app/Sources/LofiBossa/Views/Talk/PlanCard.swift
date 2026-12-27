import SwiftUI

/// The producer's plan: moves to tick, each saying when it is heard, then done together.
struct PlanCard: View {
    let model: ProjectViewModel
    let turn: SongChat.Turn.ID
    let plan: ChatPlan
    let isNewest: Bool

    private var chat: SongChat { model.chat }
    private var buttonHeight: CGFloat { SaudadePlatform.current.isTouch ? 44 : 30 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(plan.title).saudadeFont(.displayS).foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: SaudadeSpace.s8)
                Button("Not Now") { chat.declinePlan(turn) }
                    .buttonStyle(.borderless).saudadeFont(.label)
                    .saudadeHitTarget()
            }
            .padding(.vertical, SaudadeSpace.s8)
            ForEach(plan.moves) { move in
                Divider().overlay(Color.hairline)
                row(move)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: SaudadeSpace.s8) { buttons }
                VStack(spacing: SaudadeSpace.s8) { buttons }
            }
            .padding(.vertical, SaudadeSpace.s12)
        }
        .padding(.horizontal, SaudadeSpace.s12)
        .saudadeGlass(in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk-plan")
    }

    private func row(_ move: ChatMove) -> some View {
        let isOn = !plan.skipped.contains(move.id)
        return Button { chat.toggle(move.id, in: turn) } label: {
            HStack(alignment: .firstTextBaseline, spacing: SaudadeSpace.s8) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.ink2))
                VStack(alignment: .leading, spacing: 0) {
                    Text(move.title).saudadeFont(.label).foregroundStyle(.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text([move.writes ? L("New notes") : L("At once"), move.isLiked ? L("you tend to keep this") : nil]
                        .compactMap { $0 }.joined(separator: " · "))
                        .saudadeFont(.caption).foregroundStyle(.ink2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, SaudadeSpace.s8)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("talk-move")
    }

    /// The mix after the ticked moves; nil when they are all new notes, which can't be heard yet.
    private var preview: MixState? {
        guard let song = model.displayedSnapshot, plan.chosen.contains(where: { !$0.writes }) else { return nil }
        return MoveBook.mix(after: plan.chosen, of: song)
    }

    @ViewBuilder private var buttons: some View {
        let isHeard = model.talkMix != nil && isNewest
        Button {
            if isHeard { model.hearInTalk(nil) }
            else if let preview { model.hearInTalk(preview); if !model.isPlaying { model.play() } }
        } label: {
            Text(isHeard ? L("Back to Mine") : L("Hear It")).lineLimit(1).frame(maxWidth: .infinity, minHeight: buttonHeight - 12)
        }
        .buttonStyle(.glass)
        .disabled(preview == nil && !isHeard)
        .accessibilityHint("Plays the moves heard at once, without changing the song")
        .accessibilityIdentifier("talk-hear")
        Button { chat.doPlan(turn) } label: {
            Text(plan.chosen.count < 2 ? L("Do It") : L("Do \(plan.chosen.count) Steps")).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: buttonHeight - 12)
        }
        .buttonStyle(.glassProminent)
        .disabled(plan.chosen.isEmpty)
        .accessibilityIdentifier("talk-do-plan")
    }
}
