# TrackCard
iPhone's version of TrackRow: a stage-coloured card per instrument, header on top, lane below. The one place cards are used for tracks, because on a phone each track is a thing you tap into.

- Width: screen minus 2 × 16; `radius-card` 14; ground `stage`/`stage-bossa` in both appearances; 8 pt gap between cards (no outer frame).
- Header 44: glyph + name `headline` 17 + instrument `label` `stage-ink-2`; on the right Mute, Solo, More (each 44 × 44 hit target).
- Lane 96 pt, notes 8 pt thick. Tap the header to open the Track sheet (instrument, volume, effects, lock, rewrite). Long-press the lane to start a selection; the SectionBar becomes the bottom toolbar.
- Muted: lane 28%, M glyph `stage-ink`. Soloed: S in `glow`.
- Dynamic Type: the header grows (two lines allowed); the lane height stays; at accessibility sizes the instrument moves under the name.

**SwiftUI:** `VStack(spacing: 0)` with `.background(theme.stage, in: .rect(cornerRadius: 14))`; header `Button`s with `.frame(minWidth: 44, minHeight: 44)`; `.contentShape`. Haptic `.impact(.light)` on mute/solo.
