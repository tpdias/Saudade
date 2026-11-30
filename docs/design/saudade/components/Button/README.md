# Button
Four kinds: primary (one per view, the style accent), secondary (outlined), plain (text in accent) and destructive (outlined, failure ink). Band actions are covered in StyleBand.

| | Mac | iPad | iPhone |
| --- | --- | --- | --- |
| Height | `size-control` 28 | 36 | 44 (`touch`) |
| Padding | 12 | 16 | 18 |
| Radius | `radius-control` 6 | 6 | `radius-tile` 10 |
| Label | `body` 13, primary 600 | 15 | 17 |

**States:** default · hover (primary brightens 8%, secondary fills `surface-sunk`) · pressed (scale 0.97, `dur-tap`) · disabled (`surface-sunk` fill, `ink-3` label, no outline) · focus (`stroke-focus` 3 pt `focus` ring, 2 pt outside).

Primary uses `lofi-accent` / `bossa-accent` with `on-…-accent` text: never white text on the light-mode dark accent's dark-mode counterpart.

**SwiftUI:** `Button` with `.buttonStyle(.borderedProminent)` tinted `.tint(theme.accent)` for primary, `.bordered` for secondary, `.borderless` for plain, `role: .destructive` for destructive. Use system styles; only the band capsules and transport are custom.

**Copy:** verbs, two words max: Generate, Create Empty, Save Song, Export. No "Let's…".
