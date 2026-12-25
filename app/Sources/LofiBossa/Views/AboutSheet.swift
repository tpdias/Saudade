import SwiftUI

/// Who the app is by, and the few settings that live outside a song: the "Credits & Settings"
/// sheet opened from the library's footer.
struct AboutSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var showingShortcuts = false

    /// The Mac, and iPad (often used with a keyboard); not iPhone.
    private static var listsShortcuts: Bool {
        #if os(macOS)
        true
        #else
        UIDevice.current.userInterfaceIdiom == .pad
        #endif
    }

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
                        if Self.listsShortcuts {
                            Button("Keyboard Shortcuts") { showingShortcuts = true }
                                .buttonStyle(.saudadePlain)
                                .accessibilityIdentifier("show-shortcuts")
                        }
                    }

                    #if DEBUG
                    section("Debug") {
                        Button("Reset the Tutorial as a New Install") {
                            Onboarding.isDone = false
                            dismiss()
                            session.onboarding.replay(session)
                        }
                        .buttonStyle(.saudadePlain)
                        .accessibilityIdentifier("reset-tutorial")
                    }
                    #endif

                    section("Credits") {
                        credit("The name", "Saudade is a Portuguese word with no exact match in English: the warm ache of missing a person, a place or a time.")
                        credit("Music model", "Anticipatory Music Transformer by John Thickstun, David Hall, Chris Donahue and Percy Liang (Stanford CRFM), Apache 2.0. It runs on your device and never leaves it.")
                        credit("Trained on", "The Lakh MIDI Dataset by Colin Raffel, the Groove MIDI Dataset by Google Magenta and GuitarSet, all CC BY 4.0.")
                        credit("Sound", "General MIDI instruments from macOS; on iPhone and iPad, the GeneralUser GS SoundFont by S. Christian Collins.")
                        credit("Type", "Fraunces, by the Undercase Type project (SIL Open Font License).")
                        credit("Characters and design", "The Saudade design system was made for this app. The clay characters and covers were made with Nano Banana (Google Gemini) from prompts written for this app.")
                        credit("Made with AI", "The code was written with Claude Opus 5.5 (Anthropic) and reviewed by Thiago Parisotto Dias. The pictures were made with Nano Banana (Google Gemini). Talk to your song and Start from a picture or words use Apple Intelligence on this device.")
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
        .sheet(isPresented: $showingShortcuts) { ShortcutsSheet() }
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

/// The brand's colours: Lo-Fi's violet into Bossa nova's sea green.
extension LinearGradient {
    static var saudadeBrand: LinearGradient {
        LinearGradient(colors: [.lofiAccent, .bossaAccent], startPoint: .leading, endPoint: .trailing)
    }
}

/// The name and the one-line promise at the top of the home screen: the record, the wordmark in
/// the brand gradient and the subtitle, centred. (The final logo is being drawn; see
/// docs/design/ASSET_PROMPTS_2.md. This is the code-drawn stand-in.)
struct LibraryBrandHeader: View {
    var body: some View {
        VStack(spacing: SaudadeSpace.s8) {
            SaudadeMark(size: 64)
                .shadow(color: Color.lofiAccent.opacity(0.35), radius: 18, y: 6)
            Text(verbatim: LFBBrand.name)
                .saudadeFont(.displayL)
                .foregroundStyle(LinearGradient.saudadeBrand)
                .accessibilityAddTraits(.isHeader)
            Text(LibraryFooter.tagline)
                .saudadeFont(.body).foregroundStyle(Color.ink2)
                .multilineTextAlignment(.center)
            Capsule().fill(LinearGradient.saudadeBrand).frame(width: 48, height: 3)
                .padding(.top, SaudadeSpace.s4)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// The logo at the top of the sidebar.
struct SidebarBrand: View {
    var body: some View {
        HStack(spacing: SaudadeSpace.s8) {
            SaudadeMark(size: 36)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: LFBBrand.name)
                    .saudadeFont(.displayS)
                    .foregroundStyle(LinearGradient.saudadeBrand)
                Text("Lo-fi · Bossa nova").saudadeFont(.meta).foregroundStyle(Color.ink3)
            }
        }
        .padding(.vertical, SaudadeSpace.s4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// "Credits & Settings" in the sidebar.
struct SidebarAboutButton: View {
    @State private var showing = false
    var body: some View {
        Button { showing = true } label: {
            Label("Credits & Settings", systemImage: "gearshape")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.saudadePlain)
        .accessibilityIdentifier("open-about")
        .sheet(isPresented: $showing) { AboutSheet() }
    }
}
