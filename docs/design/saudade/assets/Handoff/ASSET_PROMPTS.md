# Saudade: asset plan and image prompts

**Direction: Sleeve.** Every song is introduced by a sleeve: square art beside its title, on a
band in the style's colour. The music plays below on a dark stage. The art's job is to be a
good record sleeve: bold, graphic and square, with a few inks and no words.

Paste **the style guide (§2)** into the image AI first, then each image's prompt (§4). Each
prompt also repeats the essentials, so it works on its own.

## 1. Plan

### What we make

| Group | Images | Made with | Used in |
|---|---|---|---|
| A. App icon | 3 (light, dark, tinted) | **SVG layers, done** (Icon Composer) | Home screen, Dock |
| B. Mood scenes | 5 | Image AI | Song sleeves, Radio sleeve, mood cards, lock-screen and Control Center artwork |
| C. Style scenes | 2 (Lo-Fi, Bossa Nova) | Image AI | New Project style cards, Radio before a mood is set, sleeve fallback |
| D. App background | **0 (dropped)** | | |
| E. Empty and waiting states | 6 | Image AI | Library, search, Recently Deleted, Radio tuning in, Radio catching up, generator offline |
| F. Icon set | 21 glyphs | **SVG, done** | Mood rows, sound tiles, budget rows, track tags, Radio |

**Total: 13 images to generate**, plus 3 app-icon layers and 21 icons already drawn. Budget
about 8 MB in the app.

### What changed from the old plan, and why

- **Square, not 3:2.** Scenes are now sleeves. They appear at 1:1 (band 132 pt, Radio
  240 pt, lock screen) and are cropped to 5:3 on mood cards. Text never sits on the art (the
  title is beside the sleeve), so the "calm, dark lower-left third" rule is gone. Instead,
  the subject stays in the centre so both crops work.
- **Sleeve print, not soft vector.** The old look (soft gradients, cosy objects, peach and
  cream) is what read as "AI assistant". The new look is closer to a printed record sleeve:
  big flat shapes, four or five inks per image, one bold disc (sun, moon, lamp, label) per
  image, and a fine print grain.
- **New palette.** The cream, brand orange and warm browns are gone. Lo-Fi is indigo night with
  lavender glow and one warm lamp-gold. Bossa Nova is sun yellow, deep sea, teal and sand.
  The instrument colours are the new stage colours.
- **App icon drawn, not generated.** iOS and macOS 26 build icons from layers in Icon
  Composer. Generated PNGs can't be layered, and an image AI won't keep four bars the same
  width. The SVG layers are in `AppIcon/`.
- **Background texture dropped.** The app now uses plain system backgrounds, with the
  personality on the band and the stage. A paper texture behind the library would bring back
  the cream look.
- **Empty track image dropped.** An empty lane is drawn in code on the stage (bar lines plus
  three dashed note outlines), so it stays sharp at any width and follows the theme.
- **Empty states are small sleeves, not cut-outs.** Each is a square, opaque illustration shown
  at 120–160 pt with the sleeve's 4 pt corners and shadow. That way it works on light and dark
  backgrounds without transparency problems, and every empty screen still looks like part of
  a record collection.

### Getting usable files

- **B, C, E: image AI**, PNG at the sizes in §3.
- **A and F are done** as SVG. Icons have two groups, `line` and `accent`. To make custom SF
  Symbols, import each SVG into the SF Symbols app's template, put `line` in the Regular
  weight as the primary (hierarchical) layer and `accent` as the secondary layer, then
  interpolate the other weights. The app tints `line` with `ink-2` (or `stage-ink-2` on the
  stage) and `accent` with the style accent; when a control is selected, both take the
  style accent.

### Licensing and disclosure

- Use an image AI whose terms let you use the output in an app you submit and share.
- The Swift Student Challenge asks you to disclose AI use. Credit the generated images and
  name the tool in the README and the submission form. The icons and app icon were drawn as
  SVG code with Claude; say so too.
- Don't ask for images "in the style of" a named artist, label or studio.

### Once the files arrive

1. Add them to `Assets.xcassets` under the names in §4. Scenes and empty states have one
   version for both appearances.
