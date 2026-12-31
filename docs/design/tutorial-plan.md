# Tutorial plan: "What do you miss?"

Status: proposal, 2026-12-27. Nothing here is built yet.

**In one line:** the tutorial stops being a tour of a ready-made song and becomes the making of the
person's own song. Five steps, about two and a half minutes, and every step leaves something of theirs in it.

"Resume" is covered both ways: **shorter** (eight steps become five) and **picked up again later**
(it remembers where you were).

## 1. What is wrong with today's tutorial

| Today | Problem |
| --- | --- |
| 8 steps, and 4 of them (Start, +, Rainy study, Generate) are only button presses | About a third of the tour passes before the person makes anything |
| Only "Rainy study" can be picked, and the settings are locked | The first thing the app says is "you can't choose" |
| "Generate" opens a song made earlier | The main feature, writing music on the device, is not what they see |
| Their own song comes last | It takes another 25 to 40 s to be written, so a judge may leave before hearing it |
| The Mixer is locked, with only an invitation afterwards | One of the most physical, visual features is outside the tour |
| It counts as done as soon as Generate is pressed | Quit at step 5 and it never comes back by itself |

Worth keeping, because it works: dragging a real note, talking to the song, waiting for the person to
act instead of explaining, the confetti and chime in the song's key, Skip at every moment, and VoiceOver support.

## 2. What the winners do

Read from the source or README of 2026 winners, plus Apple's pages. Apple doesn't publish how it scores,
and winning doesn't prove a tutorial was the reason, so these are patterns, not rules.

