# Knob
Compact rotary control for the five per-track effects (Warmth, Grit, Echo, Reverb, Pan) in a dense strip. The app has none at the moment: an instrument's effects are sliders in the Mixer's Space section.

- 40 pt dial (touch 52) in a 56 pt column; 270° sweep; track `hairline` 3 pt, value arc `accent` 3 pt; cap `surface` with `control-stroke`; indicator `ink` 2 pt.
- Pan is bipolar: the arc grows from 12 o'clock.
- Value under the dial in `readout` 12; name `caption` `ink-2`.
- Drag vertically (Shift for fine), scroll, or arrow keys ±1 / ±10; double-click resets.
- Focus ring is a circle at 2 pt offset.

**SwiftUI:** custom view over `Slider` semantics: `.accessibilityRepresentation { Slider(value: $v, in: 0...100) { Text(name) } }` so VoiceOver and Full Keyboard Access get a native slider. Custom drawing: yes (Canvas or `Circle().trim`).