2. Mood and style scenes replace `StyleArt` on sleeves, the Radio, the New Project style
   cards and the lock screen. The code-drawn disc stays as the fallback.
3. Import the icons as custom symbols. They replace `Ambience.symbol`, `ScenePreset.symbol`,
   `RadioBudget.symbol` and `TrackID.symbol`, and drums finally gets an icon.
4. Empty states go into `ContentUnavailableView` for the library, search, Recently Deleted,
   the Radio's tuning-in and catching-up states, and generator offline.
5. Check each one at 120 pt and at 1:1 and 5:3 crops, in light and dark, with Increase
   Contrast on.

## 2. Style guide (paste this first)

```
You are making artwork for "Saudade", a music app that writes lo-fi and bossa nova songs.
Each image is a RECORD SLEEVE: square, bold, graphic, made to be recognised at thumbnail
size. Every image you make for it must follow this guide.

Look: a printed record sleeve. Large flat shapes of solid colour, cut cleanly, with very few
details. Four or five inks per image at most. Depth comes from layering flat shapes (near,
middle, far), not from shading. A sky may use three or four flat stepped bands instead of a
smooth gradient. A fine, even print grain over everything (like ink on uncoated paper),
very subtle. Edges are crisp, with no outlines. No photorealism, no 3D, no glossy highlights,
no lens flares, no glow blur, no bokeh, no cute or cartoon style, no clutter of cosy objects.

Composition: one big simple idea per image. There is always one strong DISC in the picture
(a sun, a moon, a lamp's glow, a record) as the focal point: it echoes the app's record. Keep
the main subject inside the centre of the square; the image is also cropped to a wide 5:3
strip through the middle, so the top and bottom 20% should hold only sky, sea, floor or
wall. Calm, generous negative space.

Two styles, two palettes. Use only these inks:
- Lo-Fi (night, rain, hazy, quiet): night indigo #2A1F55, deep night #18142C, near-black
  violet #0C0A16, violet #5B3FD1, lavender glow #C8B6FF, and ONE warm light: lamp gold
  #F5C75C (or ember orange #FF9F6B for fire).
- Bossa Nova (sun, sea, bright, airy): sun yellow #F5C754, deep sea #0C272B, evening sea
  #123F44, teal #0B6F6D, aqua #5CCBC4, sand #F3E6C4, and gold #FFD36B for sparkle.
Instrument colours, only for the small "note bar" motif (short rounded capsules like notes in
a piano roll): piano #7C9EF0, guitar #F5C75C, bass #F29AD0, drums #3FD1A6. They are made to
glow on dark grounds.

Recurring motifs (at most one or two per image): the big disc; concentric record grooves as
fine rings; rain as thin straight diagonal lines; flat layered waves; four short note bars in
the instrument colours.

Rules:
- No text, letters, numbers, logos, signs, watermarks or signatures anywhere, not even on
  books, screens, record labels or street signs.
- No faces. A tiny figure seen from far behind is fine only where a prompt asks for it.
- Nothing important within 6% of any edge.
- All images must look like one series of sleeves from the same label: same grain, same
  shape language, same amount of detail.
```

## 3. Sizes and file names

| Group | Size | Format | Notes |
|---|---|---|---|
| A. App icon | 1024 × 1024 | SVG layers → Icon Composer | Done: `AppIcon-light.svg`, `-dark.svg`, `-tinted.svg`, groups `background`, `disc`, `label`, `bars` |
| B, C. Scenes | 2048 × 2048 (1:1) | PNG or high-quality JPEG, opaque | Shown 1:1 and cropped 5:3 through the middle; subject in the centre 60% |
| E. Empty states | 1200 × 1200 (1:1) | PNG, opaque | Shown at 120–160 pt with 4 pt corners; keep the drawing simpler than the scenes |
| F. Icons | 24 × 24 SVG | Done: `line` + `accent` groups | See §4 F for the recipe |

## 4. Prompts, one per image

### A. App icon (done, no prompt)

A dark record on the Lo-Fi indigo. The label is a lavender glowing ring around a dark centre,
and the four note bars stand in it in the instrument colours, the same way notes glow on the
stage. Light: indigo #2A1F55 background, deep-night disc. Dark: near-black background, indigo
disc. Tinted: greys only. In Icon Composer, put each SVG group on its own layer (`bars` on
top), add Liquid Glass to the `label` and `bars` layers only, and leave the background flat.

