# TrackRow
One instrument on Mac and iPad: a tag column on the stage, then its NoteLane. No card around it; rows are separated by `stage-line`.

**Consumer provides:** track (instrument key, instrument name, mute/solo/lock state, volume, effects), lane content.

| Part | Mac | iPad | Tokens |
| --- | --- | --- | --- |
| Tag column | `size-track-tag` 200 | 240 | ground `stage`, text `stage-ink`, `stage-ink-2` |
| Row height | `size-lane-min` 88, grows with window | 112 | |
| Glyph | 12 pt shape (square, triangle, circle, diamond, bar, chevron, ring) + instrument icon (icon set) | 14 pt | `track-<instrument>` |
| Mute / Solo / Lock | 24×20 keys | 36×32 | off: 1 pt `stage-line-strong` outline; mute on: `stage-ink-2` fill; solo on: `glow` fill; lock on: `stage-ink` fill |
| Instrument menu | `label`, `stage-ink-2`, chevron | | |
| Volume | value in `readout`, hover reveals a mini slider | always visible | |
| Effects / Rewrite | icon buttons, appear on hover and focus (always on touch) | | |

**States:** default · hover (tag column lifts to 6% white, buttons appear) · selected (glow 2 pt left edge on the tag column and `lofi-wash` on the tag) · muted (lane at 28%, name stays full) · soloed (others dim to 28%) · locked (lock key filled; Generate skips it; lane unchanged) · rewriting (lane shows the write head, see GenerationProgress) · focus (`focus-stage` ring around the tag column).

**SwiftUI:** `HStack` of a tag `VStack` and the lane; `Menu` for the instrument; `Toggle` with a custom `ToggleStyle` for M / S / lock (keyboard M, S, L when the row is focused); the small wave beside the name opens the instrument's page in the Mixer, where its effects are. Context menu (`.contextMenu`) mirrors every button. Add Track is a plain button under the last row.
