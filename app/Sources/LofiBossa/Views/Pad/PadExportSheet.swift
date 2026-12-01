#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers

/// Export on iPad (HANDOFF §4, §8): format and range, a determinate progress bar with Cancel,
/// then "Exported" with **Share…** (the system share sheet) and **Save to Files**. The file is
/// rendered to a temporary folder first; Save to Files moves a copy of it where the user picks.
struct PadExportSheet: View {
    @Bindable var model: ProjectViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var format: ProjectViewModel.ExportFormat = .m4a
    @State private var range: ProjectViewModel.ExportRange = .whole
    @State private var task: Task<Void, Never>?
    @State private var saveCopy: URL?
    @State private var savedToFiles = false
    @State private var showVideo = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: SaudadeSpace.s20) {
                if let result = model.exportResult, task == nil {
                    finished(result)
                } else if model.isExporting || task != nil {
                    exporting
                } else {
                    form
                }
                Spacer(minLength: 0)
            }
            .padding(SaudadeSpace.s24)
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .background(Color.surface)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.exportResult == nil ? L("Cancel") : L("Done")) { cancelAndDismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $showVideo) { VideoSoundtrackSheet(model: model) }
        .fileMover(isPresented: Binding(get: { saveCopy != nil }, set: { if !$0 { saveCopy = nil } }),
                   file: saveCopy) { result in
            if case .success = result { savedToFiles = true }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s20) {
            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                SectionHead("Format")
                Picker("Format", selection: $format) {
                    ForEach(ProjectViewModel.ExportFormat.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                SectionHead("Range")
                Picker("Range", selection: $range) {
                    ForEach(ProjectViewModel.ExportRange.allCases) { r in
                        Text(LocalizedStringKey(r.rawValue)).tag(r)
                    }
                }
                .pickerStyle(.segmented).labelsHidden()
                .disabled(!model.canExport(range: .loop))
                if !model.canExport(range: .loop) {
                    Text("No loop range").saudadeFont(.caption).foregroundStyle(Color.ink3)
                }
            }
            ExportOptionsSection(model: model, format: format)
            Button("Video Soundtrack…") { showVideo = true }.buttonStyle(.saudadePlain)
            Button {
                guard let url = model.chooseExportDestination(format: format) else { return }
                let chosen = model.canExport(range: range) ? range : .whole
                task = Task {
                    await model.export(format: format, range: chosen, to: url)
                    task = nil
                }
            } label: {
                Text("Export").frame(maxWidth: .infinity, minHeight: SaudadeSize.Touch.hit)
            }
            .buttonStyle(.saudadePrimary)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("export-confirm")
        }
    }

    private var exporting: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s16) {
            Text("Rendering…").saudadeFont(.displayS).foregroundStyle(Color.ink)
            ProgressView(value: model.exportProgress)
            Button("Cancel", role: .cancel) { cancelAndDismiss() }
        }
    }

    private func finished(_ result: (url: URL, seconds: Double, bytes: Int64)) -> some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s16) {
            Label("Exported", systemImage: "checkmark.circle.fill").saudadeFont(.displayS).foregroundStyle(Color.statusReady)
            Text("\(result.url.lastPathComponent) · \(formatTimecode(result.seconds)) · "
                 + ByteCountFormatter.string(fromByteCount: result.bytes, countStyle: .file))
                .saudadeFont(.meta).foregroundStyle(Color.ink2)
            if savedToFiles {
                Label("Saved to Files", systemImage: "folder").saudadeFont(.caption).foregroundStyle(Color.ink2)
            }
            HStack(spacing: SaudadeSpace.s16) {
                ShareLink(item: result.url) {
                    Label("Share…", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: SaudadeSize.Touch.hit)
                }
                .buttonStyle(.saudadePrimary)
                Button { saveCopy = copyForFiles(result.url) } label: {
                    Label("Save to Files", systemImage: "folder").frame(maxWidth: .infinity, minHeight: SaudadeSize.Touch.hit)
                }
                .buttonStyle(.saudadeSecondary)
            }
        }
    }

    /// `fileMover` moves its file, so it gets a copy and the original stays shareable.
    private func copyForFiles(_ url: URL) -> URL? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let copy = dir.appendingPathComponent(url.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: copy)
            return copy
        } catch {
            return nil
        }
    }

    private func cancelAndDismiss() {
        task?.cancel()
        dismiss()
    }
}
#endif
