import SwiftUI

/// Three ways to a wish on one switch: each is heard while the song plays, and one is kept.
struct WaysCard: View {
    let model: ProjectViewModel
    let turn: SongChat.Turn.ID
    let plan: ChatPlan
    let isNewest: Bool

    private var chat: SongChat { model.chat }

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                Text(plan.title).saudadeFont(.displayS).foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let song = model.displayedSnapshot { choices(song) }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: SaudadeSpace.s8) { buttons }
                    VStack(spacing: SaudadeSpace.s8) { buttons }
                }
            }
            .padding(SaudadeSpace.s12)
            .saudadeGlass(in: .rect(cornerRadius: 18))
            Text("Nothing changes until you keep one.").saudadeFont(.caption).foregroundStyle(.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk-ways")
    }

    @ViewBuilder private func choices(_ song: SongSnapshot) -> some View {
        let own = MixState(song)
        let mixes = ChatWay.allCases.map { MoveBook.mix(after: plan.changes($0), of: song) }
        TalkSwitch(options: [(L("Now (as it is)"), own)] + zip(ChatWay.allCases, mixes).map { ($0.title, $1) },
                   selected: plan.way.map { mixes[$0.rawValue] } ?? own, playsWhileHeld: false) { mix in
            chat.hear(mixes.firstIndex(of: mix).flatMap(ChatWay.init(rawValue:)), in: turn)
        }
        .disabled(!isNewest)
        if let way = plan.way {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(plan.changes(way).compactMap { MoveBook.row($0, in: song) }) { TalkChangeRow(model: model, change: $0) }
            }
        } else {
            Text("Pick one to hear it.").saudadeFont(.label).foregroundStyle(.ink2)
                .frame(minHeight: 32)
        }
    }

    @ViewBuilder private var buttons: some View {
        let height: CGFloat = SaudadePlatform.current.isTouch ? 32 : 18
        Button { chat.doPlan(turn) } label: {
            Text(plan.way.map { L("Keep \($0.title)") } ?? L("Keep")).lineLimit(1).frame(maxWidth: .infinity, minHeight: height)
        }
        .buttonStyle(.glassProminent)
        .disabled(plan.way == nil)
        .accessibilityIdentifier("talk-keep-way")
        Button { chat.declinePlan(turn) } label: {
            Text("Not Now").foregroundStyle(.ink).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: height + 12)
                .background(.surfaceSunk, in: .rect(cornerRadius: SaudadeRadius.tile))
                .contentShape(Rectangle())
        }
        // Quieter than Keep: on the Mac, glass takes the accent as strongly as the prominent one.
        .buttonStyle(.plain)
        .accessibilityIdentifier("talk-no-way")
    }
}
