# SoundTile
One background sound: none, rain, forest, wind, ocean, fire, road, kitchen, white, grey, brown noise. A grid of them, with one level slider under it.

- Tile 56 × 48 (touch 72 × 60), `radius-tile`, 1 pt `control-stroke`, glyph 24 pt from the Saudade icon set, label `caption` under the tile, not inside.
- Noise colours are waveforms: white fast and jagged, grey medium, brown slow and deep.
- Selected: the tile fills with the style accent (`lofi-accent` / `bossa-accent`, glyph in `on-…-accent`) and the label turns `ink` 600. Not a wash plus border.
- Hover `surface-sunk`; focus ring on the square; disabled `ink-3` glyph.
- Selecting plays a 1 s preview at the current level when the song is stopped.

**SwiftUI:** `Picker` with `.pickerStyle(.palette)` where available, else a `LazyVGrid` of `Button`s with `.accessibilityAddTraits(.isSelected)`. Haptic `.selection`.
