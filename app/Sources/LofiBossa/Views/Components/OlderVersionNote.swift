import SwiftUI

/// Over mix controls that are off because an older version is playing: why, and Restore to change
/// it. Draws nothing the rest of the time.
struct OlderVersionNote: View {
    let model: ProjectViewModel

    var body: some View {
        if let reason = model.mixBlocker {
            HStack(alignment: .firstTextBaseline, spacing: SaudadeSpace.s8) {
                Text(verbatim: reason)
                    .saudadeFont(.caption)
                    .foregroundStyle(Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Restore", action: model.restoreListeningVersion)
                    .buttonStyle(.saudadePlain).controlSize(.small)
                    .accessibilityIdentifier("older-version-restore")
            }
            .padding(.vertical, SaudadeSpace.s4)
            .accessibilityElement(children: .contain)
        }
    }
}
