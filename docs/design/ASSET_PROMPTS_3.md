# Asset prompts, round 3: clay covers (for an image-generation AI)

Replaces the code-drawn covers with rendered clay scenes in the style of the library's DJ
character. 19 images in total:

| Set | Images | Replaces in code | Where it shows |
| --- | --- | --- | --- |
| A. Style sleeves | 2 (Lo-Fi, Bossa nova) | `SleeveArt` (the record on the band colour) | Song band when the song has no picture, New Project style cards, Radio before a mood is set |
| B. Mood covers | 5 moods × 3 takes = 15 | `MoodArt` (the Canvas scenes) | Radio sleeve, lock screen / Control Center, mood cards, Start a song tiles |
| C. Radio wide covers | 2 (Lo-Fi, Bossa nova) | the flat band colour behind the Radio hero | Behind the Radio's band (`SongCover`) |

The three takes of each mood replace `MoodArt`'s per-song variation: the app picks one with
`song.artVariant % 3`, so a Radio song keeps the same cover every time it is shown.

---

## How to use these prompts

1. **Attach the character as a reference** in every generation: `app/Assets.xcassets/Characters/character-dj.dataset/character-dj.png`
   (first frame), or `docs/design/DJing.gif`. Use the tool's character or style reference
   (Midjourney `--cref` / `--sref`, an image reference in GPT-image or Ideogram, a Flux
   IP-Adapter). The text alone will drift.
2. **Paste the Master brief first, then one image prompt.** Each image prompt is written so it
   also works on its own, but the master brief keeps the 19 images looking like one set.
3. Generate each at **2048 × 2048** (square) or **2400 × 1000** (wide), then export a **1200 px**
   square (sleeves, lock screen) and keep the 2048 master.
4. Add the **Avoid** list as a negative prompt where the tool takes one.
5. Pick the take where the silhouette still reads when shrunk to **56 px** (the Start a song
   tile). That is the hardest size.

---

## Master brief (paste before every prompt)

