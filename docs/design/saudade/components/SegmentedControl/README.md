# SegmentedControl
Picks one of two to five peers: Lo-Fi / Bossa Nova, Sound / Versions, WAV / M4A / MIDI, Eco / Balanced / Fast.

- Mac: 28 pt track (`surface-sunk`), 24 pt segments, `label` 12. iPad 36. iPhone 32 pt segments in a 36 pt track (system).
- Selected: `surface` fill, `control-stroke` 1 pt, small shadow, label `ink` 600. Unselected: `ink-2`.
- The style switch shows a dot in each style's accent so the choice reads before the theme changes.
- Focus: ring around the whole control; arrows move the selection.

**SwiftUI:** `Picker(...).pickerStyle(.segmented)`. Don't restyle the system control; the dot is a `Label` icon.
