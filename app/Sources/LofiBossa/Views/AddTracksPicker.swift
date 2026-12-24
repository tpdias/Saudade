import SwiftUI

/// Pick one or more of the optional tracks (keys & pads, lead, vibes) to add at once. Each is
/// written by the model to fit the song, one after another. A popover on the Mac and iPad stage,
/// a sheet on iPhone.
struct AddTracksPicker: View {
    let model: ProjectViewModel
    /// False inside a sheet that already shows the title (iPhone).
    var showsTitle = true
    var onDone: () -> Void = {}
    @State private var chosen: Set<TrackID> = []
    @Environment(\.saudadeStyle) private var style

    private var addable: [TrackID] { model.addableTracks }
    private var ordered: [TrackID] { addable.filter(chosen.contains) }

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
            VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                if showsTitle {
                    Text("Add Tracks").saudadeFont(.headline).foregroundStyle(Color.ink)
                }
                Text("Each one is written to fit the song.")
                    .saudadeFont(.caption).foregroundStyle(Color.ink2)
            }
            VStack(spacing: 0) {
                ForEach(addable) { id in row(id) }
            }
            HStack {
                if addable.count > 1 {
                    Button(chosen.count == addable.count ? "Select None" : "Select All") {
                        chosen = chosen.count == addable.count ? [] : Set(addable)
                    }
                    .buttonStyle(.saudadePlain)
                }
                Spacer(minLength: SaudadeSpace.s12)
                Button(addTitle) {
                    model.addTracks(ordered)
                    onDone()
                }
                .buttonStyle(.saudadePrimary)
                .disabled(chosen.isEmpty || !model.canChangeTracks || model.writingBlocker != nil)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("add-tracks-confirm")
            }
        }
        .padding(SaudadeSpace.s20)
        .frame(minWidth: 280)
        .onAppear { if addable.count == 1 { chosen = Set(addable) } }
    }

    private var addTitle: String {
        switch ordered.count {
        case 0, 1: L("Add Track")
        default: L("Add \(ordered.count) Tracks")
        }
    }

    private func row(_ id: TrackID) -> some View {
        let isOn = chosen.contains(id)
        return Button {
            if isOn { chosen.remove(id) } else { chosen.insert(id) }
        } label: {
            HStack(spacing: SaudadeSpace.s12) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(isOn ? style.accent : Color.ink3)
                TrackGlyph(id: id, size: 22)
                Text(id.title).saudadeFont(.body).foregroundStyle(Color.ink)
                Spacer(minLength: 0)
            }
            .padding(.vertical, SaudadeSpace.s8)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("add-track-\(id.rawValue)")
    }
}
