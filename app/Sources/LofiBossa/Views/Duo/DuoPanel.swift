#if os(iOS)
import SwiftUI

/// The open Duo's second page: the inspector's Sound, Versions and Talk, plus Notes (the piano
/// roll). What is picked isn't kept here but derived from the model (`isPianoRollOpen`,
/// `inspectorTab`), so it carries across folding: a piano roll pushed on the closed Duo becomes
/// the Notes tab when it opens, and the Notes tab the pushed roll when it closes.
struct DuoPanel: View {
    enum Tab: String, CaseIterable { case sound = "Sound", versions = "Versions", notes = "Notes", talk = "Talk" }

    @Bindable var model: ProjectViewModel
    /// The laptop pose: a wide, short panel under the fold.
    var isWide = false
    /// Notes was picked for a track that can't be edited right now: the reason shows under the tabs.
    @State private var refusedTrack: TrackID?

    private var tab: Binding<Tab> {
        Binding {
            if model.isPianoRollOpen { return .notes }
            return switch model.inspectorTab {
            case .sound: .sound
            case .versions: .versions
            case .talk: .talk
            }
        } set: { new in
            refusedTrack = nil
            if new == .notes { return openNotes() }
            if model.isPianoRollOpen { model.closeEditor() }
            model.inspectorTab = new == .sound ? .sound : new == .versions ? .versions : .talk
        }
    }

    private func openNotes() {
        guard !model.isPianoRollOpen, let snapshot = model.displayedSnapshot else { return }
        let track = model.selectedTrack.flatMap { snapshot.hasTrack($0) ? $0 : nil } ?? snapshot.trackIDs.first ?? .piano
        if model.noteEditBlocker(for: track) != nil { refusedTrack = track }
        model.openEditor(for: track)
    }

    var body: some View {
        VStack(spacing: 0) {
            SaudadePicker("Panel", selection: tab, options: Tab.allCases,
                          isDisabled: { $0 == .notes && model.displayedSnapshot == nil }) {
                Text(LocalizedStringKey($0.rawValue))
            }
            .padding(.horizontal, SaudadeSpace.s16)
            .padding(.vertical, SaudadeSpace.s12)

            if let refusedTrack, let reason = model.noteEditBlocker(for: refusedTrack) {
                Text(verbatim: reason)
                    .saudadeFont(.caption).foregroundStyle(Color.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, SaudadeSpace.s16).padding(.bottom, SaudadeSpace.s8)
            }

            Group {
                switch tab.wrappedValue {
                case .sound: SoundTab(model: model)
                case .versions: VersionsTab(model: model)
                case .talk: TalkView(model: model)
                case .notes:
                    if let track = model.editingTrack {
                        PhonePianoRollView(model: model, track: track, pane: isWide ? .wide : .tall)
                            .id(track)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(Color.surface)
        .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous)
                .strokeBorder(Color.hairline, lineWidth: 1).allowsHitTesting(false)
        }
    }
}
#endif
