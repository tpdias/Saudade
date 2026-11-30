# EmptyState
What a view shows with nothing in it: an illustration from the asset set, a display-face headline, one sentence, one action. This is where the help text lives.

- Illustration 160 pt (iPhone 120) from the empty/waiting set (no text in images). Headline `display-m`; body `body` `ink-2`, max 320 pt; one primary button.
- Cases: empty Library ("No songs yet" · Generate a song / Start Radio), empty project ("An empty take" · Generate, or draw notes in the piano roll), empty search ("Nothing called “jazz”"), Recently Deleted empty, no versions, Radio off.
- In an empty project the stage still shows with its ruler and the four track tags, so the shape of the song is visible; the empty state sits centred on the stage in `stage-ink` / `stage-ink-2`.

**SwiftUI:** `ContentUnavailableView { Label { Text(...) } icon: { Image(...) } } description: { Text(...) } actions: { Button(...) }` with the headline font overridden.
