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
///
/// The open iPhone Duo uses it too (`mode`): the sidebar widens to the fold when the phone is
/// half folded like a book, and the project and the Radio are laid out on its two pages.
struct PadRootView: View {
    var mode: LayoutMode = .regular
    @Environment(\.foldInfo) private var fold
    @Environment(AppSession.self) private var session
    @State private var sidebarShown = true
    @State private var showShortcuts = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The sidebar slides in `dur-move`; under Reduce Motion it appears at once.
    private var sidebarAnimation: Animation? {
        SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion)
    }

    /// A project takes the whole width, the sidebar over it; on the Duo's two pages so does the Radio.
    private var isProjectOpen: Bool {
        if case .project = session.selection { return true }
        return session.selection == .radio && mode != .regular
    }

    /// The fold beside the sidebar, when the phone is half folded like a book.
    private var bookFold: CGRect? {
        guard mode == .twoPage, let fold, fold.isHalfFolded else { return nil }
        return fold.frame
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
                    .safeAreaPadding(.leading, isProjectOpen ? 0 : (bookFold?.width ?? 0) / 2)
                    .background(Color.canvas.ignoresSafeArea())   // also beside and above the bars
                    .sessionToast(session)
                    .safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayer() }
                    .animation(.easeInOut(duration: 0.2), value: session.miniPlayer != nil)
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
                        .compositingGroup()   // one shadow for the whole panel, not one per card
                        .shadow(color: .black.opacity(0.2), radius: 16, x: 4)
                }
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .background(Color.canvas)
        .onChange(of: session.selection) { _, _ in
            withAnimation(sidebarAnimation) { sidebarShown = !isProjectOpen }
        }
        // Folding or turning the Duo can make the Radio take the whole width.
        .onChange(of: isProjectOpen) { _, open in sidebarShown = !open }
        .onAppear { sidebarShown = !isProjectOpen }
        .onReceive(NotificationCenter.default.publisher(for: .lfbShowShortcuts)) { _ in showShortcuts = true }
        .sheet(isPresented: $showShortcuts) { ShortcutsSheet() }
    }

    private func sidebar(selection: Binding<SidebarSelection>) -> some View {
        SidebarView(selection: selection)
            .scrollContentBackground(.hidden)
            // On the Duo the list's cards ran into the sidebar's trailing edge.
            .contentMargins(.trailing, fold == nil ? nil : SaudadeSpace.s16, for: .scrollContent)
            .background(Color.sidebar.ignoresSafeArea())
            // A fixed-width column: past the first accessibility size its words broke mid-word.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .frame(width: bookFold?.minX ?? SaudadeSize.Touch.sidebar)
            .padding(.trailing, (bookFold?.width ?? 0) / 2)
            .background(Color.sidebar.ignoresSafeArea())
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
            if mode == .regular {
                RadioView(station: session.radio)
            } else {
                DuoRadioView(station: session.radio, axis: mode == .tabletop ? .horizontal : .vertical)
            }
        case .project(let id):
            if let model = session.activeModel, model.project.id == id {
                Group {
                    if mode == .regular {
                        PadProjectView(model: model)
                    } else {
                        DuoProjectView(model: model, isLaptop: mode == .tabletop)
                    }
                }
                    .environment(\.noteReveal, model.notesRevealed)
                    .id(id)   // fresh toolbar and focus state when switching projects
            } else {
                ProgressView()
            }
        }
    }
}
#endif