### B. Mood scenes

**`mood-rainy-study.png`**
```
Saudade record sleeve "Rainy study", 2048x2048 square, Lo-Fi palette, flat screen-print
style with fine grain. A tall window seen from inside at night fills the centre: four panes,
the glass night indigo #2A1F55 with thin straight diagonal rain lines in lavender #C8B6FF.
Outside, far away, a few flat dark rooftops in deep night #18142C. On the sill below the
window, a desk lamp drawn as simple flat shapes, its round glow a large soft-edged disc of
lamp gold #F5C75C that lights a closed notebook. On the notebook's cover, four short rounded
note bars in #7C9EF0, #F5C75C, #F29AD0, #3FD1A6. The room around the window is near-black
violet #0C0A16. Quiet, still, a little melancholy. Top and bottom 20% are only wall and desk.
No text, no people.
```

**`mood-morning-coffee.png`**
```
Saudade record sleeve "Morning coffee", 2048x2048 square, Bossa Nova palette, flat
screen-print style with fine grain. A large round sun #F5C754 low in a sand #F3E6C4 sky,
seen through an open window frame of teal #0B6F6D. In front of the sun, centred, a simple
coffee cup and saucer in deep sea #0C272B as a flat silhouette; a single line of steam rises
and curls into the shape of an eighth note, in sand. Beyond the window, a thin flat strip of
aqua #5CCBC4 sea and one palm frond in evening sea #123F44 leaning in from the right. Fresh,
bright, easy. Top and bottom 20% hold only sky and table. No text, no people.
```

**`mood-beach-sunset.png`**
```
Saudade record sleeve "Beach sunset", 2048x2048 square, Bossa Nova palette, flat
screen-print style with fine grain. A huge sun disc #F5C754 half sunk into the horizon,
centred, cut by four horizontal bands of sea that thicken towards the bottom. The sea is
three flat layered waves in aqua #5CCBC4, teal #0B6F6D and deep sea #0C272B. Sky in three
flat stepped bands of sand #F3E6C4, gold #FFD36B and sun yellow. On the near shore, small, a
nylon-string guitar leaning against a beach chair as one flat silhouette in deep sea.
Unhurried, open, warm. No text, no people.
```

**`mood-late-night-drive.png`**
```
Saudade record sleeve "Late night drive", 2048x2048 square, Lo-Fi palette, flat
screen-print style with fine grain. A straight road runs from the bottom centre to a single
vanishing point on a low horizon, flanked by flat dark hills in deep night #18142C. Above the
vanishing point, a large thin crescent moon in lavender #C8B6FF in a night indigo #2A1F55
sky with a few tiny stars. A small car seen from behind on the road, just a silhouette with
two tail lights in ember #FF9F6B. A faint violet #5B3FD1 haze band at the horizon, and far
city lights as a short row of lamp-gold #F5C75C dots. Steady, calm, moody. No text, no
readable signs, no people.
```

**`mood-cozy-fireplace.png`**
```
Saudade record sleeve "Cozy fireplace", 2048x2048 square, Lo-Fi palette warmed by fire, flat
screen-print style with fine grain. A rounded hearth arch centred in a near-black violet
#0C0A16 wall; inside it a low fire built from three or four flat flame shapes in ember
#FF9F6B and lamp gold #F5C75C, its light a large soft disc of warm glow on the floor. Beside
the hearth, a record player as simple flat shapes, a record on it with fine concentric
grooves. A small window high on the left shows snow as tiny lavender #C8B6FF dots against
night indigo #2A1F55. Very slow, close, warm. No text, no people, no animals.
```

### C. Style scenes

**`style-lofi.png`**
```
Saudade record sleeve "Lo-Fi", 2048x2048 square, flat screen-print style with fine grain.
Pure graphic, nearly abstract: a large lavender #C8B6FF moon disc in the upper centre of a
night indigo #2A1F55 field, crossed by thin straight diagonal rain lines in violet #5B3FD1.
Below it, a flat skyline of plain rectangles in deep night #18142C with three small lit
windows in lamp gold #F5C75C. Across the lower middle, four short rounded vertical note bars
in #7C9EF0, #F5C75C, #F29AD0, #3FD1A6, standing on the skyline like a tiny equaliser.
Hazy, quiet, nocturnal. No text.
```

