import SwiftUI

/// The regular layout (Mac, iPad): library when the sidebar points at "All Projects" or
/// "Recently Deleted", otherwise the open project. The generator, the selection and the open
/// project's view model live in `AppSession`, above the layout switch.
struct RootView: View {
    @Environment(ProjectStore.self) private var store
    @Environment(AppSession.self) private var session
    @State private var showInspector: Bool
    @State private var showShortcuts = false
    @State private var miniPlayerHeight: CGFloat = 0

    /// On compact width `.inspector` becomes a sheet, so the phone placeholder starts with it closed.
    init(showsInspectorInitially: Bool = true) {
        _showInspector = State(initialValue: showsInspectorInitially)
    }

    var body: some View {
        @Bindable var session = session
        NavigationSplitView {
            SidebarView(selection: $session.selection)
        } detail: {
            detail
                .sessionToast(session)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    MiniPlayer().onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { miniPlayerHeight = $0 }
                }
                .animation(.easeInOut(duration: 0.2), value: session.miniPlayer != nil)
                .storeNotices(store)
        }
        .onReceive(NotificationCenter.default.publisher(for: .lfbToggleInspector)) { _ in showInspector.toggle() }
        .onReceive(NotificationCenter.default.publisher(for: .lfbShowInspector)) { _ in showInspector = true }
        .onReceive(NotificationCenter.default.publisher(for: .lfbShowShortcuts)) { _ in showShortcuts = true }
        .sheet(isPresented: $showShortcuts) { ShortcutsSheet() }
    }

    /// With an inspector the detail becomes a split as tall as the window, and the mini player's
    /// inset reaches neither side: the song and the inspector each make room for it.
    private var miniPlayerRoom: CGFloat { session.miniPlayer == nil ? 0 : miniPlayerHeight }

    @ViewBuilder private var detail: some View {
        switch session.selection {
        case .allProjects:
            LibraryGridView(isTrash: false, status: session.generator.currentStatus, onOpen: session.open)
        case .recentlyDeleted:
            LibraryGridView(isTrash: true, onOpen: session.open)
        case .folder(let id):
            LibraryGridView(isTrash: false, folderID: id, onOpen: session.open)
                .id(id)
        case .radio:
            RadioView(station: session.radio)
        case .project(let id):
            if let model = session.activeModel, model.project.id == id {
                ProjectStageView(model: model, showInspector: $showInspector)
                    .environment(\.noteReveal, model.notesRevealed)
                    .safeAreaPadding(.bottom, miniPlayerRoom)
                    .inspector(isPresented: $showInspector) {
                        InspectorView(model: model)
                            .safeAreaPadding(.bottom, miniPlayerRoom)
                            .inspectorColumnWidth(min: 240, ideal: SaudadeSize.inspector, max: 340)
                    }
                    .id(id)   // fresh toolbar/focus state when switching projects
            } else {
                ProgressView()
            }
        }
    }
}
