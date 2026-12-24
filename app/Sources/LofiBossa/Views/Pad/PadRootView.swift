#if os(iOS)
import SwiftUI

/// iPad (and any regular-width iOS window): the Mac layout, touch-sized (docs/design/saudade).
///
/// - **Sidebar** (300 pt): pinned beside the library; hidden while a project is open, and the
///   toolbar button then shows it as an overlay so the lanes keep their width.
/// - **Library**: the shared grid (3 columns in landscape, a tap opens a card, long press for the
///   context menu).
/// - **Project**: `PadProjectView` (recipe bar, track rows, transport, inspector, piano roll).
///
/// Narrow Split View / Slide Over windows get the compact size class and never reach this view.
struct PadRootView: View {
    @Environment(AppSession.self) private var session
    @State private var sidebarShown = true
    @State private var showShortcuts = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The sidebar slides in `dur-move`; under Reduce Motion it appears at once.
    private var sidebarAnimation: Animation? {
        SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion)
    }

    private var isProjectOpen: Bool {
        if case .project = session.selection { return true }
        return false
    }

    var body: some View {
        @Bindable var session = session
        HStack(spacing: 0) {
            if sidebarShown && !isProjectOpen {
                sidebar(selection: $session.selection)
                    .transition(.move(edge: .leading))
                Divider()
            }
            NavigationStack {
                detail
                    .sessionToast(session)
                    .safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayer() }
                    .animation(.easeInOut(duration: 0.2), value: session.backgroundModel != nil)
                    .storeNotices(session.store)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                withAnimation(sidebarAnimation) { sidebarShown.toggle() }
                            } label: {
                                Image(systemName: "sidebar.leading")
                            }
                            .accessibilityLabel(sidebarShown ? L("Hide Projects") : L("Show Projects"))
                            .accessibilityIdentifier("pad-sidebar-toggle")
                        }
                    }
            }
        }
        .overlay(alignment: .leading) {
            // While a project is open the sidebar slides in over the stage instead of squeezing it.
            if sidebarShown && isProjectOpen {
                ZStack(alignment: .leading) {
                    Color.black.opacity(0.18).ignoresSafeArea()
                        .onTapGesture { withAnimation(sidebarAnimation) { sidebarShown = false } }
                        .accessibilityLabel("Close Projects")
                        .accessibilityAddTraits(.isButton)
                    sidebar(selection: $session.selection)
                        .shadow(color: .black.opacity(0.2), radius: 16, x: 4)
                }
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .background(Color.canvas)
        .onChange(of: session.selection) { _, _ in
            withAnimation(sidebarAnimation) { sidebarShown = !isProjectOpen }
        }
        .onAppear { sidebarShown = !isProjectOpen }
        .onReceive(NotificationCenter.default.publisher(for: .lfbShowShortcuts)) { _ in showShortcuts = true }
        .sheet(isPresented: $showShortcuts) { ShortcutsSheet() }
    }

    private func sidebar(selection: Binding<SidebarSelection>) -> some View {
        SidebarView(selection: selection)
            .scrollContentBackground(.hidden)
            .background(Color.sidebar.ignoresSafeArea())
            // A fixed-width column: past the first accessibility size its words broke mid-word.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .frame(width: SaudadeSize.Touch.sidebar)
    }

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
                PadProjectView(model: model)
                    .environment(\.noteReveal, model.notesRevealed)
                    .id(id)   // fresh toolbar and focus state when switching projects
            } else {
                ProgressView()
            }
        }
    }
}
#endif
