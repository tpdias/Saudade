# GenerationProgress
How writing looks: per-track progress where the notes will appear, plus a write head that draws notes into each lane as they arrive.

- Each lane shows its own progress: a write head (2 pt `glow` line with a 12 pt halo) moving left to right; notes appear behind it at full colour; ahead of it the lane is empty with faint bar lines.
- The tag column shows a 6 pt progress bar in the track colour and a percentage in `readout`. Locked tracks show "Kept" instead.
- The band's Generate button becomes Stop (secondary capsule); the rest of the UI stays usable (play what's already written).
- Starting (model loading): the band meta line reads "STARTING…" and lanes show a slow `dur-write-pulse` on the write head at 0.
- Failed: the lane keeps what it had; a failure Banner names the track.
- Reduce Motion: no pulse, no halo animation; notes appear in 4-bar chunks.

**SwiftUI:** `ProgressView(value:)` with a custom `ProgressViewStyle` for the bars; write head as a lane overlay. `.accessibilityValue("Guitar 64 percent")`; announce completion.
