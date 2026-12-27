import SwiftUI

/// One quiet line above the field while typing: what Talk will do. Not there when it isn't sure.
struct TalkUnderstoodLine: View {
    let model: ProjectViewModel
    let changes: [ChatChange]

    private var words: String { changes.map { $0.words(in: model) }.joined(separator: " · ") }

    var body: some View {
        HStack(spacing: SaudadeSpace.s8) {
            if let track = changes.first?.track, changes.allSatisfy({ $0.track == track }) { TrackShapeCue(track: track, size: 9) }
            Text(words)
                .saudadeFont(.caption).monospacedDigit().foregroundStyle(.ink2)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, SaudadeSpace.s20)
        .padding(.top, SaudadeSpace.s8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("Understood: \(words)"))
        .accessibilityIdentifier("talk-understood")
    }
}
