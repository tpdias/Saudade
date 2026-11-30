# Using the design system in code

The Saudade design system (`README.md` here) in SwiftUI, from `app/Sources/LofiBossa/DesignSystem`. Read the design README
for *when* to use each piece; this page lists *what* to call. Everything compiles on Mac, iPad
and iPhone.

| File | What's in it |
| --- | --- |
| `Tokens.swift` | Colour tokens in light, dark and both Increase Contrast appearances |
| `StyleTheme.swift` | `SaudadeStyle`, `\.saudadeStyle`, `.saudadeStyle(_:)` |
| `Typography.swift` | Fraunces, `SaudadeTextStyle`, `.saudadeFont(_:)` |
| `Metrics.swift` | Space, radius, size, stroke, shadow, motion, `SaudadePlatform` |
| `InstrumentShape.swift` | Shape cues and colours per `TrackID` |
| `ButtonStyles.swift` | Primary, secondary, plain, destructive, band capsule, play disc |
| `FocusRing.swift` | `.saudadeFocusRing(_:)` for custom views |
| `Legacy.swift` | **Deprecated** `LFB…` / `lfb…` names, aliased to the above. Don't use in new code. |

## Colour

Tokens are `Color` statics named after the CSS tokens in lowerCamel (`ink-2` → `.ink2`,
`on-lofi-accent` → `.onLofiAccent`), usable wherever a `ShapeStyle` or `Color` goes:

```swift
Text("Piano").foregroundStyle(.ink2)
VStack { … }.background(.canvas)
Divider().overlay(.hairline)
lane.background(.stage)               // dark in every appearance
```

- Chrome: `canvas`, `sidebar` (prefer the system sidebar material), `surface`, `surfaceSunk`,
  `hairline`, `controlStroke`, `ink`, `ink2`, `ink3`.
- Stage: `stage`, `stageBossa`, `stageLine`, `stageLineStrong`, `stageInk`, `stageInk2`, `playhead`.
- Tracks: `trackPiano` … `trackVibes` on the stage, `trackPianoInk` … `trackVibesInk` in chrome.
  Or per track: `track.stageColor`, `track.inkColor`.
- Status: `statusReady`, `statusCaution`, `statusFailure`, `statusLive`. Always with a glyph and words.
- Focus: `focus`, `focusStage` (use `.saudadeFocusRing` rather than drawing it yourself).
- Fixed-style colours (`lofiBand`, `bossaAccent`, …) are for places that show a specific style,
  such as the style picker. Everywhere else read the style from the environment.

Each token's four values are in `SaudadeColorToken.<name>.value`
(`.resolved(in: .darkHighContrast)`); `SaudadeTokenTests` checks them against
`saudade-tokens.json`. To change a colour, change the JSON, then the table in `Tokens.swift`.

## Style themes

```swift
ProjectScreen(model: model)
    .saudadeStyle(model.project.style)    // MusicStyle? or SaudadeStyle; also sets .tint

@Environment(\.saudadeStyle) private var style
band.background(style.band)
Text(meta).saudadeFont(.meta).foregroundStyle(style.bandInk2)
Text(title).saudadeFont(.displayXL).foregroundStyle(style.bandInk)
```

`style.band`, `.bandInk`, `.bandInk2`, `.accent`, `.onAccent`, `.glow`, `.onGlow`, `.wash`,
`.stage`, plus `.bandAction` / `.onBandAction` (the glow capsule, which turns into the Bossa accent
on the light-mode sun band) and `.transport` (the stage one step darker).
`style.token(.accent)` gives the token behind a role. Without a project the style is Lo-Fi.

## Type

```swift
Text(song.title).saudadeFont(.displayXL)   // font + tracking + case + line height, Dynamic Type on iOS
Text(time).saudadeFont(.timecode)
.font(.saudade(.readout))                  // just the Font, at the default Dynamic Type size
```

