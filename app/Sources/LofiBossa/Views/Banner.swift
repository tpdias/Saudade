import SwiftUI

// The project screens' status banners, built on `StatusBanner` (Views/Components). Copy follows
// the README: one sentence that says what happened and what still works; no "Generator ready".

/// The generator's state, shown only when it is not ready: "Starting…" or "Offline". Status is
/// quiet when things work, so the ready state draws nothing.
struct GeneratorStatusPill: View {
    let status: GeneratorStatus

    var body: some View {
        switch status {
        case .ready:
            EmptyView()
        case .starting, .loadingModel:
            HStack(spacing: SaudadeSpace.s4) {
                ProgressView().controlSize(.mini)
                Text(status.waitingLabel).saudadeFont(.caption).foregroundStyle(Color.ink2)
            }
            .accessibilityElement(children: .combine)
        case .offline:
            Label {
                Text("Offline").saudadeFont(.caption).foregroundStyle(Color.ink2)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.statusCaution)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The generator can't write: what happened and what to do, in the person's words
/// (`GeneratorProblem`), with Try Again; Details opens the technical log.
struct OfflineBanner: View {
    let reason: String?
    let onRestart: () -> Void
    let onShowLog: () -> Void
    @Environment(AppSession.self) private var session: AppSession?

    var body: some View {
        // The tutorial has said so itself, and needs the room.
        if session?.onboarding.isRunning != true {
            StatusBanner(.caution, Text("Saudade can't write new music right now."),
                         action: .init("Try Again", identifier: "generator-restart", perform: onRestart),
                         secondaryAction: .init("Details", perform: onShowLog)) {
                Text(reason ?? L("Your songs still play and edit."))
                    .saudadeFont(.caption)
                    .foregroundStyle(Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct GenerationErrorBanner: View {
    let message: String
    let detail: String?
    let onRetry: () -> Void

    @State private var showDetail = false

    var body: some View {
        StatusBanner(.failure, Text(verbatim: message),
                     action: .init("Try Again", identifier: "generation-retry", perform: onRetry),
                     secondaryAction: detail == nil ? nil
                        : .init(showDetail ? "Hide Details" : "Details") { showDetail.toggle() }) {
            Text("Your song is unchanged.").saudadeFont(.caption).foregroundStyle(Color.ink2)
            if showDetail, let detail {
                Text(verbatim: detail)
                    .saudadeFont(.readout)
                    .foregroundStyle(Color.ink2)
                    .textSelection(.enabled)
            }
        }
    }
}
