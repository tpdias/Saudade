# SectionBar
A floating glass toolbar that appears above a selected section of one or more lanes.

**Consumer provides:** the selection (tracks, start, end) and handlers.

- Order: Cut · Copy · Paste · Duplicate · Delete | Loop | **Rewrite** (primary). Labels show on Mac at ≥ 1200 pt windows; icon-only below with tooltips. On iPhone it becomes a bottom toolbar while a selection exists.
- Height 36 (touch 44 per button), `radius-tile`, system glass (`.glassEffect()` on 26+, `.regularMaterial` before), `shadow-raised`.
- Appears with `dur-quick` `ease-out` fade + 4 pt rise; Reduce Motion: fade only.
- Positioned 8 pt above the selection's top edge, clamped to the stage; flips below if no room.

**SwiftUI:** `ControlGroup` in a custom overlay; each command also in the Edit menu with standard shortcuts (⌘X, ⌘C, ⌘V, ⌘D, ⌫, L for loop, R for rewrite).
