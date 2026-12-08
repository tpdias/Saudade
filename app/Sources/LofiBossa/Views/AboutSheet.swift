import SwiftUI

/// Who the app is by, and the few settings that live outside a song: the "Credits & Settings"
/// sheet opened from the library's footer.
struct AboutSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String
        return build.map { "\(short) (\($0))" } ?? short
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: SaudadeSpace.s24) {
                    VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                        Text(verbatim: LFBBrand.name).saudadeFont(.displayL).foregroundStyle(Color.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text(LibraryFooter.tagline).saudadeFont(.body).foregroundStyle(Color.ink2)
                        Text("Version \(version)").saudadeFont(.meta).foregroundStyle(Color.ink3)
                    }

                    section("Settings") {
                        NoteEffectsPicker()
                        Button("Replay the Tutorial") {
                            dismiss()
                            session.onboarding.replay(session)
                        }
                        .buttonStyle(.saudadePlain)
                        .accessibilityIdentifier("replay-tutorial")
                    }

                    section("Credits") {
                        credit("Music model", "Anticipatory Music Transformer by John Thickstun, David Hall, Chris Donahue and Percy Liang (Stanford CRFM), Apache 2.0. It runs on your device and never leaves it.")
                        credit("Trained on", "The Lakh MIDI Dataset by Colin Raffel, the Groove MIDI Dataset by Google Magenta and GuitarSet, all CC BY 4.0.")
                        credit("Sound", "General MIDI instruments from macOS; on iPhone and iPad, the GeneralUser GS SoundFont by S. Christian Collins.")
                        credit("Type", "Fraunces, by the Undercase Type project (SIL Open Font License).")
                        credit("Characters and design", "The clay characters and the Saudade design system were made for this app.")
                    }

                    Text("© 2026 Thiago Parisotto Dias. All rights reserved.")
                        .saudadeFont(.meta).foregroundStyle(Color.ink3)
                }
                .padding(SaudadeSpace.s24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.saudadePrimary)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("about-done")
            }
            .padding(SaudadeSpace.s16)
        }
        .background(Color.canvas)
        #if os(macOS)
        .frame(width: 480, height: 600)
        #endif
        .accessibilityIdentifier("about-sheet")
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
            Text(title).saudadeFont(.headline).foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func credit(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s2) {
            Text(title).saudadeFont(.label).foregroundStyle(Color.ink)
            Text(text).saudadeFont(.body).foregroundStyle(Color.ink2)
        }
    }
}

/// The strip under the library: the copyright, and the way into Credits & Settings.
struct LibraryFooter: View {
    static let tagline: LocalizedStringKey = "Lo-fi and bossa nova, written on your device."
    @State private var showingAbout = false

    var body: some View {
        HStack(spacing: SaudadeSpace.s12) {
            Text("© 2026 Thiago Parisotto Dias")
                .saudadeFont(.meta).foregroundStyle(Color.ink3)
            Spacer(minLength: SaudadeSpace.s8)
            Button("Credits & Settings") { showingAbout = true }
                .buttonStyle(.saudadePlain)
                .accessibilityIdentifier("open-about")
        }
        .padding(.horizontal, SaudadeSpace.contentInset)
        .padding(.vertical, SaudadeSpace.s8)
        .background(Color.canvas)
        .sheet(isPresented: $showingAbout) { AboutSheet() }
    }
}

/// The name and the one-line promise at the top of the home screen.
struct LibraryBrandHeader: View {
    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
            Text(verbatim: LFBBrand.name)
                .saudadeFont(.displayL).foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            Text(LibraryFooter.tagline)
                .saudadeFont(.body).foregroundStyle(Color.ink2)
        }
    }
}
