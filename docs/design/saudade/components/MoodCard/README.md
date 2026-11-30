# MoodCard
A mood ("scene") to start a project or tune the Radio: image, name in the display face, and its recipe.

**Consumer provides:** mood (name, style, BPM, key, art), selection.

- 200 × 184 (iPhone full width × 96 in a list variant), `radius-card`, `surface` with 1 pt `hairline`.
- Art 120 pt tall: the mood scene image (see the asset prompts), no text on it. Missing art falls back to the style band with the sleeve disc.
- Name `display-m` 20; meta 11 pt mono caps `ink-3`: "LO-FI · 72 BPM · A MIN".
- Selected: 2 pt `accent` ring + a 22 pt check disc on the art. Hover lifts with `shadow-raised`. Focus ring.
- On Radio the selected mood starts playing on the next song; no confirmation.

**SwiftUI:** `Button` in a horizontal `ScrollView` (`.scrollTargetBehavior(.viewAligned)`) or `LazyVGrid`; `Image(...).resizable().scaledToFill()`. `.accessibilityLabel("Rainy study, Lo-Fi, 72 BPM, A minor")`.
