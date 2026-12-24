import SwiftUI

/// Tempo, groove and dynamics, shared by the song settings on every layout (Mac and iPad
/// popover, iPhone sheet). They apply to the next take, rewrite or extension; the user's own
/// notes are never moved or re-voiced. Short labels; explanations live in the tooltips.
struct MusicSettingsSection: View {
    @Bindable var model: ProjectViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Menu {
                ForEach(ScenePreset.all) { preset in
                    Button { model.apply(preset) } label: { Label { Text(preset.name) } icon: { Image(saudade: preset.glyph) } }
                }
            } label: {
                Label("Scene Preset", systemImage: "wand.and.stars")
            }
            .fixedSize()
            .padding(.vertical, SaudadeSpace.s8)
            .help("Sets the style, tempo, key, busyness, note length and effects together")
            .accessibilityIdentifier("scenePresets")
            Toggle("Auto tempo", isOn: Binding(
                get: { model.project.tempo == nil },
                set: { model.setTempo($0 ? nil : (model.displayedTempo ?? 90)) }))
                .checkboxToggleStyle()
                .padding(.vertical, SaudadeSpace.s4)
                .help(model.displayedTempo.map { L("Detected \(Int($0.rounded())) BPM") } ?? L("Detected from the song"))
                .accessibilityIdentifier("tempoAuto")
                .accessibilityHint("When on, the tempo is detected from the song")
            if let bpm = model.project.tempo {
                ValueSlider(title: "Tempo", value: Binding(get: { bpm }, set: { model.setTempo($0) }),
                            range: Project.tempoRange, step: 1, format: { L("\(Int($0)) BPM") },
                            accessibilityIdentifier: "tempo")
            }
            ValueSlider(title: "Groove", value: Binding(get: { model.project.songGroove }, set: { model.setGroove($0) }),
                        defaultValue: Project.defaultGroove,
                        help: "Loose to tight: pulls new notes onto the beat", accessibilityIdentifier: "groove")
            ValueSlider(title: "Dynamics", value: Binding(get: { model.project.songDynamics }, set: { model.setDynamics($0) }),
                        defaultValue: Project.defaultDynamics,
                        help: "Flat to expressive: accents and swells in new notes", accessibilityIdentifier: "dynamics")
            NoteEffectsPicker().padding(.vertical, SaudadeSpace.s8)
        }
    }
}

extension ProjectViewModel {
    /// "A minor · 90" for the song settings button: the key (or Auto) and the tempo, if known.
    var musicSummary: String {
        let key = displayedKey.map { MusicKey.display($0) } ?? L("Auto")
        return displayedTempo.map { "\(key) · \(Int($0.rounded()))" } ?? key
    }
}
