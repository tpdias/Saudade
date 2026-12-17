import SwiftUI

/// Whether the person has agreed to let Saudade read a picture for a song. Asked once per
/// device, the first time a picture is added (Choose a Picture or Use Picture); Not Now asks
/// again next time. Replaying the tutorial doesn't reset it.
enum PictureConsent {
    static let key = "lfb.inspire.pictureConsent"

    static var isGiven: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

/// "Use a picture for this song?": what happens to the picture, before the first one is used.
/// A sheet on iPhone and iPad, a popover by the picture well on the Mac.
struct PictureConsentView: View {
    /// A picture was dropped (the agree button uses it) rather than about to be chosen.
    let dropped: Bool
    let agree: () -> Void
    let decline: () -> Void
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s20) {
            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                Image(systemName: "photo")
                    .font(.system(size: 30))
                    .foregroundStyle(style.accent)
                    .accessibilityHidden(true)
                Text("Use a picture for this song?")
                    .saudadeFont(.displayM)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("Saudade reads the picture's light, colours and scene to choose the style, tempo, key and sound.")
                    .saudadeFont(.body)
                    .foregroundStyle(Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: SaudadeSpace.s16) {
                #if os(macOS)
                row("checkmark.square", "Only the picture you choose", "Saudade sees the one file you pick or drop.")
                #else
                row("checkmark.square", "Only the picture you choose",
                    "The system photo picker opens. The rest of the library stays closed to Saudade.")
                #endif
                row("cpu", "Read on this device", "Apple Intelligence looks at it here. It is never uploaded.")
                row("square.on.circle", "Kept only as the cover",
                    "It is saved with the song only if you keep it as the cover. Remove it at any step.")
            }
            Text("Asked only this once.")
                .saudadeFont(.caption)
                .foregroundStyle(Color.ink3)
            #if os(macOS)
            HStack {
                Spacer()
                Button("Not Now", action: decline).keyboardShortcut(.cancelAction)
                Button(dropped ? "Use Picture" : "Choose a Picture", action: agree)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("picture-consent-agree")
            }
            #else
            VStack(spacing: SaudadeSpace.s8) {
                Button(action: agree) {
                    Text(dropped ? "Use Picture" : "Choose a Picture").frame(maxWidth: .infinity)
                }
                .buttonStyle(.saudadePrimary)
                .controlSize(.large)
                .accessibilityIdentifier("picture-consent-agree")
                Button(action: decline) { Text("Not Now").frame(maxWidth: .infinity) }
                    .buttonStyle(.saudadePlain)
                    .controlSize(.large)
            }
            #endif
        }
        #if os(macOS)
        .padding(SaudadeSpace.s20)
        .frame(width: 340)
        #else
        .padding(SaudadeSpace.s24)
        #endif
    }

    private func row(_ symbol: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SaudadeSpace.s12) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundStyle(Color.ink)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).saudadeFont(.headline).foregroundStyle(Color.ink)
                Text(text).saudadeFont(.caption).foregroundStyle(Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
