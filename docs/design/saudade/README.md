Saudade is a record sleeve you can play. Each song gets a sleeve, a liner-note line and a band of its style's colour. The music runs underneath on a dark stage: four coloured lanes, the most important thing on every screen. Native Apple chrome holds it all (sidebar, toolbar, inspector, sheets, glass), and the personality lives in the content.

## Principles

1. **The music is the interface.** The stage with its lanes is the hero of the Project and Radio screens. It gets the most space, the darkest ground and the only glow. Nothing sits on top of it except the playhead, the selection and the SectionBar.
2. **One sleeve, one band, one title.** Every song is introduced the same way: sleeve art, `meta` line, title in `display-xl` on the style band (StyleBand). Each screen has one hero.
3. **Two moods, one family.** Lo-Fi is night: indigo band, violet glow, a stage like a dark room. Bossa Nova is day: a sun-yellow band in light mode, an evening-sea band in dark mode, a deep-sea stage and gold glow. The structure, type and track colours never change between them. Only the band, stage, accent and glow do.
4. **Chrome is Apple's.** Sidebars, toolbars, inspectors, menus, sheets and segmented controls are system controls with system materials. Don't restyle them beyond `.tint`.
5. **Fewer containers.** Group with alignment, type and hairlines. Use a card only for an object you can pick up: a project, a mood, a track on iPhone. Never put a card inside a card.
6. **Numbers are confident.** Key, tempo, time, values and seed are set in mono (`readout`, `timecode`, `meta`), right-aligned and tabular, like a hi-fi readout.

## The Mixer

- **The song stays in sight.** The Mixer opens in a tray under the song's rows, made low, on the same transport. Mute, solo and lock are in the rows and nowhere else; an instrument's page opens in the same tray, with its row marked. On iPhone the Mixer is a page of its own.
- **Made of what the app is made of.** Thin rails with a white thumb, as in the inspector; levels stacked from the notes' own bars; columns parted by hairlines, not boxes; the clay straight on the ground.
- **Sound before level.** The first thing in the Mixer is a sound for the whole band, one press each; then, in each channel, its blob and its sound. Volume, pan, mute, solo and lock come after.
- **Heard at once.** Choosing a sound plays it, also from a stopped song. Opening the Mixer plays nothing.
- **Simple first.** An instrument's page opens on ready-made sounds and the Character pad. "Shape It Yourself" is one press further, closed until asked for, in five sections: Wave, Tone, Shape, Movement, Space.
- **Words before numbers.** The pad's edges say what lies each way, and only where a test finds it true. A sound between two is named after them ("Felt + Glass"), one changed by hand keeps its name ("Felt, Edited").
- **The picture is a control.** What can be dragged also has a slider that does the same, for keyboards and VoiceOver.
- **The clay is the sound.** One ball of hand-shaped clay per instrument, made of the same stuff as the characters: matte, with a fine grain, shallow thumb dents and one soft light. No reflections, painted highlights, bubbles or glows. Each control shows on it: sharp waves grow spikes, lows make it heavy, thickness folds it, width stretches it. Its surface and the rings around it are the instrument's own live wave. At rest it only breathes, and with Reduce Motion it is still.
- **As heavy as the device can bear.** Three versions (`WaxQuality`): the chip decides the best one; heat, Low Power Mode, a song being written or slow frames bring it down.
- **Set by hand is marked.** A dot beside a control says the pad no longer moves it; pressing the dot gives it back.
- **Ready-made sounds are rounded rectangles,** never capsules: they are buttons, not tags.
- **Nothing already mixed changes.** Ready-made sounds leave Warmth, Grit, Echo and Reverb alone.
- **One invitation.** After the tutorial its song points at the Mixer once, with a new sound for the whole band; opening the Mixer or closing the bubble ends it.

## Content and copy

