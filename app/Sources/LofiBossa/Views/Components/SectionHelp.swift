import SwiftUI

/// A small ? beside a settings section's heading that explains the section in two or three
/// plain sentences: a 300 pt popover on the Mac and iPad, a short sheet on iPhone
/// (overlay-tokens.json `help`).
struct SectionHelp: View {
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    @State private var isShown = false

    var body: some View {
        Button { isShown = true } label: {
            Image(systemName: "questionmark.circle")
                .font(.system(size: 18))
                .foregroundStyle(Color.ink2)
                .frame(width: SaudadePlatform.current.isTouch ? 44 : 28,
                       height: SaudadePlatform.current.isTouch ? 44 : 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("About \(Text(title))"))
        .help(Text("About \(Text(title))"))
        .popover(isPresented: $isShown) {
            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                Text(title)
                    .saudadeFont(.displayS)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(text)
                    .saudadeFont(.body)
                    .foregroundStyle(Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(width: 300, alignment: .leading)
            .presentationDetents([.height(260)])
            .presentationCompactAdaptation(.sheet)
        }
    }
}
