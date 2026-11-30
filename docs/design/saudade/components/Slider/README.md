# Slider
A value row: name and value on one line, a thin track beneath. Used for master Warmth / Reverb / Vinyl, background level, length, busyness.

- Row: 8 pt vertical padding, `stroke-hairline` `hairline` bottom rule; name `body`, value `readout` (mono, tabular).
- Track 4 pt, `surface-sunk` + 1 pt `hairline`; fill `accent`; thumb 16 pt white (touch 24, system).
- A 1 × 10 pt `ink-3` tick marks the style default; double-click (or the row's Reset menu) returns to it.
- Disabled: fill and labels `ink-3`.
- No explanatory sentence under the row; help goes in `.help()` and `.accessibilityHint` ("Low-pass filter on the whole mix").

**SwiftUI:** `LabeledContent` with `Slider(value:in:)` beneath, `.tint(theme.accent)`; value `Text` `.monospacedDigit()`. Slider steps: 1 for 0–100, 5 s for length. Haptic `.selection` at the default tick on iOS.