Styles: `displayXL`, `displayL`, `displayM`, `displayS` (Fraunces, SOFT 50, optical size per
style), `headline`, `body`, `label`, `caption` (SF Pro; on iOS the system text styles),
`timecode`, `meta` (uppercase, +0.06 em), `readout`, `ruler` (SF Mono, tabular digits). Mac
sizes are fixed. Hide the ruler when `!SaudadeTextStyle.showsRuler(at: dynamicTypeSize)`.
Fraunces is registered on first use from the app bundle; if it is missing (`swift run`) the
display styles fall back to the system serif. Display type is for titles only, never controls.

## Space, size, radius, stroke, shadow, motion

```swift
.padding(.horizontal, SaudadeSpace.contentInset)        // 28 Mac/iPad, 16 iPhone
.frame(height: SaudadeSize.band)                        // 196; SaudadeSize.Phone.band 148
.frame(width: SaudadeSize.playDisc(), height: SaudadeSize.playDisc())   // per platform
RoundedRectangle(cornerRadius: SaudadeRadius.card)
.saudadeShadow(.raised, cornerRadius: SaudadeRadius.card)   // border under Increase Contrast
withAnimation(SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion)) { … }
```

- `SaudadeSpace.s2 … s48`; `SaudadeRadius.note/sleeve/control/tile/card` (use `Capsule()` only
  for band actions and the play disc).
- `SaudadeSize` holds the Mac values, `SaudadeSize.Touch` iPad, `SaudadeSize.Phone` iPhone, and
  `controlHeight()`, `playDisc()`, `transportHeight()`, `sleeveSize()`, `bandHeight()`,
  `noteThickness()`, `hitTarget()` pick for `SaudadePlatform.current`.
- `SaudadeStroke.hairline/control/playhead/focus/focusOffset/icon`.
- `SaudadeMotion.tap/quick/move/theme/noteRelease/writePulse` (seconds), `standard(_:)`,
  `easeOut(_:)`, `linear(_:)`, `press`, `moveAnimation`, `themeAnimation`, and
  `animation(_:reduceMotion:)`, which returns nil (an instant swap) under Reduce Motion.

## Instruments

```swift
HStack(spacing: SaudadeSpace.s4) { TrackShapeCue(track: .bass); Text("Bass") }
InstrumentShape(.drums).fill(TrackID.drums.stageColor)
```

`track.shapeCue` is square, triangle, circle, diamond, bar, chevron or ring. The shape goes
beside the name in every track tag, legend and menu.

## Buttons and focus

```swift
Button("Generate") { … }.buttonStyle(.saudadePrimary)
Button("Cancel") { … }.buttonStyle(.saudadeSecondary)
Button("Show All") { … }.buttonStyle(.saudadePlain)
Button("Delete", role: .destructive) { … }.buttonStyle(.saudadeDestructive)
Button("Generate New Take") { … }.buttonStyle(.saudadeBand(primary: true))   // on the band
Button("Extend") { … }.buttonStyle(.saudadeBand())
Button { … } label: { Image(systemName: "play.fill") }.buttonStyle(.saudadePlayDisc)
SaudadeButtonStyle(kind: .primary, isBusy: model.isGenerating)  // pulsing glow while working
```

Sizes follow the platform (28/36/44 pt) and `.controlSize(.small/.large)`. All styles draw the
Saudade focus ring and turn off the system one. For custom focusable views:

```swift
tile.focusable().focused($isFocused).focusEffectDisabled()
    .saudadeFocusRing(isFocused, cornerRadius: SaudadeRadius.tile)        // chrome
lane.saudadeFocusRing(isFocused, in: Rectangle(), onStage: true)         // on the stage or band
```

## Moving off the old names

`Legacy.swift` maps every old name onto the new tokens so current screens already show the new
palette. When a screen is redesigned, replace its `lfb…` colours, `LFBSpace`/`LFBRadius`/
`LFBSize`, `.lfb…` fonts, `\.lfbTheme`, `LFBPrimaryButtonStyle`/`LFBChipStyle`/
`LFBIconButtonStyle` and `lfbDepth`, and delete what's no longer used. Two aliases are only
approximate: `Color.lfbAccent` (and `lfbAccentWash`, `lfbOnAccent`, `lfbAccentText`) is always
the Lo-Fi accent, and `Color.lfbPiano` etc. are the stage colours, which are low-contrast on the
light canvas.