| App | Kind | Structure | What we take |
| --- | --- | --- | --- |
| [RiffNode](https://github.com/RiffNode/riffnode-wwdc2026) (guitar effects, closest to us) | Tool that teaches | 8-page skippable tour, one effect per page, heard as you arrive; then the real tool. README has "Try it in 3 minutes" | One idea per step, always heard. Its tour is mostly reading, and ours can be all doing |
| [Mandala Kala](https://github.com/ananyababuprasad/Mandala-Kala) (Distinguished) | Creative tool | Three ways in (draw, hands, sound), one kind of result, which can be edited further | Several ways in, one thing you made |
| [Binary World](https://github.com/jsonpassion/BinaryWorld) | Teaching | A lobby with three small missions | Short missions for the features that don't fit |
| [BrainHow](https://github.com/ekampagiouklis/BrainHow) | Teaching | 12-step lessons where you change the simulation yourself | The person causes the effect they learn about |
| [Unheard](https://github.com/logichoon-redo/WWDC26-Swift-Student-Challenge) | Story | Headphone check, scenes, then ways to help | A personal reason comes first |
| [Neuralia](https://github.com/JNX03/Neuralia) (Distinguished) | Story and teaching | Three chapters with minigames | A character carries the story |
| [Steady Hands](https://www.apple.com/newsroom/2026/05/ai-meets-accessibility-in-this-years-swift-student-challenge/) (Distinguished) | Creative tool | Every finished drawing goes into a personal museum | End by showing the work as something worth keeping |

Two more facts that shape the plan:

- Apple's rule is an app that can be ["experienced within three minutes"](https://developer.apple.com/swift-student-challenge/eligibility/), judged offline, in English.
- [A two-time winner](https://note.com/electrical_cat/n/n1c78cb7b509b?hl=en) advises a clear who, what and why, and having someone else try it, because you can't judge your own three minutes.

**Where Saudade fits:** a tool that teaches one thing, *how a feeling becomes music*. Each step
shows the cause and the effect: "Rain, very calm" becomes "62 BPM, A minor, soft notes".

## 3. The constraint that shapes everything: the wait

Measured today on an M1 Pro, Release build, music model only, two runs:

| Song | Written in | Notes |
| --- | --- | --- |
| 31 s | 37 s | 22 s for the main pass, then 15 s more because the guitar came out silent and was written again |
| 44 s | 29 s | No retry |

The whole runs, with loading the model, took 39 s and 33 s. A first launch can add about 20 s more
(from the code's own notes, not measured today). **iPhone and iPad are not measured, and are probably slower.**

So we cannot promise "your song in 20 seconds", and must never show a bare progress bar. The answer:
**the wait is the Mixer step.** While the band writes, you shape the instrument that will play in it.

The first song asks for **40 s**. The app writes anything up to 45 s in one piece, so it arrives whole.
That matters: a longer song arrives in parts, and notes can't be edited until the last part lands.

## 4. The new tutorial

| # | Step | The person does | They get back | Feature | Time |
| --- | --- | --- | --- | --- | --- |
| 1 | **What do you miss?** | Types a few words, adds a photo, or taps a place and a feeling | Picture and background sound change at once; "Because you said…" shows the music it became | Start from words or a picture, settings | 0:00–0:30 |
| 2 | **Shape your sound** | Drags the blob while the band writes | A short phrase in their key and tempo changes as they drag | Mixer | 0:30–1:10 |
| 3 | **Here it is** | Listens | Notes draw in lane by lane, their sound is in it, confetti | Generation, playback | 1:10–1:25 |
| 4 | **Move one note** | Drags a highlighted note | Hears it in a two-bar loop | Piano roll | 1:25–1:45 |
| 5 | **Ask for a change** | Taps a suggestion or types | The change is heard, on a card with Undo | Talk | 1:45–2:15 |
| – | **Yours** | Plays it, makes it longer, or explores | A sleeve with their title and picture, and what they did | Library, Extend | 2:15–2:30 |

The times are targets, to be checked with real people. That leaves about 30 s of the three minutes for wandering.

### Step 1: What do you miss?

*Saudade is the warm ache of missing something.* That is already the app's name and its welcome text.
Asking it as a question gives the app its reason and replaces the templates.

```
┌──────────────────────────────────────────────┐
│   [ clay scene: rain on a window ]           │  changes with the place
│                                              │
│   What do you miss?                          │
│   ┌────────────────────────────────┐ ┌─────┐ │
│   │ my grandmother's kitchen…      │ │ ▣ + │ │  words, photo
│   └────────────────────────────────┘ └─────┘ │
│   Where    (Rain) Sea  Fire  Forest  Road  Kitchen
│   Feeling  Very calm ───●──────────── Lively │
│   Light    Dark ─────────────●─────── Bright │
│                                              │
│   Because you said rain and calm:            │
│   Lo-fi · 66 BPM · A minor · long notes      │  teaches, updates live
│                                              │
│   Surprise Me                 [ Write It ]   │
└──────────────────────────────────────────────┘
```

- **Nothing is a template.** Places are only a scene and a sound. Every combination is allowed.
- **Everything starts filled in,** so Write It always works. One tap is enough for someone in a hurry.
- **Words move the controls.** When the words or photo are read, the place and sliders move to match.
  Anything the person then touches wins.
- **It can't fail.** If the words aren't understood, the controls stay as they are and the song is
  still written. Today's "Couldn't find a mood in that" never appears here.
- These controls match what the app already understands (`IdeaPlace`, `IdeaEnergy`, `IdeaBrightness`),
  and `IdeaBlender` already turns those into tempo, key and mix. Style follows from the words and
  place; tapping "Lo-fi" on the last line switches it.

### Step 2: Shape your sound

- The model starts writing the moment Write It is pressed. The Character pad opens for the lead
  instrument: piano in lo-fi, guitar in bossa.
- A four-bar phrase loops in the song's key and tempo. It is bundled and labelled honestly: "A short
  phrase to try your sound. The band is writing your song."
- The band shows as a row of instruments and one line of real progress. The person can keep
  playing as long as they like; the song never interrupts a drag.
- When the song is ready, the button changes from "Writing…" to **Hear Your Song**.

**If the song is late,** counted from Write It and never from the device model:

| Time | What happens |
| --- | --- |
| Up to 45 s | The pad, and Surprise Me for new sounds |
| 45 s | "Yours needs a little longer. Carry on with one written earlier?" The tour goes on with the closest bundled song, and theirs is announced when ready |
| Writing fails, or no model (the Simulator) | The same bundled song straight away, saying so |

The bundled song is moved to their key, tempo, sound and background, so steps 4 and 5 work the same.
This matters for judging: the music model doesn't run in the Simulator.

### Steps 3 to 5

- **Here it is.** Playback starts at 0:00 and the lanes fill in. One line: "Written on this device, from *my grandmother's kitchen*."
- **Move one note.** Today's step, on their song. The note is chosen from their piece: alone, long enough
  to grab, and within the first 15 seconds. During this step notes land only in the song's key, so every
  move sounds right. If no note qualifies, the step offers the lead's longest note.
- **Ask for a change.** Today's step. The chips already come from the song. Add one question chip,
  "What key is this in?", because Talk can now answer as well as change things.

### Yours

The sleeve with their title and photo, and what they did, in plain words: *One memory. One sound. One note. One wish.*

Buttons: **Make It Longer** (extends to 1:10, so the first song grows instead of ending), **Radio**, **Explore**.

## 5. Where every feature goes

A two-minute tour can't teach everything, so each feature gets one of three places.

| In the tour | In "Explore" (six short missions) | Found by itself |
| --- | --- | --- |
| Words, photo and feeling | **Another take**, and going back to the first | Undo, sections, snapping |
| On-device writing | **Rewrite one part**, with another one locked | My Sounds, Shape It Yourself |
| Character pad | **The whole Mixer** | Keyboard shortcuts |
| Piano roll | **Ask the band** a question | Folders |
| Talk and Undo | **Radio** | Extra tracks |
| Making it longer | **Share it**: audio, MIDI, or under a video | Seeds |

Explore is a small card in the Library and on the song. Each mission opens the real control, takes under
30 seconds and ticks itself when done, however the person got there. No streaks, no badges, and Hide
is always there. It replaces today's one-off Mixer invitation.

## 6. Feedback

One rule: **every action is answered within a tenth of a second by sound or movement, and then by one line of words.**

| Moment | Seen | Heard | Felt (iPhone) |
| --- | --- | --- | --- |
| Change the place | Scene crossfades | Rain, sea or fire fades in | Light tap |
| Move a slider | "Because you said…" updates | – | Tick at each notch |
| Drag the blob | The clay changes shape | The phrase changes | Tap on landing on a ready-made sound |
| Song ready | Button changes, producer nods | Soft chime in the key | Success |
| Song arrives, note moved, Talk change | Confetti | Chime in the key | Success |
| Something is slow or fails | What is happening and what to do | – | – |

- Progress is a line of five segments, with the step's name for VoiceOver.
- Confetti stays for things the person did, never for pressing Next. That is already the rule.
- No glows or floating bubbles, following the Mixer decision. Detail comes from the sound.
- Reduce Motion: crossfades only, and the clay holds still.

## 7. On every device

Two kinds of screen, so there is little to lay out twice:

- **The stage** (steps 1, 2 and Yours): one full view with a *picture area* and a *control area*. Only their arrangement changes.
- **Coach marks** (steps 4 and 5): today's, on the real screens.

| Layout | Stage | Move a note | Talk |
| --- | --- | --- | --- |
| **Mac, iPad** (`regular`) | Picture left, controls right; controls at most 420 pt wide. Stacked when the window is narrow | Piano roll, callout beside the note | Inspector, song visible |
| **iPhone** (`compact`) | Picture on top (at most 40% of the height), controls below, main button in thumb reach | Phone piano roll, callout at the opposite edge from the note | Sheet at **half** height, so the song stays visible; today it opens full |
| **iPhone Duo, book** (`twoPage`) | Picture on one page, controls on the other | Song page; callout never crosses the fold | Panel page |
| **iPhone Duo, laptop** (`tabletop`) | Picture above the fold, controls below | Roll above, words below | Panel below |
| **iPhone Duo closed, narrow Split View** | Same as iPhone | Same as iPhone | Same as iPhone |

Rules for all of them:

- Works at 320 pt wide. The place chips wrap; they don't hide behind a sideways scroll.
- **Keyboard up:** the picture shrinks to a strip, and the field and Write It stay visible.
- **Largest text sizes:** the picture goes away first, then the page scrolls, with the main button pinned.
- **Rotating, folding or resizing** keeps the step, the text and the blob where they were. State lives in `Onboarding`, not in the views.
- Touch targets are at least 44 pt. Nothing needs hover, a right-click or a keyboard, but Return and Esc work on the Mac.
- VoiceOver: sliders and the blob are adjustable; the note moves with a swipe up or down, as today.

## 8. Picking it up again

`OnboardingProgress`, saved at every step: the step, the song, their words, photo and choices, the sound, and what was skipped.

| What happened | What they find next time |
| --- | --- |
| Left during step 1 | Step 1 with everything still filled in |
| Left while the song was being written | The writing starts again with the same choices and seed, at step 2 |
| Left during steps 4 or 5 | The Library, with their song and a card: "Your song is waiting. 2 steps left. **Continue** / Not Now" |
| Pressed Skip | The app, with Explore holding what they missed. The tour never reopens by itself |
| Finished | Explore, until it is done or hidden |

- **Leaving is a pause, Skip is a choice.** Today both end it for good.
- It never opens by itself over someone's work: only the card asks.
- If the song was deleted, the card goes away.
- Replay in Credits & Settings starts fresh and keeps earlier songs.

## 9. Assets

Good news: the clay covers already in the app give scenes for five of the six places, so step 1 can be built now.

| Place | Picture |
| --- | --- |
| Rain | `mood-rainy-study` |
| Sea | `mood-beach-sunset` |
| Fire | `mood-cozy-fireplace` |
| Road | `mood-late-night-drive` |
| Kitchen | `mood-morning-coffee` |
| Forest | **Missing** |

**To make, most useful first.** All in the existing style: lilac hair, pastel headphones, matte clay, soft light.

1. **Forest scene (needed).** Square, 1024 × 1024 or larger. *"The clay character sitting on a mossy log in a quiet forest, small wooden radio beside them, morning light through tall clay trees, ferns and mushrooms, eyes closed, listening. Greens and warm gold, no text."*
2. **Producer listening (wanted, step 2).** Clip, 640 × 360, 3 s, flat green, still camera. *"One hand on a headphone, eyes closed, a small nod."* Already on the Talk list, so one clip serves both.
3. **Holding the record (wanted, Yours).** Still, transparent PNG or flat green. *"The character facing us, proudly holding a square record sleeve in both hands. The sleeve is blank, flat white and faces us straight on."* The app puts their cover on the blank sleeve.
4. **Producer pleased (optional).** Clip, a happy nod. Also on the Talk list.

**Music to make:** four lead phrases of four bars (lo-fi and bossa, each in major and minor), and four to
six short bundled songs for when the model can't write. The app's own `--write-demo` makes the songs, which
then need picking by ear. The three bundled today take about 200 KB together, so size is no concern.

## 10. Building it

One pull request each. The tutorial works after every one.

1. **Measure on a real iPhone and iPad.** Time to write 40 s, memory, and whether the sound stutters when the pad plays while the model writes. *This decides whether step 2 works as drawn. If it stutters, the pad moves to after the song arrives, and the wait becomes the picture, the background sound and the real progress.*
2. **Look.** The stage in four sizes on a design canvas. You pick before interface code.
3. **Step 1, the feeling.** The stage, live "Because you said…", and `SongIdea` from the controls. Removes the +, mood and Generate steps.
4. **Their song first.** Writing during the tutorial, the 45 s rule, bundled fallbacks, and the note chosen from any song.
5. **Step 2, the pad.** The phrase player, and the chosen sound carried into the song.
6. **Yours and Explore.** The ending, Make It Longer, the missions, and the end of the Mixer invitation.
7. **Picking it up again.** `OnboardingProgress` and the Continue card.
8. **Try it on three people who have never seen it,** with a stopwatch and no help. Fix what they stumble on, then update the README's three-minute tour.

Later, if you like the result: use step 1's screen for every New Song, with the five moods as shortcuts.

**Main code it touches**

- `Onboarding/Onboarding.swift`: steps become `feeling, shape, arrive, note, talk, yours`. Split it, as it is already 641 lines.
- `Onboarding/OnboardingOverlay.swift`: keeps the coach marks; the stage goes in files of its own.
- `ProjectViewModel.writingBlocker`: blocks both writing and the Mixer during the tutorial. It needs a pass for the tutorial's own song, as `askedInTalk` does for Talk.
- `Project`: a starting sound for an instrument, beside `startingEffects` and `startingBackground`.
- `Views/Mixer/CharacterPad.swift`: needs a `ProjectViewModel` today; the pad must work before the song has notes.
- `OnboardingTests.swift`: 50-odd tests, many of them about the old steps. New text goes in all the app's languages.

## 11. Risks

| Risk | Answer |
| --- | --- |
| iPhone writes much more slowly | Measured first (PR 1); the 45 s rule covers any device |
| The first real song is dull or odd | Settings stay in safe ranges; try 20 songs from varied answers and listen before shipping; Another Take is one tap away |
| "What do you miss?" feels sad to some | The placeholder shows light answers too ("the sea in July"), and Surprise Me skips it |
| Two and a half minutes is too long | Steps 4 and 5 can each be skipped alone; after step 3 they already have a song |
| Not enough time before February 28 | PRs 1 to 5 are the entry; Explore and picking up again can follow |

**This changes one earlier decision:** on December 24 you chose for the tutorial to say its first song was
made earlier. Now the first song is really theirs, so that line appears only with a bundled song.
