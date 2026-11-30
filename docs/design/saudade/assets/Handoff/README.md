# Handoff
Files for the Xcode project.

- `saudade-tokens.json`: every colour token in the app's existing `tokens.json` shape. Each entry maps an UpperCamel name to `light`, `dark`, `lightHighContrast` and `darkHighContrast` values (`hex`, optional `alpha`) plus a `role`. The file also carries spacing, radius, sizes (Mac, touch and phone), the font table with Dynamic Type anchors, motion and the two style themes. Generate one asset-catalog colorset per colour, using the high-contrast appearances, and mirror the rest in `Tokens.swift`.
