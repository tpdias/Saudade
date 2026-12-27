import SwiftUI

/// The root of every window on every platform. Picks the layout from `LayoutMode` (size class
/// and fold, never the device model); everything that must survive a layout change lives in
/// `AppSession` above this switch.
///
/// - `.compact` → `Views/Phone/PhoneRootView.swift`
/// - `.regular` on iOS → `Views/Pad/PadRootView.swift` (the Mac layout, touch-sized)
/// - `.twoPage`, `.tabletop` → the same root with the Duo's project and Radio screens
///   (`Views/Duo`), so the library, the sidebar and open sheets stay put as the hinge moves
/// The Mac always gets `.regular` and the unchanged `RootView`.
struct AdaptiveRootView: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        LayoutModeReader { mode in
            Group {
                switch mode {
                #if os(macOS)
                default:
                    RootView()
                #else
                case .compact:
                    PhoneRootView()
                case .regular, .twoPage, .tabletop:
                    PadRootView(mode: mode)
                #endif
                }
            }
            .onChange(of: mode, initial: true) { _, now in session.onboarding.layout = now }
            #if os(macOS)
            // The tutorial's stage covers the window; the toolbar would float on top of it.
            .toolbarVisibility(session.onboarding.step?.isOnStage == true ? .hidden : .automatic, for: .windowToolbar)
            #endif
            // The first-launch tutorial: the stage, cards and coach marks. In here, where the fold is known, so its cards keep clear of it.
            .onboardingHost(session.onboarding, cards: true)
        }
        .environment(\.saudadeStyle, SaudadeStyle(session.activeModel?.project.style))
        .environment(\.noteClock, NoteClock { [weak session] in
            (session?.activeModel?.position ?? 0, session?.activeModel?.isPlaying ?? false)
        })
        .sheet(isPresented: Binding(get: { session.isCreatingProject }, set: { session.isCreatingProject = $0 })) {
            NewProjectFlow(onCancel: { session.isCreatingProject = false })
                .environment(session)
                .environment(session.store)
                #if os(iOS)
                .presentationSizing(.page)
                #endif
        }
        .onAppear {
            session.syncActiveModel(); DevTools.runDemoIfAsked(session); DevTools.runRadioIfAsked(session)
        }
        .announcesProgress(of: session.activeModel)
        .hapticBeat(of: session.activeModel)
        // App-wide commands that the menus (Mac) and hardware-keyboard shortcuts (iPad) post.
        .onReceive(NotificationCenter.default.publisher(for: .lfbNewProject)) { _ in
            if session.onboarding.allowsNewProject { session.newProject() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .lfbGenerate)) { _ in session.write(.newTake) }
        .onReceive(NotificationCenter.default.publisher(for: .lfbExtend)) { _ in session.write(.extend) }
        .onReceive(NotificationCenter.default.publisher(for: .lfbRewriteTrack)) { _ in session.write(.rewriteTrack) }
        .onReceive(NotificationCenter.default.publisher(for: .lfbCopySeed)) { _ in session.activeModel?.copySeedToPasteboard() }
        .onReceive(NotificationCenter.default.publisher(for: .lfbToggleLoop)) { _ in session.activeModel?.toggleLoop() }
    }
}
