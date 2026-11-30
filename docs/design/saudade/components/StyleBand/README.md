# StyleBand
The hero of a project and of Radio: the song's sleeve, its liner-note line and its title on a field of the style's colour.

**Consumer provides:** style (`lofi` | `bossa`), sleeve art (mood image or the code-drawn disc), title, meta values (style, key, BPM, length, take), up to three band actions.

| Part | Mac / iPad | iPhone | Tokens |
| --- | --- | --- | --- |
| Band height | `size-band` 196 pt expanded · `size-band-compact` 56 pt | 148 pt · 52 pt | `lofi-band` / `bossa-band` |
| Sleeve | `size-sleeve` 132 (iPad 148) · `radius-sleeve` 4 · `shadow-sleeve` | 88 | |
| Meta line | `meta` style, uppercase, `·` separated | same | `lofi-band-ink-2` / `bossa-band-ink-2` |
| Title | `display-xl` 44 (iPad 44, iPhone 30) | | `stage-ink` (Lo-Fi), `bossa-band-ink` |
| Actions | 34 pt capsules, right-aligned, bottom | in the toolbar instead | `btn-band`, `btn-glow` |

**Behaviour**
- Collapses to compact when the stage scrolls, when the window is under 720 pt tall, or when the piano roll is open. Collapse is a `dur-move` height change; Reduce Motion swaps instantly.
- Switching style cross-fades band, stage and accents over `dur-theme`. Nothing slides.
- The band is content, not chrome: the window toolbar (glass) floats above it with title hidden; the band carries the title.
- Only one primary action lives on the band (Generate New Take). Extend and the style switch are secondary capsules.

**SwiftUI:** a `VStack` in a `ScrollView` header with `.background(theme.band)`, `.toolbarBackgroundVisibility(.hidden)` on Mac so the system glass toolbar sits over it; title `Text` with `.font(.custom("Fraunces", size: 44, relativeTo: .largeTitle))`; actions are `Button` with a custom `ButtonStyle` (capsule). Compact state via `onScrollGeometryChange`.

**Do** keep text off the sleeve art. **Don't** add a second filled capsule or a status pill to the band.
