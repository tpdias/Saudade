import SwiftUI

/// The section selected on the timeline, above the field: what is asked for next is about it.
struct TalkPartChip: View {
    let model: ProjectViewModel
    let section: SectionSelection

    private var time: String { model.label(section.range) }

    var body: some View {
        HStack(spacing: SaudadeSpace.s8) {
            TrackShapeCue(track: section.track, size: 9)
            Text("\(Text(section.track.title).foregroundStyle(section.track.inkColor)) \(time)")
                .saudadeFont(.caption).monospacedDigit().foregroundStyle(.ink2)
            Button { model.clearSectionSelection() } label: { Image(systemName: "xmark").imageScale(.small) }
                .buttonStyle(.borderless)
                .foregroundStyle(.ink2)
                .saudadeHitTarget()
                .accessibilityLabel("Ask about the whole song")
                .accessibilityIdentifier("talk-part-clear")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, SaudadeSpace.s20)
        .padding(.top, SaudadeSpace.s8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Selected part: \(section.track.title), \(time)"))
        .accessibilityIdentifier("talk-part")
    }
}
