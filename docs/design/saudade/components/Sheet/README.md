# Sheet
iPhone panels (Sound, Versions, Export, Track, Radio settings) are system sheets with medium and large detents.

- System sheet chrome (radius, grabber, glass on 26+). Content background `surface`.
- Title in the nav bar: `display-s` 17 Fraunces, centred; Done (plain, bold) on the right. No subtitle sentence.
- Content: value rows (Slider), SoundTile grid, segmented controls. 16 pt margins, 20 pt between sections, section heads `label` caps `ink-3`.
- Medium detent shows the first section complete; the song keeps playing and the transport stays visible above the sheet.

**SwiftUI:** `.sheet` with `.presentationDetents([.medium, .large])`, `.presentationBackgroundInteraction(.enabled(upThrough: .medium))` so the transport is usable, `NavigationStack` + `.toolbar` for Done. On Mac and iPad these are inspector tabs instead (`.inspector`).
