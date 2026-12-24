import SwiftUI

/// What the library has to say about its files, at the top of every layout: changes that couldn't
/// be saved (with Try Again), and songs that couldn't be opened. Nothing when all is well.
struct StoreNotices: View {
    let store: ProjectStore

    var body: some View {
        VStack(spacing: 0) {
            if isFailed {
                StatusBanner(.failure, "Couldn't save your changes.",
                             action: .init("Try Again", identifier: "save-retry", perform: store.retryFailedSaves))
            }
            if store.unreadableCount > 0 {
                StatusBanner(.caution, store.unreadableCount == 1
                                ? Text("1 song couldn't be opened. Its file is unchanged.")
                                : Text("\(store.unreadableCount) songs couldn't be opened. Their files are unchanged."),
                             action: .init("Close", identifier: "unreadable-close", perform: store.dismissUnreadableNotice))
            }
        }
    }

    private var isFailed: Bool { if case .failed = store.saveState { true } else { false } }
    var isEmpty: Bool { !isFailed && store.unreadableCount == 0 }
}

extension View {
    /// Mac and iPad: over the detail, which takes the size it is offered and never demands the
    /// height of a wrapped banner (see the frame in `ProjectStageView`).
    func storeNotices(_ store: ProjectStore) -> some View {
        safeAreaInset(edge: .top, spacing: 0) { StoreNotices(store: store) }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }
}

/// iPhone and iPhone Duo: above the whole screen, whose own navigation bar an inset wouldn't move.
struct StoreNoticesStack<Content: View>: View {
    let store: ProjectStore
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            if !StoreNotices(store: store).isEmpty { StoreNotices(store: store) }
            content
        }
    }
}