- **Short labels, no explanations under headings.** "Sound", not "Sound — a bed of sound under the music while it plays." Explanations go in `.help()` tooltips, `accessibilityHint`, and EmptyState body text.
- **Title Case for commands and buttons** (Generate New Take, Save Song, Turn Off). Sentence case for everything else.
- **Verbs first, two or three words.** Generate, Extend, Rewrite, Create Empty, Export…
- **Address the user as "you" only in empty states and errors.** The app never says "I". One exception: in Talk, the producer and the instruments of the band speak for themselves ("I don’t come in until 0:14"). Buttons, errors and everything outside Talk stay as they are.
- **The band says only what the notes show.** Lines in Talk are written by the app from measured facts; the on-device model only sorts messages. At most two instruments speak in one answer (a Band Meeting has up to five remarks), and the band leaves at most one unasked note for each take. An instrument’s bubble always shows its shape and name, not only its colour.
- **Liner-note line.** `STYLE · KEY · BPM · LENGTH · TAKE`, uppercase mono, separated by a middle dot with spaces: `LO-FI · D MINOR · 82 BPM · 1:15 · TAKE 8`. Compact form: `D MIN · 82 BPM`.
- **Song names.** Mood plus number: "Rainy study · 3". Keep the middle dot.
- **Status is quiet when things work.** There is no "Generator ready" indicator. Show text only for Starting…, Offline or Failed.
- **No emoji. No exclamation marks.** Errors say what happened and what still works: "Generator offline. Notes stay editable."
- **No text inside images.** All strings are localised. Leave room for 40% longer labels (German, Portuguese).

## Colour

There are four themes: `light`, `dark`, `light-hc` and `dark-hc` (Increase Contrast). Every colour token has a value in all four.

**Chrome neutrals** are cool with a faint violet cast. There is no cream and no beige.
- Use `canvas` for the window and `sidebar` as the sidebar fallback (use the system sidebar material in code). Use `surface` for the inspector, sheets and object cards, and `surface-sunk` for wells.
- Text: `ink` for primary, `ink-2` for secondary and `ink-3` for tertiary. Each is at least 4.5:1 on `canvas`, `surface` and `sidebar` in light and dark, and at least 7:1 in the HC themes.
- Separators are `hairline`. Outlines of unfilled controls are `control-stroke`. In the HC themes both rise to 3:1, so panes are told apart by lines, not shade.

**The stage** (`stage` for Lo-Fi, `stage-bossa` for Bossa Nova) stays dark in **every** appearance. That way the track colours are tuned once and the music always looks the same. On the stage, text is `stage-ink` / `stage-ink-2` and lines are `stage-line` / `stage-line-strong`. The transport is the stage darkened one more step.

**Style themes.** Apply `.lofi` or `.bossa` to a container. In SwiftUI this is an environment value (`\.saudadeStyle`) that resolves these aliases:

| Alias | Lo-Fi | Bossa Nova | Use |
| --- | --- | --- | --- |
| band | `lofi-band` | `bossa-band` | StyleBand ground, Radio hero |
| band ink 2 | `lofi-band-ink-2` | `bossa-band-ink-2` | meta line on the band |
| accent | `lofi-accent` | `bossa-accent` | primary buttons, selected tiles, sliders, links, `.tint` |
| on accent | `on-lofi-accent` | `on-bossa-accent` | text on accent |
| glow | `lofi-glow` | `bossa-glow` | play disc, playhead halo, selection edges, band primary |
| wash | `lofi-wash` | `bossa-wash` | selected rows, loop range in chrome |

In light mode the Bossa band is sun yellow, so a glow capsule on it switches to `bossa-accent`. In dark mode a lighter accent always takes dark text (`on-…-accent`), never white.

**Track colours mean instruments everywhere:** Piano, Guitar, Bass, Drums, and the three optional tracks Keys & Pads, Lead and Vibes.
- `track-<name>` is the note colour on the stage. Every one is at least 3:1 on both stages.
- `track-<name>-ink` is the same instrument as text or icon in chrome. Each is at least 4.5:1 on `canvas` and `surface`.
- **Colour is never the only cue.** Every instrument also has a shape (piano ■ square, guitar ▲ triangle, bass ● circle, drums ◆ diamond, keys ▬ bar, lead ▶ chevron, vibes ○ ring) and its own glyph from the icon set. The shape appears beside the name in every track tag, legend and menu.
- Hues are spaced so that blue/gold, pink/green and orange/cyan pairs differ in lightness as well as hue.

**Status:**
- `status-ready` comes with a check, `status-caution` with a triangle and `status-failure` with an octagon. Each always carries words as well.
- `status-live` is used only for Radio's On Air dot.
- Ready and failure differ in lightness in every theme.

**Focus:**
- `focus` is a 3 pt solid ring, 2 pt outside the control, at least 3:1 on `canvas`, `surface` and `sidebar`.
- On the stage and on the dark bands use `focus-stage`.
- On Mac, prefer the system focus ring where a system control draws one. These tokens are for custom views (lanes, tiles, cards, knobs).