> Saudade is a calm music app for Mac, iPad and iPhone that writes lo-fi and bossa nova on the
> device. Its world is a small, cosy clay diorama, like a stop-motion set: every object is
> hand-sculpted plasticine or soft polymer clay with rounded edges, faint fingerprints and
> tool marks, a matte surface with a soft sheen, photographed with a real macro lens (shallow
> depth of field, gentle bokeh, soft contact shadows). Nothing is sharp, glossy, metallic or
> photoreal. Everything is chunky and simplified, toy-like and friendly.
>
> **The recurring character** (match the attached reference exactly): a small clay kid with a
> big round head, a short rounded bob of lilac-lavender hair, warm peach skin, two black dot
> eyes and a tiny curved smile, rosy cheeks. Large over-ear headphones with a pastel gradient
> (pink to mint) and a soft glow on the ear cups. A loose periwinkle-lavender sweater with
> peach-coral cuffs. Calm, content, eyes often closed in enjoyment. Never older, never
> realistic, no visible nose or ears beyond the headphones.
>
> **Two moods.** *Lo-Fi is night*: deep indigo and violet room (#1E1740, #2A1F55), lavender
> glow (#C8B6FF), one warm amber lamp (#F5C75C) as the key light, rain or city lights outside.
> *Bossa nova is day*: warm sun yellow (#F5C754, #FFD36B), deep sea teal (#123F44, #0B6F6D),
> cream sand and coral, golden-hour sun as the key light.
>
> **The four instruments** appear as a small recurring detail, four short rounded clay bars or
> objects in these exact colours: periwinkle blue #7C9EF0 (piano), golden yellow #F5C75C
> (guitar), pink #F29AD0 (bass), mint green #3FD1A6 (drums).
>
> **Composition:** a record sleeve. Square, one clear subject, a bold simple silhouette that
> still reads at thumbnail size, the main subject inside the central 60% so the image survives
> a 5:3 centre crop and rounded corners. One warm light source, gentle rim light. Calm, never busy.
> **No text, letters, numbers, logos or watermarks anywhere in the image.**

**Avoid:** text, letters, signage, logos, watermark, photoreal skin, realistic human, glossy
plastic, chrome, hard black outlines, flat vector, anime, harsh contrast, neon, clutter, more
than one character (unless the prompt asks), extra fingers, dark muddy shadows, frames or borders.

---

## A. Style sleeves

### A1. `sleeve-lofi.png`: Lo-Fi (2048 × 2048)
Replaces the Lo-Fi `SleeveArt`. Shown at 132–240 pt on the song band, so it must stand off a
deep indigo band.

> A square clay diorama record sleeve for "Lo-Fi". At night, a small cosy bedroom corner in deep
> indigo and violet. In the centre, a chunky clay turntable on a little desk, its record dark
> with soft grooves and a glowing lavender label ring; on the label, four short rounded bars in
> periwinkle blue, golden yellow, pink and mint green. Behind it a round window with soft rain
> streaks and blurred amber city lights. A small desk lamp to the left casts a warm amber pool of light
> over the record; a tiny potted plant on the right. No character: the record is the hero.
> Macro lens, shallow depth of field, soft clay texture, gentle grain. Background edges fall
> to deep indigo #1E1740 so the sleeve sits on a dark band. No text.

### A2. `sleeve-bossa.png`: Bossa nova (2048 × 2048)
Replaces the Bossa `SleeveArt`. Must work on the sun-yellow band (light mode) and the
evening-sea band (dark mode).

> A square clay diorama record sleeve for "Bossa nova". A sunny balcony by the sea at golden
> hour. In the centre, a chunky clay record player on a small round café table with a striped
> cream-and-coral tablecloth, its record dark with soft grooves and a glowing sun-yellow label
> ring; on the label, four short rounded bars in periwinkle blue, golden yellow, pink and mint
> green. Behind it a deep teal sea (#123F44) with a few clay wave ridges and a low warm sun
> (#FFD36B) whose reflection runs across the water. A small acoustic guitar leans on the
> railing; a potted palm frond peeks in from the right. No character: the record is the hero. Macro lens, soft
> shadows, matte clay, gentle grain. No text.

---

## B. Mood covers (5 moods × 3 takes)

All 15 feature **the character**, small to medium in the frame (a quarter to a third of the
image height), so the scene reads first and the character second. Takes 1–3 of a mood keep
the same place and change the time, the angle and what the character is doing.

### Rainy study (Lo-Fi · 72 BPM · A minor)

#### B1. `mood-rainy-study-1.png`
> Square clay diorama record sleeve, Lo-Fi night palette. The clay kid with lilac hair and
> pink-to-mint headphones sits at a small wooden desk by a big window, chin resting on one hand,
> eyes closed, a mug of tea steaming beside an open notebook. Rain runs down the glass in soft
> clay droplets; outside, blurred amber and violet city lights. A desk lamp gives a warm amber
> pool of light on the notebook. On the notebook's page, four short rounded marks in periwinkle,
> gold, pink and mint. Deep indigo room, lavender rim light on the character. Macro lens,
> shallow depth of field, matte clay with fingerprints. No text.

#### B2. `mood-rainy-study-2.png`
> Square clay diorama record sleeve, Lo-Fi night palette. Seen from outside the window looking
> in: rain-streaked glass in front, softly out of focus, and behind it the clay kid in
> pink-to-mint headphones, curled in a big armchair under a lamp, reading a book with a sleepy
> cat on the armrest. Warm amber light inside, cool indigo-violet night outside, raindrops
> catching the lamp's glow. A shelf behind holds four small book spines in periwinkle, gold,
> pink and mint. Cosy, quiet, a little melancholy. No text.

#### B3. `mood-rainy-study-3.png`
> Square clay diorama record sleeve, Lo-Fi night palette, close-up. A rainy window sill: a
> small clay radio, a potted fern, a steaming mug and a stack of books; the clay kid's head and
> shoulders in pink-to-mint headphones in the lower right, looking out at the rain with a soft
> smile. Big soft raindrops on the glass, blurred violet streetlights beyond. Warm amber lamp
> light from the left, lavender glow from the window. Four tiny glowing dots on the radio in
> periwinkle, gold, pink and mint. No text.

### Morning coffee (Bossa nova · 96 BPM · C major)

#### B4. `mood-morning-coffee-1.png`
> Square clay diorama record sleeve, Bossa nova day palette. A sunny kitchen window in the
> morning: the clay kid in pink-to-mint headphones holds a big coffee cup with both hands,
> eyes closed, enjoying the steam. On the sill, a moka pot, a little plate with a croissant
> and a potted herb. Through the window, a sun-yellow sky and terracotta rooftops with a sliver
> of teal sea. Soft golden light from the right, long gentle shadows. Four small cups on a shelf
> in periwinkle, gold, pink and mint. Warm, bright, unhurried. No text.

#### B5. `mood-morning-coffee-2.png`
> Square clay diorama record sleeve, Bossa nova day palette. A tiny street café terrace
> under a striped coral-and-cream awning: the clay kid in pink-to-mint headphones sits at a
> round table, a cup of coffee with a heart of foam in front of them, an acoustic guitar
> resting against the chair. Morning sun, sun-yellow walls, a teal door, a cobbled clay street.
> Four flower pots on the window ledge in periwinkle, gold, pink and mint. Cheerful and calm.
> No text.

#### B6. `mood-morning-coffee-3.png`
> Square clay diorama record sleeve, Bossa nova day palette, close-up from above. A sunlit
> breakfast table: a large coffee cup with rising steam curls in the centre, a small vinyl
> record beside it, a slice of papaya and a folded napkin. At the top edge the clay kid's
> hands and the pink-to-mint headphone band peek in, reaching for the cup. Warm golden morning
> light, cream tablecloth with a teal stripe. Four sugar cubes tinted periwinkle, gold, pink
> and mint. No text.

### Beach sunset (Bossa nova · 84 BPM · F major)

#### B7. `mood-beach-sunset-1.png`
> Square clay diorama record sleeve, Bossa nova sunset palette. The clay kid in pink-to-mint
> headphones sits on the sand with their back to us, playing a small acoustic guitar, facing a
> big low sun melting into a deep teal sea. Clay waves with soft cream foam, the sun's golden
> path on the water, two clay seagulls. Sky from warm coral to sun yellow. A small beach towel
> with four stripes in periwinkle, gold, pink and mint. Peaceful, wide, warm. No text.

#### B8. `mood-beach-sunset-2.png`
> Square clay diorama record sleeve, Bossa nova sunset palette. Side view: the clay kid in
> pink-to-mint headphones lies in a striped beach chair under a leaning clay palm tree, eyes
> closed, a portable record player on the sand beside them. The sun is low on the horizon over
> a calm teal sea; long golden shadows on cream sand. Four shells on the sand in periwinkle,
> gold, pink and mint. Lazy, golden, content. No text.

#### B9. `mood-beach-sunset-3.png`
> Square clay diorama record sleeve, Bossa nova dusk palette, the moment after sunset. A
> wooden pier stretching into a teal sea; at its end, small in the frame, the clay kid in
> pink-to-mint headphones sits with legs dangling over the water, a little lantern glowing
> warm amber beside them. The sky shifts from coral to soft violet with the first star. Four
> small paper lanterns strung along the pier in periwinkle, gold, pink and mint. Calm, wistful.
> No text.

### Late night drive (Lo-Fi · 82 BPM · D minor)

#### B10. `mood-late-night-drive-1.png`
> Square clay diorama record sleeve, Lo-Fi night palette. A small rounded clay car, seen from
> behind and slightly above, driving down a winding road into dark indigo hills under a big
> crescent moon and soft stars. The rear window shows the silhouette of the clay kid in
> pink-to-mint headphones at the wheel. Warm amber tail lights, a distant city glowing violet
> on the horizon. Four road reflectors along the curve in periwinkle, gold, pink and mint. Moody,
> steady, quiet. No text.

#### B11. `mood-late-night-drive-2.png`
> Square clay diorama record sleeve, Lo-Fi night palette, inside the car. The clay kid in
> pink-to-mint headphones drives, one hand on the wheel, face lit softly by the glowing
> dashboard; the dashboard has four round gauges glowing periwinkle, gold, pink and mint.
> Through the windshield, a highway at night with blurred amber streetlights and a violet sky.
> A tiny hanging air freshener shaped like a record. Cinematic, calm, deep indigo shadows. No text.

#### B12. `mood-late-night-drive-3.png`
> Square clay diorama record sleeve, Lo-Fi night palette. A roadside lookout above a sleeping
> city: the small rounded clay car parked with headlights off, and the clay kid in pink-to-mint
> headphones sitting on its bonnet, looking at the city lights below and a big moon above.
> The city is a carpet of tiny amber and violet bokeh lights. Four small glowing windows on the
> nearest building in periwinkle, gold, pink and mint. Still, dreamy. No text.

### Cozy fireplace (Lo-Fi · 64 BPM · E minor)

#### B13. `mood-cozy-fireplace-1.png`
> Square clay diorama record sleeve, Lo-Fi palette warmed by fire. A small rounded stone
> fireplace with chunky clay flames in amber and coral; in front of it, the clay kid in
> pink-to-mint headphones is wrapped in a knitted blanket on a round rug, holding a mug of hot
> chocolate, eyes closed. Firelight glows warm on the character and the walls; the room's
> corners fall to deep violet. Four logs stacked beside the hearth, their ends tinted periwinkle,
> gold, pink and mint. Very soft, slow, close. No text.

#### B14. `mood-cozy-fireplace-2.png`
> Square clay diorama record sleeve, Lo-Fi palette warmed by fire. A snowy night seen through a
> cabin window on the left, deep indigo with soft clay snowflakes; on the right, a crackling
> clay fireplace. The clay kid in pink-to-mint headphones sits in a big armchair between them,
> a sleeping cat on their lap and a record player on a side table. Warm amber firelight versus
> cool violet window light. Four stockings on the mantel in periwinkle, gold, pink and mint.
> No text.

#### B15. `mood-cozy-fireplace-3.png`
> Square clay diorama record sleeve, Lo-Fi palette warmed by fire, close-up. Only the fire and
> what is around it: chunky clay flames in amber, coral and gold, glowing embers, a kettle
> warming on a hook, two marshmallows on sticks. The clay kid's hands in peach-coral sweater
> cuffs hold one of the sticks from the lower left; the pink-to-mint headphones rest on a
> cushion nearby. Deep violet darkness around the glow. Four small embers glowing periwinkle,
> gold, pink and mint at the edge. No text.

---

## C. Radio wide covers (2400 × 1000)

Behind the Radio's hero band, darkened by the app toward the text. **Keep the left 55% calm
and dark** (the sleeve and title sit there); put the character and subject in the right 40%.

### C1. `radio-wide-lofi.png`
> Wide clay diorama banner, 2400 × 1000, Lo-Fi night palette. A long low view of a cosy
> rooftop at night: on the right, the clay kid in pink-to-mint headphones sits on a cushion
> beside a small radio with a glowing dial, looking up at a big lavender moon; string lights
> and a potted plant around them. The left half is open, calm night sky in deep indigo
> (#1E1740) with soft stars and blurred violet city lights low on the horizon, nearly empty
> for text overlay. Four small glowing lights on the radio in periwinkle, gold, pink and mint.
> Macro lens, matte clay, gentle grain. No text.

### C2. `radio-wide-bossa.png`
> Wide clay diorama banner, 2400 × 1000, Bossa nova evening palette. A long view of a bay at
> golden hour: on the right, the clay kid in pink-to-mint headphones sits on a low stone sea
> wall with an acoustic guitar, a small radio beside them, a leaning palm tree overhead. The
> left half is open deep teal sea (#123F44) and a warm coral-to-yellow sky with a low sun and
> its golden path on the water, calm and nearly empty for text overlay. Four small boats on
> the horizon with sails in periwinkle, gold, pink and mint. Matte clay, gentle grain. No text.

---

## After generating

- Images live in `app/Assets.xcassets/Covers/`, one image set each, named as above without the
  extension (1024 px JPEG is enough).
- Code (`Views/Components/CoverArt.swift`): `SleeveArt` draws `sleeve-lofi` / `sleeve-bossa`;
  `MoodArt` (Radio) draws `mood-<mood>-<n>` picked by `variant % takes`; mood cards and the
  Start a song tiles show take 1 (`MoodCover`). Anything missing falls back to the code
  drawing, so takes can be added one at a time with no code change.
- The Radio wide covers draw behind the Radio's hero band (`CoverArt.radioWide`, darkened like a song cover); a missing one keeps the flat band.
- Shipped so far: A1, A2, B1–B15, C1. Still to come: C2.
- Check every image at 56 pt (Start a song tile), at 200 × 120 (mood card, centre crop) and on
  the lock screen.