**`style-bossa.png`**
```
Saudade record sleeve "Bossa Nova", 2048x2048 square, flat screen-print style with fine
grain. Pure graphic, nearly abstract: a large sun disc #F5C754 in the upper centre of a sand
#F3E6C4 sky, below it three flat rolling waves in aqua #5CCBC4, teal #0B6F6D and deep sea
#0C272B, and one smooth rounded hill shape on the horizon in evening sea #123F44 (a hint of a
coastal city's hills, not a real landmark). Four short rounded vertical note bars in
#7C9EF0, #F5C75C, #F29AD0, #3FD1A6 float on the middle wave. Sunny, airy, syncopated.
No text.
```

### D. App background (dropped)

There's no texture. The library and Radio use the system window background (`canvas`), and
the personality lives on the band and the stage.

### E. Empty and waiting states

All are 1200 × 1200, opaque, square small sleeves, simpler than the scenes (three or four
shapes), shown at 120–160 pt above a headline and one sentence.

**`empty-library.png`** (no projects yet)
```
Small Saudade record sleeve, 1200x1200 square, flat screen-print style with fine grain,
Lo-Fi palette, very simple. A single record seen from the front, half slid out of a plain
square sleeve: the sleeve night indigo #2A1F55, the record deep night #18142C with fine
concentric grooves and a lavender #C8B6FF label with no markings. Above the record, four short
rounded note bars in #7C9EF0, #F5C75C, #F29AD0, #3FD1A6 rise like a promise of music. Ground:
near-black violet #0C0A16. Inviting, calm. No text.
```

**`empty-search.png`** (no results)
```
Small Saudade record sleeve, 1200x1200 square, flat screen-print style with fine grain,
Lo-Fi palette, very simple. A row of three record spines leaning on each other on a shelf,
with one empty gap among them where a record is missing; a single lavender #C8B6FF note bar
lies flat in the gap. Colours: night indigo #2A1F55 ground, spines in violet #5B3FD1 and
deep night #18142C. Friendly, not sad. No text, no letters on spines.
```

**`empty-trash.png`** (Recently Deleted is empty)
```
Small Saudade record sleeve, 1200x1200 square, flat screen-print style with fine grain,
Bossa Nova palette, very simple. An empty open record crate seen from the front at a slight
angle, flat shapes in teal #0B6F6D and deep sea #0C272B, on a sand #F3E6C4 ground, with one
small gold #FFD36B four-point sparkle above it. Clean, tidy, light. No text.
```

**`radio-tuning-in.png`** (Radio is writing its first bars)
```
Small Saudade record sleeve, 1200x1200 square, flat screen-print style with fine grain,
Lo-Fi palette, very simple. A compact vintage tabletop radio as a flat silhouette in deep
night #18142C on a night indigo #2A1F55 ground, its round dial glowing lavender #C8B6FF. From
the antenna, three thin concentric arcs of radio waves. Between the arcs, four short rounded
note bars in #7C9EF0, #F5C75C, #F29AD0, #3FD1A6, the last one drawn only halfway, as if being
written right now. Hopeful, quiet. No text, no numbers on the dial.
```

**`radio-catching-up.png`** (replaying while the next bars are written)
```
Small Saudade record sleeve, 1200x1200 square, flat screen-print style with fine grain,
Bossa Nova palette, very simple. A record seen from above in deep sea #0C272B with fine
concentric grooves and a sun-yellow #F5C754 label, centred on a teal #0B6F6D ground. Around it,
a thin circular arrow in sand #F3E6C4 suggesting a short loop, with two small note bars
(#7C9EF0 and #3FD1A6) riding on the arrow. Calm and reassuring, not an error. No text.
```

