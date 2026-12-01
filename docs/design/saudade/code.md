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

## Shared components (`Views/Components`)

Built for the Library and New Project, and meant to be reused by the iPhone, Radio and Project
screens. Each is a plain `View` with a small init; the consumer adds context menus, extra
accessibility actions and navigation.

```swift
// ProjectCard: sleeve (four lanes on the project's stage), name, liner-note line.
LazyVGrid(columns: ProjectCard.columns, spacing: ProjectCard.rowSpacing) {   // 180–240 adaptive; 2 on iPhone
    ForEach(projects) { p in
        ProjectCard(project: p) { open(p) }
            .contextMenu { … }                                // Open, Rename…, Duplicate, Export…, Delete
    }
}
ProjectCard(project: p, trashDaysLeft: p.trashDaysLeft) { recover(p) }   // Recently Deleted
ProjectCard.meta(for: p)          // "LO-FI · 1:15 · 2 DAYS" (uppercased by .cardMeta())
ProjectSleeve(project: p)         // just the square thumbnail

// MoodCard: a ScenePreset with art, display-face name and "LO-FI · 72 BPM · A MIN".
MoodCard(mood: preset, isSelected: preset == chosen) { chosen = preset }   // 200 × 184
MoodCard(mood: preset, layout: .row) { … }                                  // iPhone list, full width × 96
MoodStrip(selected: chosen) { chosen = $0 }   // the five moods, horizontal, snapping (LibraryView.swift)

// SoundTile and the picker (BackgroundSoundPicker.swift).
BackgroundSoundPicker(background: $draft.background)     // 8 tiles + level slider
SoundTile(ambience: .rain, isSelected: sel == .rain) { sel = .rain }
BackgroundSoundSection(model: model)                     // "Sound" heading + picker, bound to a project

// EmptyState: illustration slot, display-m headline, one sentence, one action (+ an optional quiet one).
EmptyStateView(title: "No songs yet", message: "…",
               action: .init("Generate a Song") { … },
               secondaryAction: .init("Start Radio", glyph: .radio) { … })
EmptyStateView(title: "An empty take", glyph: .trackPiano, onStage: true)   // stage-ink text on the stage
// No `illustration:` / `glyph:` draws the record (RecordDisc) until the illustrated set ships.

// Banner and toast (StatusBanner.swift).
StatusBanner(.caution, "Generator offline. Notes stay editable.", action: .init("Restart") { … })
StatusBanner(.failure, Text(message), action: .init("Try Again") { … }) { detailView }
// Kinds: .caution, .failure, .ready (only after a recovery), .working (accent + spinner), .neutral (starting).
@State private var toast: Toast?
content.toast($toast)
toast = Toast("Moved to Recently Deleted", action: .init("Undo") { … })   // 4 s, announced, haptic

// Art.
SleeveArt(style: .bossa)          // square: band colour + record. Fallback sleeve for moods and songs.
RecordDisc(style: .lofi)          // the mark itself (also SaudadeMark)
SaudadeWordmark(style: .displayM) // "Saudade" in Fraunces
```

`SaudadeAction(title, glyph:, identifier:, perform:)` is the one button type behind EmptyState,
StatusBanner and Toast. The project banners in `Banner.swift` (`GeneratingBanner`,
`StartingBanner`, `OfflineBanner`, `GenerationErrorBanner`) are built on `StatusBanner`;
`GeneratorStatusPill` draws nothing when the generator is ready and only "Starting…" / "Offline"
otherwise. `StyleArt` (the old painted scenes) stays for Radio's cover until Radio moves to
`SleeveArt`.
