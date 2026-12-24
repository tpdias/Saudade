#if os(iOS)
import SwiftUI

/// The project on iPad: the Mac stage, touch-sized (HANDOFF §4, artboards "iPad · …").
///
/// - Toolbar: project name (tap to rename) with "Style · length · Version N · Saved", Undo, Redo,
///   Export, inspector toggle. Keyboard hints are not drawn; with a hardware keyboard the same
///   shortcuts come from `AppCommands` (hold ⌘ to list them).
/// - Inspector (Sound, Versions) is a 320 pt column when the window is at least 1100 pt wide; in
///   portrait or a narrow window it starts hidden and the toggle slides it over the stage from the
///   trailing edge. The Model popup leaves the recipe bar at the same width, as on a narrow Mac.
/// - While the piano roll is open the inspector hides to give the roll its width.
struct PadProjectView: View {
    @Bindable var model: ProjectViewModel

    /// The user's choice; nil follows the width (shown when wide, hidden when narrow).
    @State private var inspectorChoice: Bool?
    @State private var width: CGFloat = 1194
    @State private var showExport = false
    @State private var showLog = false
    @State private var renaming = false
    @State private var draftName = ""

    static let wideBreakpoint: CGFloat = 1100

    private var isWide: Bool { width >= Self.wideBreakpoint }
    private var inspectorShown: Bool { !model.isPianoRollOpen && (inspectorChoice ?? isWide) }
    private var snapshot: SongSnapshot? { model.displayedSnapshot }

    var body: some View {
        HStack(spacing: 0) {
            stage
            if inspectorShown && isWide {
                Divider()
                inspector
            }
        }
        .overlay(alignment: .trailing) {
            if inspectorShown && !isWide {
                ZStack(alignment: .trailing) {
                    Color.black.opacity(0.12)
                        .onTapGesture { withAnimation(.snappy) { inspectorChoice = false } }
                        .accessibilityLabel("Close Inspector")
                        .accessibilityAddTraits(.isButton)
                    inspector
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: SaudadeRadius.card, bottomLeadingRadius: SaudadeRadius.card))
                        .shadow(color: .black.opacity(0.2), radius: 16, x: -4)
                }
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .onChange(of: isWide) { _, _ in inspectorChoice = nil }   // rotating starts from the default again
        .background(Color.canvas)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar { toolbar }
        .focusedSceneValue(\.projectModel, model)   // lets the hardware-keyboard commands act on this project
        .onReceive(NotificationCenter.default.publisher(for: .lfbExport)) { _ in
            if snapshot != nil { showExport = true }
        }
        .onExportRequest(model) { showExport = true }
        .onReceive(NotificationCenter.default.publisher(for: .lfbToggleInspector)) { _ in toggleInspector() }
        .onReceive(NotificationCenter.default.publisher(for: .lfbShowInspector)) { _ in
            if !inspectorShown { toggleInspector() }
        }
        // The tutorial's Talk step: the inspector, on Talk, even in portrait (also when the
        // request came before this screen was up).
        .task(id: model.opensTalk) {
            guard model.opensTalk else { return }
            try? await Task.sleep(for: .milliseconds(300))
            model.opensTalk = false
            if !inspectorShown { toggleInspector() }
        }
        .sheet(isPresented: $showExport) { PadExportSheet(model: model) }
        .sheet(isPresented: $showLog) { PadLogSheet(log: model.generator.fullLog) }
        .alert("Rename Project", isPresented: $renaming) {
            TextField("Name", text: $draftName)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { model.rename(to: draftName) }
        }
    }

    private func toggleInspector() {
        withAnimation(.snappy) { inspectorChoice = !inspectorShown }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button(action: model.undo) { Image(systemName: "arrow.uturn.backward") }
                .disabled(!model.canUndo)
                .accessibilityLabel(model.undoTitle.map { L("Undo \($0)") } ?? L("Undo"))
            Button(action: model.redo) { Image(systemName: "arrow.uturn.forward") }
                .disabled(!model.canRedo)
                .accessibilityLabel(model.redoTitle.map { L("Redo \($0)") } ?? L("Redo"))
            Button { showExport = true } label: { Label("Export", systemImage: "square.and.arrow.up") }
                .disabled(snapshot == nil || model.isGenerating)
                .accessibilityIdentifier("export")
            Button(action: toggleInspector) { Image(systemName: "sidebar.trailing") }
                .disabled(model.isPianoRollOpen)
                .accessibilityLabel(inspectorShown ? L("Hide Inspector") : L("Show Inspector"))
                .accessibilityIdentifier("inspector-toggle")
        }
    }

    // MARK: Stage

    private var stage: some View {
        ProjectScreen(model: model, metrics: .pad,
                      onRename: { draftName = model.project.name; renaming = true },
                      onShowLog: { showLog = true })
            // The stage is dense editing chrome (track keys, lanes, the transport): past the
            // first accessibility size it stops growing, as in Apple's own editors, so it stays
            // on screen. What people read (the inspector, Talk, sheets) keeps growing.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .frame(minWidth: 0, maxWidth: .infinity)
    }

    private var inspector: some View {
        InspectorView(model: model)
            .frame(width: SaudadeSize.Touch.inspector)
            .frame(maxHeight: .infinity)
            .background(Color.surface)
    }
}

// MARK: - Generator log

/// "Show Log" on iOS: the generator's output in a sheet, with Copy.
struct PadLogSheet: View {
    let log: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(log.isEmpty ? L("No output yet.") : log)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(log.isEmpty ? Color.ink2 : Color.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(SaudadeSpace.s16)
            }
            .navigationTitle("Generator Log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Copy") { Pasteboard.copy(log) }.disabled(log.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
#endif
