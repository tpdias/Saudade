import SwiftUI

/// The Library's card about the tutorial: picking it up again, or what there is still to explore.
struct TutorialCards: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        if let left = session.onboarding.stepsWaiting(in: session.store) {
            WaitingCard(left: left)
        } else if Explore.shared.isShown, !session.onboarding.isRunning, session.exploreSong != nil {
            ExploreCard(explore: .shared)
        }
    }
}

private struct TutorialCard<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .padding(SaudadeSpace.s16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.surface, in: .rect(cornerRadius: SaudadeRadius.card, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous).stroke(Color.hairline, lineWidth: SaudadeStroke.hairline) }
            .accessibilityElement(children: .contain)
    }
}

private struct WaitingCard: View {
    let left: Int
    @Environment(AppSession.self) private var session

    var body: some View {
        TutorialCard {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: SaudadeSpace.s16) { words; Spacer(minLength: 0); buttons }
                VStack(alignment: .leading, spacing: SaudadeSpace.s12) { words; buttons }
            }
        }
    }
    private var words: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
            Text("Your song is waiting").saudadeFont(.headline).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            (left == 1 ? Text("One step left in the tutorial.") : Text("\(left) steps left in the tutorial.")).saudadeFont(.body).foregroundStyle(Color.ink2)
        }
    }
    private var buttons: some View {
        HStack(spacing: SaudadeSpace.s8) {
            Button("Not Now") { session.onboarding.putOff() }.buttonStyle(.saudadeSecondary)
                .accessibilityIdentifier("tutorial-not-now")
            Button("Continue") { session.onboarding.pickUp(session) }.buttonStyle(.saudadePrimary)
                .accessibilityIdentifier("tutorial-continue")
        }
        .fixedSize()
    }
}

private struct ExploreCard: View {
    let explore: Explore
    @Environment(AppSession.self) private var session

    var body: some View {
        TutorialCard {
            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                HStack {
                    Text("Explore").saudadeFont(.headline).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                    Text("\(explore.done.count) of \(Explore.Mission.allCases.count)").saudadeFont(.caption).foregroundStyle(Color.ink2)
                    Spacer(minLength: 0)
                    Button("Hide") { explore.hide() }
                        .buttonStyle(.saudadeSecondary)
                        .accessibilityHint("Takes this card away for good")
                        .accessibilityIdentifier("explore-hide")
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: SaudadeSpace.s8)], alignment: .leading, spacing: SaudadeSpace.s4) {
                    ForEach(Explore.Mission.allCases) { row($0) }
                }
            }
        }
        .accessibilityIdentifier("explore")
    }

    private func row(_ mission: Explore.Mission) -> some View {
        let isDone = explore.done.contains(mission)
        return Button { session.start(mission) } label: {
            HStack(spacing: SaudadeSpace.s12) {
                Image(systemName: isDone ? "checkmark.circle.fill" : mission.symbol)
                    .font(.system(size: 18))
                    .foregroundStyle(isDone ? Color.ink2 : Color.ink)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(mission.title).saudadeFont(.label).foregroundStyle(isDone ? Color.ink2 : Color.ink)
                    Text(mission.line).saudadeFont(.caption).foregroundStyle(Color.ink2)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(mission.writes && !session.generator.currentStatus.acceptsJobs)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isDone ? L("Done") : "")
        .accessibilityIdentifier("explore-\(mission.rawValue)")
    }
}