## Type

Two families, plus mono for numbers:

- **Display: Fraunces** (SIL OFL, free to bundle; ship the variable `Fraunces[SOFT,WONK,opsz,wght].ttf`, about 350 KB). Use it at `opsz` 24–72 with `SOFT` 50 so the serifs feel warm and inked, like a sleeve. Use it only for song titles, screen titles, mood names, sheet and inspector headings, and empty-state headlines. Never use it for controls or body text.
- **Text: SF Pro** (system) for everything else, through system text styles.
- **Numerals: SF Mono** (system), `.monospacedDigit()`, for time, BPM, key, values, the seed and the `meta` line.

| Style | Mac pt | iOS | Dynamic Type |
| --- | --- | --- | --- |
| `display-xl` | 44/46 Fraunces 700 | 30 on iPhone | `.custom("Fraunces", size:, relativeTo: .largeTitle)` |
| `display-l` | 32/36 Fraunces 700 | 30 | relativeTo `.largeTitle` |
| `display-m` | 22/26 Fraunces 600 | 22 | relativeTo `.title2` |
| `display-s` | 17/22 Fraunces 600 | 17 | relativeTo `.headline` |
| `headline` | 13/16 SF 600 | 17 `.headline` | system |
| `body` | 13/18 SF 400 | 17 `.body` | system |
| `label` | 12/16 SF 500 | 15 `.subheadline` | system |
| `caption` | 11/14 SF 500 | 13 `.footnote` | system |
| `timecode` | 24/28 SF Mono 500 | 28 | relativeTo `.title2` |
| `meta` | 12/16 SF Mono 500, +0.06em, caps | 13 | relativeTo `.caption` |
| `readout` | 13/16 SF Mono 500 | 17 | relativeTo `.body` |
| `ruler` | 10/12 SF Mono 500 | 11 | fixed; hidden at accessibility sizes |

At accessibility sizes on iOS:
- The band title wraps to two lines.
- Track headers move the instrument name under the track name.
- The ruler hides and the transport shows the time only.
- Lanes keep their height. The music doesn't scale; its labels do.

## Space, size and layout

- **Spacing steps:** `space-2`, `-4`, `-8`, `-12`, `-16`, `-20`, `-24`, `-28`, `-48`.
  - Mac and iPad content insets are `space-28`.
  - Inspector padding is `space-16`, with `space-20` between sections.
  - iPhone margins are `space-16`.
- **Window:** minimum 1000 × 640. Sidebar `size-sidebar` 216, inspector `size-inspector` 272 (iPad 300 / 320).
- **Project screen, top to bottom:**
  1. StyleBand (`size-band` 196, collapses to 56 when scrolled or when the window is under 720 pt tall)
  2. Ruler (`size-ruler` 24)
  3. Track rows (`size-lane-min` 88 and up, sharing the remaining height)
  4. Transport (`size-transport` 60)
- **Radio:** the StyleBand at hero size, with sleeve 240 and `display-l`. Under it, the four lanes scroll past a fixed playhead at 40% of the width. The transport and Save / Next / Turn Off sit below.
- **Library:** a `display-l` title, then a grid of ProjectCards (adaptive, 180–240).
- **Touch targets:** at least `size-hit` 44 on iPad and iPhone. Mac controls are `size-control` 28.
- **Asymmetry is fine.** Left-align titles, put numbers on the right, and let the stage run to the edges. Don't centre forms.

## Radii, lines, elevation and materials

- **Radii:**
  - `radius-sleeve` 4: art is nearly square, like a record sleeve.
  - `radius-control` 6 for Mac controls.
  - `radius-tile` 10 for tiles and the SectionBar.
  - `radius-card` 14 for object cards.
  - `radius-capsule` only for band actions and the play disc. Never use it for chips, tags or statuses.
  - Notes use `radius-note`.
- **Lines:**
  - `stroke-hairline` 1 px for separators.
  - `stroke-playhead` 2 for the playhead and selection edges.
  - `stroke-focus` 3 for focus.
  - `stroke-icon` 1.75 for glyphs.
- **Elevation:**
  - Almost nothing is raised.
  - `shadow-sleeve` lifts cover art off the band.
  - `shadow-raised` appears only on hover of cards, on the SectionBar and on toasts.
  - In the HC themes both become 1–1.5 pt borders.
