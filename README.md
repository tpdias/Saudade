<div align="center">

<img src="app/Assets.xcassets/Characters/character-dj.dataset/character-dj.png" width="300" alt="A little clay DJ in big headphones at the turntables, with a lamp and a plant">

# Saudade

**Lo-fi and bossa nova, written on your device.**

A music app for Mac, iPad, iPhone and iPhone Duo with a music model built in.
Pick a mood, press Generate, and in about twenty seconds you have a four-track song you can play, remix, rewrite, edit by hand and export.
No server, no account, no internet.

*Built for the Swift Student Challenge 2027.*

</div>

## Highlights

| | |
|---|---|
| 🧠 **A real model, on the device** | A 128M-parameter [Anticipatory Music Transformer](https://arxiv.org/abs/2306.08620), fine-tuned for lo-fi and bossa and running through Core AI with a KV cache. It writes notes, not audio, so every note can be edited. |
| 🎚 **Every take is kept** | Generate, rewrite, edit and restore all add a version. Listen to an old one from the playhead, star the good ones, and go back any time. Nothing is lost. |
| ✍️ **Rewrite just one part** | The model writes a new bass (or a new 8 bars of guitar) that fits around everything else, which stays exactly as it was. |
| 🎹 **A piano roll** | Draw, move, stretch and shape notes by hand, with the other parts as ghost notes. |
| 📻 **Radio** | Endless lo-fi or bossa written live while you listen. Each song is written a minute ahead and crossfades into the next, within an Eco, Balanced or Fast budget. |
| 🎬 **Soundtrack a video** | Pick a video, match the song to its length, and export the video with the music mixed in. |
| 🎚️ **A mixer you can play** | One press gives the whole band a new sound: Late Night, Old Tape, Glass. Or drag one blob to turn a piano into felt or a soft synth while the song plays, then shape the wave, tone and movement yourself. Everything is made on the device. |
| 💬 **Talk to your song** | Ask for a change in your own words ("softer drums", "make the piano sound like a synth", "rewrite the bass"). Apple Intelligence reads it on the device and the change is made at once, on a card with one Undo. Ask a question, or say that something is missing, and a producer and the band answer from the song’s own notes. |
| 🧑‍🎤 **A first launch that makes something of yours** | It asks “What do you miss?” and turns your words, a picture or a place into a song the model writes on the spot. Meanwhile you shape its sound on a pad, then move one of its notes and change it by talking to it. |

## What it does

- **Moods and settings.** Start from a mood (Rainy study, Beach sunset…) or set things yourself: style, length (15 s to 3 min), busyness, note length, groove, dynamics, key and tempo, and a background sound (rain, forest, ocean, vinyl…).
- **Start from a picture or words.** Describe a moment ("rainy Sunday, a little hopeful"), add a photo, or both. Apple Intelligence reads them on the device (it looks at the photo itself) and picks the style, tempo, key, feel, background sound and mix. With both, a slider sets which counts more, and anything you ask for outright in words wins. The photo becomes the song's sleeve and cover. Without Apple Intelligence, a keyword matcher in every app language and the Vision framework's photo labels stand in.
- **Generate, with a seed.** Pin a seed to get the same take again, or leave it random and copy out the one you liked.
- **Talk to your song.** Ask in words for softer drums, a different background sound, a piano like a synth, a softer start on the guitar, more punch on the drums, a new bass line… Each message's changes are made at once and shown on a card with one Undo; bigger ones (rewriting a track) wait for a tap. Without Apple Intelligence a keyword reader handles the common requests.
- **A band that knows the song.** Ask about the key, the chords, what a word means or what an instrument is doing. The answers are read from the notes, never made up by the model. A wish such as "something is missing" gets up to three moves to tick, hear and do together. **"What does the band think?"** holds a Band Meeting: the song plays, and each instrument speaks up at the moment it is talking about. The chat is saved with the song. What it learns about your taste stays on the device, where you can read it, clear it or turn it off.
- **Versions.** Every generate, rewrite, note-editing session and restore adds a version. Undo and Redo step through them.
- **Rewrite a track or a section.** Select a stretch of one instrument and the model rewrites only that, around the other instruments and the music before and after it.
- **Lock and extend.** Lock a track and the next take is written around it. Extend continues the song from where it ends, up to 3:00.
- **Seven tracks.** Piano, guitar, bass and drums always, plus optional Keys & Pads, Lead and Vibes.
- **Edit sections** of a lane: cut, copy, paste, duplicate, delete, move (`⌘X ⌘C ⌘V ⌘D`, `⌫`).
- **Piano roll**: select, draw, move, resize, snap to the beat grid, zoom, follow the playhead, and drag loudness stems. Notes sound as you touch them.
- **Mixer.** Notes and Mixer are two sides of the same song (`⌥⌘X` on the Mac, a page of its own on the iPhone): a channel per instrument with a body of wax that takes the shape of its sound (round for soft waves, spiky for sharp ones) and lives with the music, arrows through its six sounds, a lamp for the volume, level, pan, mute, solo and lock. Above them, six sounds for the whole band, each one press and one Undo, and a Compare for all of it. Undo there steps through sound changes, one per drag, and never touches the take.
- **Shape an instrument.** Each one has a page in the Mixer, also reached by the small wave beside its name: six ready-made sounds, and the Character pad, where a blob of wax between them blends a synth wave and the tone in as you drag it. The pad says what lies each way (Recorded to Synth and, where a test finds it true, Soft to Bright) and where you are: "Mostly Felt, a little Glass". The sliders are one press further in. Surprise Me goes somewhere new, Compare brings back how it sounded when you came, Hear Alone leaves out the others until you go. With the song stopped you hear a few notes of the part.
- **Mix and effects.** Mute, solo, volume and instrument per track. Warmth, Grit, Echo, Reverb and Pan per track, and master Warmth, Reverb and Vinyl.
- **Clean songs.** After the model writes, every part is tidied (chord sizes, repeats, rests, a notes-per-second cap) and the parts are arranged against each other, so they don't all play at once.
- **Export** WAV, M4A or MIDI, for the whole song or a loop, or a video with the song mixed in.
- **Song pictures**: a sleeve and a cover for each song, from your photos or drawn from its mood.
- **Every layout**: Mac (sidebar, stage and inspector), iPad, iPhone, and iPhone Duo (the iPhone app closed; the song on one page and Sound, Versions, Notes and Talk on the other when open; above and below the fold when half-open like a laptop).
- **Accessible**: VoiceOver labels on every control and note (the pad and every picture in the Mixer are sliders to it), Dynamic Type, Reduce Motion (the characters hold still) and Increase Contrast.

## How it works

```
┌──────────────────────────────── Saudade (Swift, on the device) ────────────────────────────────┐
│                                                                                                 │
│  SwiftUI views ── ProjectViewModel ── OnDeviceGeneratorClient                                    │
│        │                │                    │                                                   │
│   ProjectStore     AVAudioEngine        MusicEngine ── generate · rewrite · extend · lock         │
│   (autosave)    7 samplers → effects        │                                                    │
│                 → mix → master         Sampler ── KV cache, instrument masks, key/tempo bias      │
│                                             │                                                    │
│                                        MusicModel ── Core AI, int8 (.aimodel, ~125 MB per style)  │
│                                             │                                                    │
│                                        Cleanup ── Tidy (per part) · Arrange (parts together)      │
└─────────────────────────────────────────────────────────────────────────────────────────────────┘
```

- **Model.** The [Anticipatory Music Transformer](https://arxiv.org/abs/2306.08620) (`stanford-crfm/music-small-800k`, Apache 2.0), fine-tuned once per style on openly licensed data only. It models notes and can write *around* notes that are held fixed, which is what makes rewriting one track, locking and extending possible.
- **On the device.** `training/export_coreai.py` exports each style as a Core AI model with two entry points, `prefill` and `decode`, that share a KV cache held as model state. `Engine/Sampler.swift` is the sampling loop: instrument masks, a notes-per-second cap, key and tempo leanings, and retries against silent parts. `Engine/MusicEngine.swift` does whole songs, locked tracks, rewrites and extensions.
- **Clean-up.** `Engine/Cleanup/` tidies each part (chord caps, thinned repeats, rests) and then arranges the parts against each other, so the piano and guitar take turns instead of stacking.
- **Sound.** `AVAudioEngine` with one sampler per track and per-track effects. Between them sits a sound strip of our own (`Audio/Sound/`): a small wavetable synth that blends with the recorded instrument, tone, punch, chorus, tremolo and width. An instrument nobody shaped passes through it sample for sample. The Mac uses its built-in General MIDI bank; iOS bundles [GeneralUser GS](https://github.com/mrbumpy409/GeneralUser-GS).
- **Radio.** `Radio/` writes each song a minute ahead on a budget, paced so the model only works part of the time, and drops a level when the device is hot or in Low Power Mode.

## Run it

**Open `app/LofiBossa.xcodeproj`, choose the `LofiBossa` scheme with My Mac, and press Run.** It needs macOS 27 and Xcode 27 (Core AI). Apple Intelligence makes Talk and Start from a picture or words smarter, but everything works without it. No network is used.

For iPhone, iPad and iPhone Duo, choose `LofiBossaiOS`. The Simulator can't run the music model, so it plays and edits songs but can't write new ones; use a real device or the Mac for that. Pick a Simulator on iOS 27.2 or later: the app is built with the 27.2 SDK and won't launch on an older Simulator runtime.

### A three-minute tour

1. **The tutorial (about two and a half minutes).** It starts on first launch: say what you miss, or pick a place and a feeling, and press **Write It**. Drag the blob to shape the sound while the model writes your song (about half a minute on a Mac), then press **Hear Your Song**. Drag the highlighted note up or down, tap **Softer drums** in Talk, and it's yours. You can close the app half-way and pick it up again from the Library.
2. **Generate New Take** (`⌘↩`). The model writes a fresh take on the Mac in about twenty seconds. Lock a track first and the new take is written around it.
3. **Talk to your song** (`⌘T`). Type something like "rain instead" or "rewrite the bass". Each change can be undone from its card.
4. **Mixer** (`⌥⌘X`). Press **Old Tape** or **Synth** and hear the whole band change, then **Compare**. Open an instrument and drag its blob, or press **Surprise Me**.
5. **Radio** in the sidebar: endless lo-fi or bossa written live, one song ahead.

The **Explore** card in the Library lists six more things to try. Replay the tutorial any time from **Credits & Settings** at the bottom of the sidebar.

**The models.** The apps bundle `bossa.aimodel` and `lofi.aimodel` (int8, about 125 MB each) from `app/Models/`. They are git-ignored, so on a fresh checkout put the CC BY fine-tuned checkpoints in `checkpoints/ccby/bossa` and `checkpoints/ccby/lofi` and run `training/export_app_models.sh`. Without them the app still builds and says the model isn't in this build; on the Mac it falls back to the Python server below.

Keys: `⌘↩` generates, `⌘T` talks to the song, `Space` plays and pauses, `⌘Z` / `⇧⌘Z` step through versions, `⌘E` exports, and double-clicking a track opens its piano roll. Help ▸ Keyboard Shortcuts (`⌘/`) lists them all.

The project picks up every file under `app/Sources/LofiBossa/` by itself, so new Swift files need no project changes. `app/Package.swift` builds the same sources with `swift run` (Mac only, without the asset catalog).

<details>
<summary><b>Dev flags</b></summary>

Command-line flags, kept for this project's own testing (and handy if you're changing
the app): `--render song.json style out.wav` renders a generator wire-format song to audio
without a window (`--sound "piano=Felt"` gives tracks a ready-made sound); `--screenshot out.png [delaySeconds]` saves a picture of the window and
quits; `--window WIDTHxHEIGHT` sets an exact frame (bypassing AppKit's restored window size);
`--demo [style] [lengthSeconds]` creates a project and generates, as the UI would, for a
quick end-to-end check; add `--editor` to also open the piano roll once that finishes.
`--data-dir PATH` keeps a run's projects in `PATH` instead of the real library — use it with
`--demo`, which creates projects. `--roll-zoom N [seconds]` (with `--editor`) opens the roll zoomed N times, scrolled to a time. `--sections` (with `--demo`) drives every section operation
through the real app and prints what happened; add `--stress` for forty edits in a row.
`--hit-sweep [delaySeconds]` hit-tests every point of the window and prints where it stops if
SwiftUI's hit testing ever crashes. `--fx piano.warmth=1,drums.grit=0.8` (with `--render`) sets
exactly those per-track effects, `--fx none` renders every track unprocessed. `--fake-generator` swaps
the model for an instant, deterministic one (no Python), with `--fake-delay SECONDS` to make it
take time. `--mute` keeps the app silent (the UI tests use it). `--radio` opens the Radio and starts it (for screenshots and demo recordings), with
`--radio-mood "Beach sunset"`, `--radio-budget eco|balanced|fast` and `--radio-paused` to
open it without playing; `--radio-history N` (with `--fake-generator`) plays N songs briefly,
rating two of them, so Recently played and the steering readout have something to show (its
ratings aren't saved). `--inspire-text "words"` and `--inspire-image path` (with `--demo`) read a description and a photo as Start from a picture or words does, print each idea and the blend, and write the song; add `--inspire-offline` for the keyword fallback. `--radio-bench model.aimodel [minutes] [--units cpu|gpu|ane]`
measures how long the model takes per second of Radio music.
On iOS, `--layout compact|regular|twoPage|tabletop` forces a layout on any
simulator, and `--local-generator` uses a server already running on the Mac.

First launch: `--onboarding` forces the tutorial and `--onboarding-step N` jumps to a step.
`--model-dir PATH` loads the `.aimodel` files from a folder, and `--server-generator` (Mac)
uses the Python server instead of the model in the app.

</details>

<details>
<summary><b>The Python server (development)</b></summary>

`training/server.py` is the reference implementation the Swift engine was ported from (tests
compare the two). It is handy for trying settings from a terminal.

```bash
curl -o song.mid -H 'Content-Type: application/json' -d '{"style":"bossa","seconds":30}' localhost:8765/generate
```

```bash
curl -o song2.mid --data-binary @song.mid "localhost:8765/regenerate_track?track=bass&style=bossa"
```

Add `"format": "json"` (or send JSON to `/regenerate_track`) to get notes as JSON instead of a
MIDI file. `"model"` is `auto` (default: the style's `checkpoints/<style>/` if it exists, otherwise
the pretrained model), `pretrained` or `finetuned`. `/health` lists the styles that have a
fine-tuned checkpoint.

**Busyness.** The model tends to write endless runs of short repeated notes and to stack four or
more notes on most onsets, so the server cleans every result per track before returning it
(`training/tidy.py`): a chord-size cap (piano, keys, guitar 4, vibes 3, bass and lead 1), at most
60% of onsets as full chords, thinned repeats, a minimum gap and a notes-per-second cap, and a
rest carved into parts that never stop. `busyness` sets how hard: 0 sparse, 0.5 default, 1 the
model's notes untouched (`/generate` takes one value or `{track: value}`, `/regenerate_track` a
`busyness` query). Only the model's new notes are cleaned; notes the user wrote in the app are
never limited. In the app it is the Busyness slider next to Length, with a per-track override in
its page in the Mixer; it applies to the next take or rewrite.
`.venv/bin/python training/tidy.py --report song.json --busyness 0.5` shows what it would do to a
song (notes per second, chord share, longest phrase, most notes sounding).

**Note length and key.** Two more knobs, independent of busyness and of each other (they still
apply even at busyness 1, the model's raw output). `note_length` (0 short, 0.5 default, 1 long)
nudges new notes toward being longer while sampling, stretches the staccato notes that remain
with `legato()`, and keeps drum hits short; `key` (a name like `"A minor"`, or `"auto"` to detect
it from the song) keeps new, non-drum notes in that key, discouraged by default or forbidden
outright with `strict_key`. `/generate` and `/regenerate_track` take `note_length`, `key` and
`strict_key`, and report the key actually used as `"key"` in the response. In the app: the key
button next to Busyness (shows the detected key when Auto), with Note Length and a per-track
override on its page in the Mixer, same shape as Busyness.
`.venv/bin/python training/tidy.py --report song.json --note-length 0.8 --key auto` shows both
on a song.

**Tempo, groove and dynamics.** The model has no tempo and writes no loudness, so both are
added around it. `tempo` ("auto", "none" or 60–140 BPM) gives the sampler a sixteenth-note grid
to lean toward; `groove` (0 loose … 1 tight) then pulls the new notes' onsets onto it; on Auto
the tempo is estimated from the song (`tracks.estimate_tempo`) and reported back as `tempo` and
`beat_offset`. `dynamics` (0 flat … 0.5 default … 1 expressive) writes velocities: downbeat and
backbeat accents, a rise and fall over each phrase, the top of a chord a little louder, kick and
snare over hi-hats. In the app they're in the song settings with Key and Note length; a song
with a tempo shows bar and beat lines on the timeline, and the piano roll snaps to 1/16, 1/8,
beats or bars.

**Building on the current song.** Lock a track (the lock key next to M and S, or ⌥⌘L) and the
next Generate keeps it exactly as it is and writes the other tracks around it (`/generate` with the
current `song` and a `locked` list). Extend (⇧⌘↩) continues the whole song for 30 more seconds,
up to 3:00, starting from where it ends (`POST /extend` with the `song` and `seconds`); the song's
own notes come back unchanged. Both are versions, so Undo goes back.

</details>

## Training data

Only openly licensed data goes into the models that ship (see [training/DATA_LICENSES.md](training/DATA_LICENSES.md)):

| Source | License | Used for |
|---|---|---|
| Anticipatory Music Transformer | Apache 2.0 | The base model |
| [Lakh MIDI Dataset](https://colinraffel.com/projects/lmd/) | CC BY 4.0 | Lo-fi-like and bossa-like songs, picked from the music itself (`training/sources/lakh.py`) |
| [Groove MIDI](https://magenta.tensorflow.org/datasets/groove) | CC BY 4.0 | Human-played drums |
| [GuitarSet](https://zenodo.org/records/3371780) | CC BY 4.0 | Real bossa nova guitar comping |

No public collection labels lo-fi or bossa nova, so `sources/lakh.py` picks files by what they sound like: instruments (nylon guitar, brushes, electric piano, upright bass, pads), tempo, swing, syncopation and how often chords carry 7ths and 9ths. Every file is reduced to the app's seven tracks. GigaMIDI (CC BY-NC) was used in early experiments only and never ships.

## Fine-tuning

One job per style on a CUDA GPU; the step-by-step is in [training/cloud/README.md](training/cloud/README.md).

```bash
.venv/bin/python training/finetune.py --style bossa --licenses cc-by
```

Training uses each file several ways: plain, and with a random subset of tracks held fixed while the model learns to write the others (what rewriting relies on). Defaults guard against overfitting (low learning rate, weight decay, early stopping, per-track validation loss). `training/export_app_models.sh` then exports both styles to `app/Models/`.

## Repository layout

```
app/
  Sources/LofiBossa/
    Engine/          the model (Core AI), sampler, MusicEngine, clean-up
    Radio/           the endless station
    Onboarding/      the first-launch tutorial
    Models/          Project, Version, SongSnapshot, Track, Note
    Services/        generator clients, ProjectStore (autosave), export
    ViewModels/      AppSession, ProjectViewModel
    Views/           Mac, Pad/, Phone/, Duo/, Radio/, Components/
    DesignSystem/    Saudade tokens, type, buttons
  Assets.xcassets/   icon and the clay characters (looping APNGs)
  Models/            the .aimodel files (git-ignored)
  tools/             cutout.swift (green-screen GIF to APNG), bundle_models.sh
training/            data, fine-tuning, Core AI export, the reference server
docs/                design handoff and screenshots
```

<details>
<summary><b>Design tokens</b></summary>


Colors are defined in Swift (`DesignSystem/Tokens.swift`) as dynamic values for light, dark and
both Increase Contrast appearances, not
as an Asset Catalog colorset, so the same source compiles under both `swift run` (SwiftPM,
whose plain executables have no reliable path to a compiled asset catalog) and the Xcode
project (a native target, which has no `Bundle.module`). The values themselves are exactly
the ones in `docs/design/saudade/assets/Handoff/saudade-tokens.json` (a test checks them).
The display face, Fraunces (SIL OFL), is bundled from `app/Fonts/` by the Xcode targets; a
`swift run` build has no bundle and falls back to the system serif. The app icon, which does need a real Asset Catalog,
lives only in `app/Assets.xcassets/` (outside `Sources/LofiBossa/`, so SwiftPM's build
ignores it and only the Xcode build picks it up).

</details>

## Keyboard shortcuts

Help ▸ Keyboard Shortcuts (⌘/) lists them all, and so does Credits & Settings. The menus carry them: Edit (⌘Z / ⇧⌘Z step through
versions and name what they undo), Song (⌘↩ new take, ⌘T talk), Transport (⌘[ ⌘] nudge the playhead), Track (⌘1–⌘7 pick a
track; ⌥⌘M mute, ⌥⌘S solo, ⌥⌘P piano roll, ⌘R rewrite), View (⌥⌘I inspector, ⌥⌘X Mixer). Section and
piano-roll keys work when those have focus.

## Tests

For every pull request, the quick tests (also what ⌘U runs in Xcode). They check the logic only:

```bash
xcodebuild test -project app/LofiBossa.xcodeproj -scheme LofiBossa -destination 'platform=macOS' -testPlan Quick
```

After a big feature or a few pull requests, everything. This adds the tests that listen to real sound, export files,
draw screens or ask the real on-device model, and the UI tests:

```bash
xcodebuild test -project app/LofiBossa.xcodeproj -scheme LofiBossa -destination 'platform=macOS' -testPlan Full
```

With `-only-testing:LofiBossaTests` at the end, the full run leaves out the UI tests. A new unit test is a quick one unless
it is added to the left-out list in `app/Quick.xctestplan`.

```bash
.venv/bin/python -m unittest discover training/tests
```

The quick tests (about 610) take about a minute, and all the unit tests about five. The tests run one at a time: the
audio ones compete for the audio engine in parallel. The Python tests cover the reference clean-up and training helpers.

- **Unit tests** (`app/LofiBossaTests`, about 690): the Swift engine checked against fixtures
  from the Python reference, clean-up, the tutorial, note editing, project coding, the audio
  engine, and the view model (generate, versions, undo, listening to a past version, section edits and
  rewrites, piano-roll sessions) against `FakeGeneratorClient` and a temporary project folder.
  Several listen to the real output level while playing, because "it plays but is silent" has
  happened more than once.
- **UI tests** (`app/UITests`, XCUITest): drive the real app launched with `--fake-generator`
  (an instant, deterministic generator, no Python server) and a throwaway `--data-dir`. They take
  over the mouse and keyboard for a minute and need Accessibility permission for Xcode.

## Known limitations

- **Tested in the Simulator and on the Mac.** iPad with Pencil, Stage Manager and a hardware keyboard, and a real iPhone Duo, haven't been tried.
- **Tempo and dynamics are added around the model.** It works in absolute time and writes no loudness, so tempo, groove and accents come from rules. Only 4/4, one tempo per song.
- **Songs top out at 3:00**, including with Extend.
- **Quality varies from seed to seed**, as with any sampled model. Rewriting a track on a very dense song can still come back thin.
- **iOS instruments sound a little different** from the Mac's (a different General MIDI bank).

## Credits and licenses

Music model: Anticipatory Music Transformer by John Thickstun, David Hall, Chris Donahue and Percy Liang (Stanford CRFM), Apache 2.0. Fine-tuned on the Lakh MIDI Dataset by Colin Raffel (CC BY 4.0), the Groove MIDI Dataset by Google Magenta (CC BY 4.0) and GuitarSet (CC BY 4.0).

The iOS app bundles the GeneralUser GS v2.0.3 SoundFont by S. Christian Collins ([license](app/SoundBank/LICENSE-GeneralUser-GS.txt)). The display face is Fraunces (SIL OFL). The background sounds (rain, ocean, forest, vinyl and the rest) are synthesized in code.

**AI use.** The code was written with Claude Opus 5.5 (Anthropic) and reviewed by me. The clay characters and covers were made with Nano Banana (Google Gemini) from prompts written for this project. In the app, Talk to your song and Start from a picture or words use Apple Intelligence on the device, and the music is written by the fine-tuned model above, on the device.

This repository has no license file yet.
