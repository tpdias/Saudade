# Transport
Back to start, play/pause, loop and time, on a strip that continues the stage.

- Mac height `size-transport` 60 (iPad 76, iPhone floating 64 with `radius-card`). Ground: the stage colour darkened (`#0c0a16` Lo-Fi, `#061a1d` Bossa) so it reads as the end of the stage, not a toolbar.
- Play disc `size-play` 38 (iPad 52, iPhone 56), `glow` fill, `on-glow` glyph. Pressed: scale 0.94, `dur-tap`. It is the only filled circle in the app.
- Back and Loop: 32 pt (44 touch) icon buttons in `stage-ink-2`; Loop on = `glow` glyph on 16% glow.
- Time: `timecode`, current in `stage-ink`, duration in `stage-ink-2`. Never animates its width (tabular digits).
- Right side: the generator state as text only when it isn't ready ("Offline", "Starting…"); no green dot when all is well.

**SwiftUI:** `HStack` of `Button`s with a custom `ButtonStyle`; Space toggles play (`.keyboardShortcut(.space, modifiers: [])`), Return goes to start, L loops. `Text(timerInterval:)` is not used; time comes from the player clock with `.monospacedDigit()`.

**Haptics (iOS):** play/pause `.impact(.light)`; loop toggle `.selection`.
