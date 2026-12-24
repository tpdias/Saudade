import SwiftUI

/// Per-track effects, opened from the effects button on a track tag: five Knobs in a row like a
/// channel strip (Warmth, Grit, Echo, Reverb, Pan), then the track's own busyness and note length.
struct TrackEffectsPopover: View {
    let track: TrackID
    @Binding var effects: TrackEffects
    /// This track's own busyness; nil follows the song's.
    @Binding var busyness: Double?
    /// This track's own note length; nil follows the song's.
    @Binding var noteLength: Double?
    var songBusyness: Double = Project.defaultBusyness
    var songNoteLength: Double = Project.defaultNoteLength
    var onReset: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
            HStack(spacing: SaudadeSpace.s8) {
                TrackGlyph(id: track, size: 20)
                Text(track.title).saudadeFont(.displayS).foregroundStyle(Color.ink)
                Spacer()
                Button("Reset", action: onReset).buttonStyle(.saudadePlain).controlSize(.small)
                    .disabled(effects.isNeutral && busyness == nil && noteLength == nil)
                    .accessibilityHint("Puts this track's effects back to the style's defaults")
            }
            HStack(alignment: .top, spacing: SaudadeSpace.s4) {
                Knob(title: "Warmth", value: $effects.warmth)
                Knob(title: "Grit", value: $effects.grit)
                Knob(title: "Echo", value: $effects.echo)
                Knob(title: "Reverb", value: $effects.reverb)
                Knob(title: "Pan", value: $effects.pan, range: -1...1, bipolar: true, format: Self.pan)
            }
            .help("Drag up or down; Shift for fine steps; double-click resets")
            VStack(spacing: 0) {
                follow("Busyness", value: $busyness, song: songBusyness,
                       help: "How many of the model's notes this track keeps on the next rewrite or take")
                follow("Note length", value: $noteLength, song: songNoteLength,
                       help: "How long this track's new notes are on the next rewrite or take")
            }
        }
        .padding(SaudadeSpace.s16)
        .frame(width: SaudadePlatform.current.isTouch ? 360 : 312)
    }

    private func follow(_ title: LocalizedStringKey, value: Binding<Double?>, song: Double, help: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ValueSlider(title: title, value: Binding(get: { value.wrappedValue ?? song }, set: { value.wrappedValue = $0 }),
                        defaultValue: song, help: help)
            Toggle("Same as song", isOn: Binding(get: { value.wrappedValue == nil },
                                                 set: { value.wrappedValue = $0 ? nil : song }))
                .checkboxToggleStyle()
                .saudadeFont(.caption)
                .padding(.vertical, SaudadeSpace.s4)
        }
    }

    static func pan(_ v: Double) -> String {
        let percent = Int((abs(v) * 100).rounded())
        if percent == 0 { return "C" }
        return v < 0 ? "L\(percent)" : "R\(percent)"
    }
}
