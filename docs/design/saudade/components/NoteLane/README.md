# NoteLane
The music itself: one instrument's notes drawn as bars on the dark stage, with the ruler, playhead, loop range and section selection.

**Consumer provides:** notes (start, length, pitch row, velocity), track key, song length, playhead time, optional loop range and selection.

- Ground is `stage` (Lo-Fi) or `stage-bossa` in **every** appearance, so track colours are tuned once and always read (≥3:1 on both stages).
- Notes: `size-note` thick (Mac 6, touch 8), `radius-note`, fill `track-<instrument>`. Velocity maps to opacity 0.55–1.0. Pitch maps to rows within the lane (drums: 5 rows by kit piece).
- Played: full opacity. Ahead of the playhead: 62%. Under the playhead: a 4 pt halo in the track colour that releases over `dur-note-release`. Muted track: 28%.
- Bar lines `stage-line`, downbeats `stage-line-strong`. Ruler uses `ruler` numerals in `stage-ink-2`.
- Playhead: `stroke-playhead` 2 pt `playhead` with a 10 pt `lofi-glow`/`bossa-glow` halo. Moves `ease-linear`.
- Selection (drag across a lane, or across several to select a section of the song): glow tint 14% with 2 pt glow top and bottom edges; the `SectionBar` floats above it.
- Loop range: a 6 pt glow capsule in the ruler.
- Visual Effects setting Full / Subtle / Off: Subtle drops the halo and sparks; Reduce Motion behaves as Subtle.

**SwiftUI:** custom `Canvas` (one per lane) inside a shared horizontal `ScrollView`; playhead is an overlay driven by `TimelineView(.animation)`. Selection with `DragGesture`; keyboard: arrow keys move the playhead by a beat, Shift-arrows extend the selection. Expose each lane as one accessibility element ("Guitar, 42 notes, selected 0:28 to 0:44") with `accessibilityAdjustableAction` for the playhead.
