# Banner
Inline status at the top of the content (banner) and transient confirmations at the bottom (toast).

**Banner:** full-width under the band, 2 pt top rule in the status colour, `surface` ground, status glyph + one sentence + one action. Kinds: caution (generator offline), failure (generation failed), ready (only after a recovery: "Back online", auto-hides after 4 s). Never for the normal ready state; there is no "Generator ready" pill.

**Toast:** `ink` on `canvas` inverted capsule-ish (`radius-tile`), bottom centre, 4 s, one optional action ("Undo"). Used for Saved Song, Exported, Deleted. VoiceOver announces it (`AccessibilityNotification.Announcement`).

Colour is never the only cue: each status has its glyph (triangle, octagon, circle-check) and words.

**SwiftUI:** banner is a custom view in a `safeAreaInset(edge: .top)`; toast a custom overlay with `.transition(.move(edge: .bottom).combined(with: .opacity))` (opacity only under Reduce Motion). Haptic `.notification(.warning/.error/.success)`.

**Copy:** "Generator offline. Notes stay editable." · "Couldn't write the guitar. Try Again" · "Saved to Library. Open".