- **Materials:** use the system glass (`.glassEffect()` on macOS / iOS 26, otherwise `.bar` / `.regularMaterial`) for:
  - toolbars over the band
  - the SectionBar
  - the iPhone floating transport
  - sheets

  Nothing else is translucent.

## Motion

- **Durations:**
  - `dur-tap` 100: press
  - `dur-quick` 160: hover, menus, selection
  - `dur-move` 240: band collapse, inspector swap
  - `dur-theme` 420: style cross-fade
  - `dur-note-release` 180: note glow fade
  - `dur-write-pulse` 1200: write head
- **Easing:** `ease-standard` (SwiftUI `.snappy`) for moves, `ease-out` for things appearing, and `ease-linear` only for time (the playhead and Radio scroll).
- **What moves:** the playhead, note glow as notes play, the write head while generating, the band collapse, the style cross-fade, and press feedback.
- **What never moves:** the layout when a song plays, numbers changing width, the sleeve art (no spinning record), the chrome, and anything decorative.
- **Reduce Motion:**
  - The style switch and band collapse become instant swaps.
  - Note glow becomes a static tint (Subtle), with no sparks.
  - Radio lanes page every 4 bars instead of scrolling.
  - The write head stops pulsing.

## Haptics (iOS)

- `.selection`: segmented changes, sound tiles, slider passing its default tick, snapping in the piano roll.
- `.impact(.light)`: play/pause, mute, solo, lock.
- `.impact(.medium)`: a section selected by long press.
- `.notification(.success)` when a generation finishes, `.warning` when going offline, `.error` when generation fails.
- Nothing on scroll or while the playhead runs.

## Iconography

- **System controls:** SF Symbols at Regular weight, matching the text size. One weight per screen, no filled/outline mix.
- **Saudade's own 21 glyphs:** moods ×5, background sounds ×8, budget ×3, instruments ×4, Radio ×1.
  - Drawn on a 24 × 24 grid, `stroke-icon` 1.75, round caps and joins.
  - Each has a `line` layer (hierarchical primary) and an `accent` layer (secondary), and is exported as custom SF Symbols so they take the text weight and size.
- **Noise colours are waveforms:**
  - white: fast and jagged
  - grey: medium
  - brown: slow and deep

  The final 21 SVGs are in the Icons asset group. The SoundTile previews sketch the same waveforms.
- **No icon sits in a tinted square.** Glyphs stand alone. Only SoundTile draws a tile, and the tile is the control, not decoration.
- **App icon:** keep the disc with four note bars. A dark record with faint grooves sits on `lofi-band`. Its label is a `lofi-glow` ring around a dark centre, and the four bars stand inside in the stage track colours, the way notes glow on the stage. Layered SVGs for Icon Composer are in the AppIcon asset group.
- **Artwork:** sleeves, mood and style scenes, and empty states are square record-sleeve prints in a few inks each. The clay pictures were made with Nano Banana (Google Gemini).

## Accessibility

- **Contrast:**
  - Text is at least 4.5:1 and large text at least 3:1.
  - In the HC themes, text is at least 7:1.
  - UI shapes are at least 3:1, including track notes on both stages, focus rings and control outlines.
  - Each token's note names the grounds it was checked on.
- **Keyboard:** every control is reachable by keyboard on Mac and iPad. Custom views draw the `focus` / `focus-stage` ring.
- **Lanes are accessibility elements.** Each one reads as name, note count and selection, with an adjustable action for the playhead.
- **Mute, solo and lock** are toggles with state, not colours.
- **Increase Contrast** switches to the `-hc` themes, swaps shadows for borders, and draws note bars with a 1 pt `stage-ink` outline at 30%.

## Using this system

- Load `tokens.css` and `components/bundle.css`. Put `.lofi` or `.bossa` on the root of any style-themed view.
- Each component's README gives its sizes, tokens, states and the SwiftUI control it maps to. Its preview shows the states.
- The Handoff asset group holds `saudade-tokens.json`, the same tokens in the app's existing `tokens.json` shape (name → light/dark/HC hex, alpha and role) for import into the asset catalog and `Tokens.swift`.
- In the app, the Swift API for all of this is in `app/Sources/LofiBossa/DesignSystem`; `code.md` lists what to use.
