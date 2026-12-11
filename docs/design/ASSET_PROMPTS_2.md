# Asset prompts, round 2 (for Claude Design)

Context for every prompt: Saudade is a calm SwiftUI music app for Mac, iPad and iPhone that
writes lo-fi and bossa nova on the device. Lo-Fi is night (deep indigo and violet, warm amber
light); Bossa nova is day (cream, sun yellow, sea green). The clay characters are soft 3D clay
figures in pastel violet, peach and sage with big headphones. Display type is Fraunces. **No text
inside pictures** unless the prompt says so. Deliver transparent PNG (or SVG where it can be
vector) unless it says otherwise.

---

## 1. The logo, with its subtitle

A logo for **Saudade**, with the subtitle **"Lo-fi · Bossa nova"** (the home screen's tagline,
"Lo-fi and bossa nova, written on your device.", is set separately in the app).

- **The mark:** a vinyl record that is also a small night-and-day scene. A dark disc with soft
  grooves; the label is a glowing ring (violet at night, sun yellow by day) around a centre with
  four short rounded bars of different heights (the four instruments: blue, amber, pink, green).
  This is what the app draws today in code (`RecordDisc`); please make it feel handmade: a
  little warmth, a soft highlight, a slight tilt, maybe a tiny moon and a tiny sun peeking from
  behind the disc.
- **The wordmark:** "Saudade" in a warm, rounded serif close to Fraunces, medium-bold, with
  the **a**s and the **d** a little playful. Gradient from violet (#5B3FD1) to sea green
  (#0B6F6D), left to right. Subtitle under it in a small clean sans, spaced out, in a quiet
  ink colour.
- **Deliver:** (a) stacked (mark above wordmark above subtitle), (b) horizontal (mark left, wordmark
  and subtitle right) for the 216 pt sidebar, (c) mark alone, (d) wordmark alone. Each on
  light and dark backgrounds, plus a one-colour version. SVG and PNG at 2x and 3x.
  Show them on a Mac sidebar (216 pt wide) and on the home screen header, centred.

## 2. Album covers (song pictures) that I can recolour in code

Today a song with no picture shows a flat band colour with the record on it. I want a set of
**illustrated covers** that the app picks per song and **recolours by rotating the hue**
(SwiftUI `hueRotation`), so the same drawing becomes violet for one song and green or amber
for another.

- **Draw every cover in one base hue only**: tints and shades of **violet (#7A5CFF)**, plus
  neutral warm white and soft grey for highlights. No skin tones, no other hue families, so
  that a hue rotation never makes something look wrong (a green face). Characters, if any, are
  faceless clay shapes in the same hue.
- **Subjects (12):** a cat asleep on books under a desk lamp; a rainy window with a plant; a
  guitar on a balcony rail; a coffee cup and steam; a moon over a quiet city; a bicycle by the
  sea; a record player on a shelf; a paper boat on a pond; a sunset over hills; a cassette tape
  and headphones; a kettle and two cups; a train window at night.
- **Style:** soft clay / paper-cut layers, gentle grain, rounded shapes, one light source, a
  strong simple silhouette that still reads at 30 pt (the sidebar thumbnail) and at 240 pt.
- **Deliver:** square 1024 × 1024 PNG, full-bleed (the app rounds the corners), plus a wide
  2400 × 1000 cover version of each with the left third quiet. Show each also rotated by +60°,
  +120°, +180° and +240° of hue so I can check it holds up.
- Also 4 **abstract** covers (soft gradients with grain and a vinyl ring) in the same base hue
  for songs that should look plain.

## 3. Tutorial pieces

The tutorial's bubbles are now violet (Lo-Fi) or sea-green (Bossa) gradients with a lit edge. I
want a little more life:

- **The pointing hand:** a friendly clay-style hand with the index finger out, two poses (hovering,
  pressed), and a soft round tap ripple (a ring, 3 frames). Transparent PNG, 256 px, white-ish
  clay with a faint violet shade so it shows on dark indigo and on light canvas.
- **Sparkles:** 3 four-point star sprites and 2 small music-note sprites in soft white and
  pale violet, 64 px, for floating around a bubble.
- **Confetti:** a burst of small rounded paper pieces in violet, peach, sage, pale yellow, 8
  frames or one sprite sheet (for the "You're all set" step).
- **Character poses for the steps** (same clay character as `character-dj`, green-screen GIF
  like the others, 640 × 360, 30 frames at 10 fps, loopable): *waving hello* (welcome), *pointing
  to the right* (a step that points at something), *thumbs up with a smile* (done). The character
  must be easy to key out from the green.
- **Bubble ornaments:** a small tail/arrow design and a corner flourish that I can place on the
  callout. Vector.

## 4. Sidebar and folders (for the next round)

When songs can be put in folders: a folder icon in three states (closed, open, selected), a
"song" row thumbnail frame, and a small "now playing" waveform badge. Line icons, 2 pt stroke,
matching the Saudade glyphs, 16 and 20 pt.

---

How I will use them: the covers go in the asset catalog as images; the app applies
`hueRotation` from the song's seed (or the style's colour), so please keep the base hue
**#7A5CFF** exactly and tell me the exact hue angle of each of the four rotations you show.
