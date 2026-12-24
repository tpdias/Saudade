import SwiftUI

extension View {
    /// Opens the export sheet when the song asks for it (`opensExport`), also when it asked
    /// before this page was up.
    func onExportRequest(_ model: ProjectViewModel, perform open: @escaping () -> Void) -> some View {
        onChange(of: model.opensExport, initial: true) { _, asked in
            guard asked else { return }
            model.opensExport = false
            open()
        }
    }

    /// What every export sheet does: starts at the form, closes if the export fails (the banner
    /// under it says why and has Try Again), and stops the render when it goes away.
    func exportSheet(of model: ProjectViewModel, dismiss: DismissAction) -> some View {
        onAppear { model.beginExport() }
            .onChange(of: model.isExporting) { _, exporting in
                if !exporting, model.exportResult == nil { dismiss() }
            }
            .onDisappear { model.cancelExport() }
    }
}

/// Fade in, fade out and "seamless loop" for the audio exports, shared by the Mac, iPad and
/// iPhone export sheets. It edits `model.exportOptions`; nothing shows for MIDI.
struct ExportOptionsSection: View {
    @Bindable var model: ProjectViewModel
    let format: ProjectViewModel.ExportFormat
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        if format != .midi {
            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                SectionHead("Fades")
                Toggle("Seamless loop", isOn: $model.exportOptions.seamlessLoop)
                    .checkboxToggleStyle()
                    .saudadeFont(.body).foregroundStyle(Color.ink).tint(style.accent)
                    .accessibilityIdentifier("export-seamless-loop")
                    .help("The ring-out after the last note is folded onto the start, so the file repeats with no gap or click. Fades are off.")
                HStack(spacing: SaudadeSpace.s16) {
                    fadePicker("Fade in", selection: $model.exportOptions.fadeIn)
                    fadePicker("Fade out", selection: $model.exportOptions.fadeOut)
                }
                .disabled(model.exportOptions.seamlessLoop)
            }
        }
    }

    /// Label and menu side by side: on iOS a menu picker shows only its value.
    private func fadePicker(_ title: LocalizedStringKey, selection: Binding<Double>) -> some View {
        HStack(spacing: SaudadeSpace.s4) {
            Text(title).saudadeFont(.body).foregroundStyle(Color.ink)
            Picker(title, selection: selection) {
                ForEach(ExportOptions.fadeChoices, id: \.self) { s in
                    Text(s == 0 ? "None" : "\(Int(s)) s").tag(s)
                }
            }
            .labelsHidden()
            .tint(style.accent)
            .fixedSize()
        }
    }
}