**`generator-offline.png`** (the model can't run right now)
```
Small Saudade record sleeve, 1200x1200 square, flat screen-print style with fine grain,
Lo-Fi palette, very simple. A small upright piano with its lid closed, a flat silhouette in
deep night #18142C on a night indigo #2A1F55 ground. Above it, a thin lavender #C8B6FF
crescent moon and three small dots rising like a sleeping breath. Gentle, resting, not
alarming. No text, no letters, no "z" shapes.
```

### F. Icon set (done)

The 21 icons are drawn and in `icons/`. If you redraw or add any, use this recipe:

```
Make UI icons for the Saudade music app. Every icon follows the same recipe:
- 24x24 grid, 2 px empty margin on every side (drawing inside 2..22), centred optically.
- "line" group: strokes only, 1.75 px, round caps, round joins, no fills. Matches SF Symbols
  Regular next to 13–17 pt text.
- "accent" group: ONE small solid shape (a sun, a glow, a drop, a note head, a hub, a moon),
  kept separate so the app can colour it with the style accent. Some icons have none.
- Geometric and calm: circles, straight lines, simple arcs; corners rounded by the stroke,
  not by extra radii. Recognisable at 16 px. No text, perspective, shading or hairlines.
- Noises are waveforms: white = fast, even, jagged zigzag; grey = medium rounded wiggles of
  uneven height; brown = one slow, deep roll.
Output: one SVG per icon, viewBox="0 0 24 24", with two <g> groups id="line" and
id="accent".
```

What each icon shows, as drawn:

- **Moods:**
  - `icon-mood-rainy-study`: four-pane window with two rain streaks, desk lamp on a desk line. Accent: the lamp's glow.
  - `icon-mood-morning-coffee`: cup and saucer, a steam wisp, and a second wisp that becomes an eighth note. Accent: the note head.
  - `icon-mood-beach-sunset`: three rays over two wave lines. Accent: the half sun.
  - `icon-mood-late-night-drive`: horizon, road converging to it with a dashed centre line, three stars. Accent: the crescent moon.
  - `icon-mood-cozy-fireplace`: hearth arch on a base line with a flame. Accent: the flame's core.
- **Background sounds:**
  - `icon-sound-none`: speaker with a slash. No accent.
  - `icon-sound-rain`: cloud with two slanted rain lines. Accent: a drop.
  - `icon-sound-forest`: a round tree and a pointed tree on a ground line. Accent: a small bird.
  - `icon-sound-wind`: three flowing lines, two ending in curls. No accent.
  - `icon-sound-ocean`: a cresting curl over two waves. Accent: a sun dot.
  - `icon-sound-white-noise`: fast, even zigzag. No accent.
  - `icon-sound-grey-noise`: medium rounded wiggles of uneven height. No accent.
  - `icon-sound-brown-noise`: one slow, deep roll. Accent: a warm dot in the trough.
- **Budget:**
  - `icon-budget-eco`: leaf with a vein. Accent: a drop at the tip.
  - `icon-budget-balanced`: gauge with ticks, needle straight up. Accent: the hub.
  - `icon-budget-fast`: the same gauge, needle far right, two speed lines. Accent: the hub.
- **Tracks:**
  - `icon-track-piano`: three white keys from above. Accent: the two black keys.
  - `icon-track-guitar`: classical guitar tilted 45°, with a neck and a bridge. Accent: the sound hole.
  - `icon-track-bass`: upright double bass with a scroll, f-holes and a bridge. No accent; the upright shape and f-holes tell it from the guitar.
  - `icon-track-drums`: snare (ellipse over a short cylinder) with lugs, crossed sticks. Accent: the stick tips.
- **Radio:**
  - `icon-radio`: radio body with a grille, a dial window, an antenna and two wave arcs. Accent: the dial needle.

In track tags the instrument icon sits next to the instrument's shape cue (square, triangle,
circle, diamond), so colour is never the only cue.

## 5. Checklist before handing the files back

- [ ] No text, letters or numbers anywhere: check book covers, record labels, dials, signs.
- [ ] Each image uses only the inks in §2, four or five at most.
- [ ] Each scene has one clear disc, and its subject survives a centred 5:3 crop.
- [ ] The five moods and two styles look like one series of sleeves; the six empty states
      look like smaller, simpler sleeves from the same series.
- [ ] Every image still reads at 120 pt (squint test).
- [ ] Note which tool made them, for the credits and the submission form.
