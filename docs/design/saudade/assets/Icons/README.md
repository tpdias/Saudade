# Icons
Saudade's 21 custom glyphs: moods ×5, background sounds ×8, budget ×3, instruments ×4, Radio ×1.

- 24 × 24 grid, 2 pt margin, `stroke-icon` 1.75 round strokes. Each file has two groups: `line` (strokes) and `accent` (one solid shape, sometimes empty).
- Files are drawn in black (#000000). Import them as custom SF Symbols, with `line` as the primary layer and `accent` as the secondary layer. Then tint them; never use the black.
  - Off: `line` uses `ink-2` and `accent` uses the style `accent`.
  - On the stage: `line` uses `stage-ink-2` and `accent` uses `glow`.
  - Selected (in a filled SoundTile): both use `on-…-accent`.
- Sizes: 16 pt in menus, 20 pt in sidebars and rows, 24 pt in SoundTiles and mood rows.
- Instrument glyphs always sit beside the instrument's shape cue (square, triangle, circle, diamond) and the name.
