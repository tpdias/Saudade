import SwiftUI

/// A sound for the whole band at a press, above the channels; Compare plays the band as it was when
/// the Mixer opened. In one line where there is room, else the sounds scroll sideways under it.
struct BandSoundRow: View {
    let model: ProjectViewModel
    let height: CGFloat

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: SaudadeSpace.s12) {
                title.fixedSize()
                sounds.frame(maxWidth: 760)
                Spacer(minLength: 0)
                compare.fixedSize()
            }
            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        title.fixedSize()
                        Spacer(minLength: SaudadeSpace.s8)
                        compare.fixedSize()
                    }
                    // The largest text: under each other, and never wider than the page.
                    VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                        title.minimumScaleFactor(0.5)
                        compare
                    }
                }
                .frame(minHeight: height)
                ScrollView(.horizontal) { sounds }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Whole Band")
        .accessibilityIdentifier("band-sounds")
    }

    private var title: some View {
        Text("Whole Band").saudadeFont(.headline).foregroundStyle(Color.sgInk).lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }

    private var sounds: some View {
        let picked = model.bandSound
        return HStack(spacing: SaudadeSpace.s8) {
            ForEach(BandSound.all) { band in
                Button { model.pickBandSound(band) } label: {
                    Text(verbatim: band.title).saudadeFont(.label).lineLimit(1).fixedSize()
                        .padding(.horizontal, SaudadeSpace.s4)
                }
                .buttonStyle(MixerButtonStyle(height: height, isOn: band == picked))
                .accessibilityAddTraits(band == picked ? .isSelected : [])
                .accessibilityIdentifier("band-\(band.name)")
            }
        }
        .disabled(model.mixBlocker != nil)
    }

    /// With an instrument's page beside the channels (the open Duo), Compare is that page's.
    @ViewBuilder private var compare: some View {
        if model.mixerTrack == nil {
            CompareButton(model: model, height: height, help: "Hear the band as it was when you opened the Mixer")
        }
    }
}
