# ProjectCard
A project in the Library grid: its sleeve (a four-lane thumbnail on the stage), name and liner-note line. The card is the sleeve; there is no frame until hover.

**Consumer provides:** project (name, style, length, modified date, lanes summary), selection state, menu handlers.

- Grid: adaptive columns, min 180 max 240 (iPhone 2 columns), gap `space-24` (iPhone 12).
- Art: square, `radius-sleeve`, stage ground of the project's style with the four lanes drawn small (thumbnail rendered once, cached).
- Name `headline`; meta `meta`-style 11 pt caps in `ink-3`: "LO-FI · 1:15 · 2 DAYS".
- Hover: `surface` frame `radius-card` + `shadow-raised` appears (`dur-quick`). Selected: `wash` + 2 pt `accent` ring. Focus: `focus` ring. Pressed: 0.97.
- Context menu: Open, Rename, Duplicate, Export…, Delete. Recently Deleted cards show days left instead of the date and offer Recover / Delete Now.

**SwiftUI:** `LazyVGrid(columns: [GridItem(.adaptive(minimum: 180, maximum: 240))])`, each a `Button` with `.contextMenu`, `.draggable` for export; `.focusable()` with `.focusEffectDisabled()` replaced by the custom ring.
