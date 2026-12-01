import SwiftUI

/// Export sheet on the Mac (components/Sheet): format, range, fades, then progress and finished.
/// Rendering is offline and faster than real time, so the sheet stays modal.
struct ExportSheetView: View {
    @Bindable var model: ProjectViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var format: ProjectViewModel.ExportFormat = .m4a
    @State private var range: ProjectViewModel.ExportRange = .whole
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
        .sheet(isPresented: $showVideo) { VideoSoundtrackSheet(model: model) }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s20) {
            Text("Export").saudadeFont(.displayS).foregroundStyle(Color.ink)

            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                SectionHead("Format")
                Picker("Format", selection: $format) {
                    ForEach(ProjectViewModel.ExportFormat.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                .accessibilityLabel("Format")
                .help(format.note)
            }

            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                SectionHead("Range")
                Picker("Range", selection: $range) {
                    ForEach(ProjectViewModel.ExportRange.allCases) { r in
                        Text(LocalizedStringKey(r.rawValue)).tag(r).disabled(!model.canExport(range: r))
                    }
                }
                .pickerStyle(.segmented).labelsHidden()
                .accessibilityLabel("Range")
            }

            ExportOptionsSection(model: model, format: format)

            HStack(spacing: SaudadeSpace.s8) {
                Button("Video Soundtrack…") { showVideo = true }.buttonStyle(.saudadePlain)
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.saudadeSecondary).keyboardShortcut(.cancelAction)
                Button("Export") {
                    guard let url = model.chooseExportDestination(format: format) else { return }
                    Task { await model.export(format: format, range: range, to: url) }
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
                Button("Cancel") { dismiss() }.buttonStyle(.saudadeSecondary).keyboardShortcut(.cancelAction)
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
