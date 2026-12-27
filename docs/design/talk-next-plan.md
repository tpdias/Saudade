# Talk, next: a chat you can go back and forth with

Status: proposed Dec 27, 2026. Nothing here is built yet.

## Goal

Talk handles single commands well, then loses the thread. Make it hold a conversation: refine, point at a part of the song, take things back, and get a straight answer about what it can't do.

## What was tested

27 messages in 6 conversations, sent to the app on `main` (debug build, this Mac, Apple's on-device model). A small sample judged by reading: enough to find problems, not to state an accuracy.

| Said | What Talk did |
| --- | --- |
| "make the drums softer" → "no, too much" | Went further the same way (Drums start 20 → 30) |
| "now do the same to the bass" | Applied the change three times (0 → 10 → 20 → 30) |
| "actually put it back" | Undid nothing, offered a new plan |
| "I don't like the second idea" | Changed busyness and tempo |
| "which one did you change?", "what did we change so far?" | "The notes can't tell" |
| "why did you suggest that?" | Explained the song's key |
| "can you make it happier then?" | "The notes can't tell" |
| "mute the guitar in the first half" | Muted it for the whole song, and lowered its volume |
| "make the ending calmer", "the part at 0:20 is too busy" | Changed the whole song's settings |
| "add a drum fill before the chorus" | Added drum shimmer, asked to add drums that are already there |
| "add a saxophone" | Offered the lead without saying there is no saxophone |
| "can you add vocals?", "how do I export this?" | "The notes can't tell" |
| "hmm" | "Sorry to hear that" |

- Of 9 messages that leaned on an earlier one, 7 went wrong. All 4 about a part of the song went wrong.
- Changes took about 4 to 8 seconds, once 13. Answers from keywords were instant.
- Suggestions written by the model can be broken: "calmer the piano", "longer the bass".

**Can the model help?** Asked only how a message relates to the last one, it got 18 of 24 right in about 0.8 s, missing several in Portuguese. Asked which part of the song, 6 of 10: it saw a "part" where there was none. So keywords and app code go first, and the model is a fallback for follow-ups only.
**Memory:** 4,096 tokens on this Mac (Apple's WWDC26 sample shows 8,192). Design for 4,096 and read `contextSize`.

## What the research says

| Source | Finding | So |
| --- | --- | --- |
| NN/g diary study (sample size not given) | Half of AI conversations had a follow-up | Step 1 comes first |
| MixAssist, 2025 (10 people in the live study, interviews) | Strong preference for feedback shown in the music app, not only text; liked being understood without technical terms; some wanted bolder ideas | Steps 4 and 6 |
| DAWZY, 2025 (21 people rated a music chat assistant) | Control scored lowest, 3.81 of 5, though still positive | Steps 1 to 4 |
| Foo et al., 2025 (9, 26 and 30 people) | Hints while typing helped people see what a chat can do; some feared they'd restrict or slow it | Step 5, small and quiet |
| NN/g on chat controls | Tappable answers save typing; unlabelled icons confuse | Steps 2 and 4 |
| Apple's design guidelines | Edit, undo and retry near the result; say plainly what went wrong and what to do next; specific progress text | Steps 2, 4 and 5 |

No study I could read measured undo, previews or chat memory in a music app, so those rest on judgement.

## Steps, one pull request each

**1. Follow-ups that work**
- Remember the last action as data: what changed, from what to what, which steps were offered and why.
- New kinds of message: more, less, put it back, same for another instrument, not that step, what changed, why.
- The app does the arithmetic. "Too much" goes halfway back; "the same to the bass" copies the change once; "put it back" is Undo.
- "What changed?" and "why?" answer from that record, never from the model.
- Fix alongside: "can you make it…?" is a request; "hmm" isn't sadness; the same change can't be applied twice in one message.
- Turn the 27 messages into a repeatable check of about 60, in all the app's languages.

**2. Straight answers**
- A list of what the app can't do, each with the nearest thing it can: "There is no saxophone. The lead can carry a melody. [Add the Lead]".
- Short answers about the app itself: export, takes, mixer, Radio.
- One question with choices when a message is unclear. "Bass" gives Louder, Softer, New Notes, Something Else.

**3. Parts of the song**
- Understands intro, ending, halves, "at 0:20" and "this part" (the section selected on the timeline, shown as a chip on the message).
- Quieter: softens those notes. Silent: removes them. New notes: `rewrite(_:range:)` already exists. All with Undo.
- Tempo, key, reverb and the other mix effects only work on the whole song. Talk says so and asks, instead of quietly changing everything.

**4. Shown, not told**
- The changed lane or section lights up on the song, and the knob moves where it lives.
- Every change card gets Less, More and Undo, with words on them.
- Suggestions come only from moves the app can do. The model no longer writes them.

**5. Quicker and easier to discover**
- One quiet line above the field while typing: "Drums, softer". Hidden when unsure.
- Skip the model when keywords already cover the whole message; show each change as soon as it is ready. Target: under 1 s for plain requests, about 3 s for the rest.
- Progress says what is happening: "Finding the ending…".

**6. The wow: Three Ways**
- For a wish such as "make it feel like Lisbon at night", hear three directions: close, further and bold. Switch between them while the song plays, then keep one.
- Mix and sound only, so there is no wait for new notes. Uses the ready moves and Talk's existing listening mix.

Steps 1 to 3 repair, 4 and 5 polish, 6 is optional. Mock-ups of 4 to 6 come before their interface code.

## Left out, on purpose

- **Free conversation by the model.** It invented facts when tested. The app keeps supplying them.
- **A cloud model.** Needs a connection and Apple's approval, and breaks "Never uploaded".
- **Voice.** Worth trying later; no evidence yet that it beats typing here.

## Done means

- The conversation check passes at least 90% overall, and every "put it back" and "too much" case, with and without Apple Intelligence.
- Nothing outside the named part of the song changes.
- Works on Mac first (the judges' device), then iPad, iPhone and Duo, with VoiceOver and large text, in all the app's languages.
- Quick tests for every pull request. Interface and slow tests once, after step 5.

## Code

`Chat/SongChat.swift` (last action, routing), `Chat/ChatSort.swift` (new kinds), `Chat/ChatReply.swift` (`ChatChange` gains a section), `Chat/ChatApplier.swift`, `Chat/MoveBook.swift` (reasons), `Models/NoteEditing.swift`, `Views/Talk/TalkChangeCard.swift`.

## Sources

[NN/g, prompt controls](https://www.nngroup.com/articles/prompt-controls-genai/) · [NN/g, buttons and checkboxes](https://nngroup.com/articles/genui-buttons-and-checkboxes) · [MixAssist](https://arxiv.org/pdf/2507.06329) · [DAWZY](https://arxiv.org/html/2512.03289v1) · [Foo, Aslan and Mayer](https://doi.org/10.1145/3750069.3750140) · [Apple, generative AI guidelines](https://developer.apple.com/design/human-interface-guidelines/generative-ai) · [Apple, WWDC26 session 241](https://developer.apple.com/videos/play/wwdc2026/241/)
