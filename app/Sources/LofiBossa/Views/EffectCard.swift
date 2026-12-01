import SwiftUI

/// A mix effect as a Saudade value row (components/Slider): name and value on one line, a thin
/// track beneath. The caption is the tooltip and accessibility hint, never a sentence on screen.
/// Used for Warmth, Reverb and Vinyl and the background level on every layout.
struct EffectCard: View {
    let title: LocalizedStringKey
    let caption: LocalizedStringKey
    let glyph: SaudadeGlyph
    @Binding var amount: Double          // 0...1, displayed as 0...100
    var defaultValue: Double? = nil

    init(title: LocalizedStringKey, caption: LocalizedStringKey, symbol: String, amount: Binding<Double>,
         defaultValue: Double? = nil) {
        self.init(title: title, caption: caption, glyph: .system(symbol), amount: amount, defaultValue: defaultValue)
    }

    init(title: LocalizedStringKey, caption: LocalizedStringKey, glyph: SaudadeGlyph, amount: Binding<Double>,
         defaultValue: Double? = nil) {
        self.title = title
        self.caption = caption
        self.glyph = glyph
        self._amount = amount
        self.defaultValue = defaultValue
    }

    var body: some View {
        ValueSlider(title: title, value: $amount, defaultValue: defaultValue, help: caption)
    }
}
