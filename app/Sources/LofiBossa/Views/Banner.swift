import SwiftUI

// The project screens' status banners, built on `StatusBanner` (Views/Components). Copy follows
// the README: one sentence that says what happened and what still works; no "Generator ready".

/// A banner with custom content, for one-offs. Prefer `StatusBanner` with a kind.
struct BannerView<Content: View>: View {
    var tint: Color = .ink3
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .top, spacing: SaudadeSpace.s12) {
            content
        }
        .padding(.horizontal, SaudadeSpace.contentInset)
        .padding(.vertical, SaudadeSpace.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface)
        .overlay(alignment: .top) { Rectangle().fill(tint).frame(height: 2) }
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline) }
    }
}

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

/// Elapsed time while a whole take is written. The lanes behind it show the sweep.
struct GeneratingBanner: View {
    let style: MusicStyle
    let length: Double
    let seed: UInt32
    let startedAt: Date
    let onCancel: () -> Void

    var body: some View {
        StatusBanner(.working, Text("Writing a new take"),
                     action: .init("Cancel", identifier: "generating-cancel", perform: onCancel)) {
            TimelineView(.periodic(from: startedAt, by: 1)) { timeline in
                let elapsed = max(Int(timeline.date.timeIntervalSince(startedAt)), 0)
                Text(verbatim: [style.title, formatTimecode(length), L("Seed \(String(seed))"),
                                formatTimecode(Double(elapsed))].joined(separator: " · "))
                    .saudadeFont(.meta)
                    .foregroundStyle(Color.ink3)
            }
        }
        .help("Usually under a minute. Cancelling keeps your current take.")
        .saudadeStyle(style)
    }
}

struct StartingBanner: View {
    var body: some View {
        StatusBanner(.neutral, "Starting the generator. Everything else is ready.")
    }
}

/// The generator can't write: what happened and what to do, in the person's words
/// (`GeneratorProblem`), with Try Again; Details opens the technical log.
struct OfflineBanner: View {
    let reason: String?
    let onRestart: () -> Void
    let onShowLog: () -> Void

    var body: some View {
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
