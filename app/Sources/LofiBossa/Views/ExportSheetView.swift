import SwiftUI

/// Export sheet on the Mac (components/Sheet): format, range, fades, then progress and finished.
/// Rendering is offline and faster than real time, so the sheet stays modal.
struct ExportSheetView: View {
    @Bindable var model: ProjectViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var showVideo = false

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s20) {
            if let result = model.exportResult {
                finished(result)
            } else if model.isExporting {
                exporting
            } else {
                form
            }
        }
        .padding(SaudadeSpace.s24)
        .frame(width: 420)
        .background(Color.surface)
        .exportSheet(of: model, dismiss: dismiss)
        .sheet(isPresented: $showVideo) { VideoSoundtrackSheet(model: model) }
        .saudadeStyle(model.project.style)   // the sheet opens outside the song's screen
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s20) {
            Text("Export").saudadeFont(.displayS).foregroundStyle(Color.ink)

            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                SectionHead("Format")
                SaudadePicker("Format", selection: $model.exportFormat, options: Array(ProjectViewModel.ExportFormat.allCases)) { Text($0.rawValue) }
                .help(model.exportFormat.note)
            }

            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                SectionHead("Range")
                SaudadePicker("Range", selection: $model.exportRange, options: Array(ProjectViewModel.ExportRange.allCases),
                              isDisabled: { !model.canExport(range: $0) }) { Text(LocalizedStringKey($0.rawValue)) }
            }

            ExportOptionsSection(model: model, format: model.exportFormat)

            HStack(spacing: SaudadeSpace.s8) {
                Button("Video Soundtrack…") { showVideo = true }.buttonStyle(.saudadePlain)
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.saudadeSecondary).keyboardShortcut(.cancelAction)
                Button("Export") {
                    guard let url = model.chooseExportDestination(format: model.exportFormat) else { return }
                    model.startExport(to: url)
                }
                .buttonStyle(.saudadePrimary).keyboardShortcut(.defaultAction)
                .accessibilityHint("Chooses where to save, then renders the audio")
            }
        }
    }

    private var exporting: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s16) {
            Text("Rendering…").saudadeFont(.displayS).foregroundStyle(Color.ink)
            ProgressView(value: model.exportProgress)
                .accessibilityLabel("Export progress")
                .accessibilityValue("\(Int(model.exportProgress * 100)) percent")
            Text("\(Int(model.exportProgress * 100))%").saudadeFont(.meta).foregroundStyle(Color.ink2)
            HStack {
                Spacer()
                Button("Cancel") { model.cancelExport(); dismiss() }
                    .buttonStyle(.saudadeSecondary).keyboardShortcut(.cancelAction)
                    .accessibilityHint("Stops the export")
            }
        }
    }

    private func finished(_ result: (url: URL, seconds: Double, bytes: Int64)) -> some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s16) {
            Label("Exported", systemImage: "checkmark.circle.fill")
                .saudadeFont(.displayS).foregroundStyle(Color.statusReady)
            Text(result.url.lastPathComponent).saudadeFont(.body).foregroundStyle(Color.ink).lineLimit(1)
            Text("\(formatTimecode(result.seconds)) · \(formatBytes(result.bytes))")
                .saudadeFont(.meta).foregroundStyle(Color.ink2)
            HStack(spacing: SaudadeSpace.s8) {
                Button("Export Another", action: model.beginExport)
                    .buttonStyle(.saudadePlain)
                    .accessibilityIdentifier("export-another")
                Spacer()
                #if os(macOS)
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([result.url]) }
                    .buttonStyle(.saudadeSecondary)
                #else
                ShareLink("Share…", item: result.url).buttonStyle(.saudadeSecondary)
                #endif
                Button("Done") { dismiss() }.buttonStyle(.saudadePrimary).keyboardShortcut(.defaultAction)
            }
        }
    }
}

func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}
