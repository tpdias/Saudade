import SwiftUI

/// The Radio screen on the Mac, iPad and iPhone (docs/design/saudade/README.md, "Radio"): the
/// StyleBand at hero size, the song's four lanes on the dark stage scrolling past a fixed
/// playhead, and the transport with Next / Save / Turn Off. Wide windows show the settings
/// (mood, style, background sound, budget) beside the player; narrow ones open them as a sheet.
/// The unfolded Duo uses `DuoRadioView`, the player and settings on facing pages.
struct RadioView: View {
    let station: RadioStation
    /// `--radio-settings` opens the settings sheet at launch (screenshots, UI tests).
    @State private var showSettings = CommandLine.arguments.contains("--radio-settings")

    /// Below this width the settings move into a sheet.
    static let wideWidth: CGFloat = 820

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= Self.wideWidth
            HStack(spacing: 0) {
                ScrollView {
                    RadioPlayerPanel(station: station, compact: geo.size.width < 520)
                        .frame(minHeight: geo.size.height)   // the stage takes the spare height
                }
                .scrollBounceBehavior(.basedOnSize)
                if wide {
                    Divider().overlay(Color.hairline)
                    ScrollView {
                        RadioSettingsPanel(station: station)
                            .padding(SaudadeSpace.s16)
                    }
                    .frame(width: SaudadePlatform.current == .mac ? SaudadeSize.inspector : SaudadeSize.Touch.inspector)
                    .background(Color.surface)
                }
            }
            .toolbar {
                if !wide {
                    ToolbarItem(placement: .primaryAction) {
                        Button { showSettings = true } label: { Label("Radio Settings", systemImage: "slider.horizontal.3") }
                            .accessibilityIdentifier("radio-settings")
                    }
                }
            }
        }
        .background(Color.canvas)
        .navigationTitle("Radio")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                ScrollView { RadioSettingsPanel(station: station).padding(SaudadeSpace.contentInset) }
                    .background(Color.surface)
                    .navigationTitle("Radio Settings")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showSettings = false } }
                    }
            }
            .radioStyle(station)
            #if os(iOS)
            .presentationDetents([.medium, .large])
            #else
            .frame(minWidth: 420, minHeight: 560)
            #endif
        }
        .radioStyle(station)
    }
}

extension RadioStation {
    /// The style on screen: the playing song's, or the one the next song will take.
    var shownStyle: MusicStyle { currentSong?.style ?? settings.style }

    /// Playing, or playing a filler while the next bars are written.
    var isSounding: Bool { state == .playing || state == .fallingBehind }
}

extension View {
    /// The station's style theme (Lo-Fi night or Bossa Nova day) for everything below.
    func radioStyle(_ station: RadioStation) -> some View {
        saudadeStyle(station.shownStyle)
    }
}

// MARK: - Player

/// The hero band, the stage, the transport and the "saved" note.
struct RadioPlayerPanel: View {
    let station: RadioStation
    var compact = false

    @Environment(AppSession.self) private var session
    @Environment(\.saudadeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var saved: Project?

    var body: some View {
        VStack(spacing: 0) {
            RadioHeroBand(station: station, compact: compact)
                .fixedSize(horizontal: false, vertical: true)   // the stage, not the band, takes spare height
            RadioLanes(station: station, compact: compact)
                .frame(maxHeight: .infinity)
            RadioTransport(station: station, compact: compact, isSaved: isSaved, save: save)
                .fixedSize(horizontal: false, vertical: true)
            if let saved { savedNote(saved) }
        }
        .animation(SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion), value: saved?.id)
        .animation(SaudadeMotion.animation(SaudadeMotion.themeAnimation, reduceMotion: reduceMotion), value: station.shownStyle)
        .onChange(of: station.currentSong?.id) { old, new in
            guard old != nil, let new, let song = station.currentSong, song.id == new else { return }
            AccessibilityNotification.Announcement(L("Now playing \(song.title)")).post()
        }
    }

    private var isSaved: Bool { saved != nil && saved?.name == station.songToSave?.title }

    private func save() {
        guard let project = session.saveRadioSong() else { return }
        saved = project
        AccessibilityNotification.Announcement(L("Saved \(project.name) to your library")).post()
        Task {
            try? await Task.sleep(for: .seconds(6))
            if saved?.id == project.id { saved = nil }
        }
    }

    private func savedNote(_ project: Project) -> some View {
        HStack(spacing: SaudadeSpace.s8) {
            Image(systemName: "checkmark.circle").foregroundStyle(Color.statusReady)
            Text("Saved “\(project.name)”").saudadeFont(.body).foregroundStyle(Color.ink)
                .lineLimit(2)
            Spacer(minLength: SaudadeSpace.s8)
            Button("Open") {
                station.pause()
                session.open(project)
            }
            .buttonStyle(.saudadeSecondary)
            .controlSize(.small)
            .accessibilityIdentifier("radio-open-saved")
        }
        .padding(.horizontal, SaudadeSpace.contentInset)
        .padding(.vertical, SaudadeSpace.s12)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline) }
        .transition(.opacity)
    }
}

// MARK: Hero band

/// The StyleBand at hero size: sleeve 240, the On Air line, the liner-note line and the title.
struct RadioHeroBand: View {
    let station: RadioStation
    var compact = false
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        let layout = compact
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: SaudadeSpace.s20))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: SaudadeSpace.s28))
        layout {
            RadioSleeve(style: station.shownStyle)
                .frame(width: compact ? 168 : SaudadeSize.sleeveHero, height: compact ? 168 : SaudadeSize.sleeveHero)
                .saudadeShadow(.sleeve, cornerRadius: SaudadeRadius.sleeve)
            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                RadioOnAir(state: station.state)
                Spacer(minLength: 0)
                Text(meta)
                    .saudadeFont(.meta)
                    .foregroundStyle(style.bandInk2)
                    .lineLimit(2)
                Text(title)
                    .saudadeFont(.displayL)
                    .foregroundStyle(style.bandInk)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .accessibilityIdentifier("radio-title")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(SaudadeSpace.contentInset)
        .padding(.top, compact ? 0 : SaudadeSpace.s8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(style.band)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// "Rainy study · 3", never broken at the dot.
    private var title: String {
        (station.currentSong?.title ?? station.settings.mood.name).replacingOccurrences(of: " · ", with: "\u{00A0}·\u{00A0}")
    }

    /// KEY · BPM · STYLE, the liner-note line.
    private var meta: String {
        if let song = station.currentSong {
            return "\(song.key) · \(Int(song.tempo)) BPM · \(song.style.title)"
        }
        let mood = station.settings.mood
        return "\(mood.key) · \(Int(mood.tempo)) BPM · \(station.settings.style.title)"
    }
}

/// On Air (the only use of `status-live`), Tuning in, Paused, Catching up. Nothing while off.
struct RadioOnAir: View {
    let state: RadioStation.State
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        HStack(spacing: SaudadeSpace.s8) {
            switch state {
            case .idle:
                Glyph(.radio, line: style.bandInk2, accent: style.bandInk2)
                    .font(.system(size: 16))
            case .tuningIn:
                ProgressView().controlSize(.small).tint(style.bandInk)
            case .playing, .fallingBehind:
                Circle().fill(Color.statusLive).frame(width: 8, height: 8)
            case .paused:
                Image(systemName: "pause").font(.system(size: 11, weight: .bold))
            }
            Text(label).saudadeFont(.meta)
        }
        .foregroundStyle(style.bandInk)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("radio-on-air")
    }

    private var label: String {
        switch state {
        case .idle: L("Radio")
        case .tuningIn: L("Tuning in")
        case .playing: L("On Air")
        case .fallingBehind: L("Catching up")
        case .paused: L("Paused")
        }
    }
}

// MARK: Transport

/// Play disc, Next, the quiet buffer readout, Save and Turn Off, on the stage one step darker.
struct RadioTransport: View {
    let station: RadioStation
    var compact = false
    let isSaved: Bool
    let save: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        Group {
            if compact {
                VStack(spacing: SaudadeSpace.s12) {
                    HStack(spacing: 0) {
                        saveButton
                        Spacer(minLength: SaudadeSpace.s16)
                        playButton
                        Spacer(minLength: SaudadeSpace.s16)
                        nextButton
                    }
                    .padding(.horizontal, SaudadeSpace.s20)
                    HStack(spacing: SaudadeSpace.s12) {
                        statusText
                        Spacer(minLength: 0)
                        offButton
                    }
                }
            } else {
                HStack(spacing: SaudadeSpace.s12) {
                    playButton
                    nextButton
                    statusText.padding(.leading, SaudadeSpace.s8).layoutPriority(1)
                    Spacer(minLength: SaudadeSpace.s12)
                    saveButton
                    offButton
                }
            }
        }
        .padding(.horizontal, SaudadeSpace.contentInset)
        .padding(.vertical, SaudadeSpace.s12)
        .frame(minHeight: SaudadeSize.transportHeight())
        .background(style.transport)
        .environment(\.colorScheme, .dark)   // the transport is the end of the stage: dark in every appearance
    }

    private var playButton: some View {
        Button(action: session.toggleRadio) {
            Group {
                if station.state == .tuningIn {
                    ProgressView().controlSize(.small).tint(style.onGlow)
                } else {
                    Image(systemName: station.isSounding ? "pause.fill" : "play.fill")
                }
            }
        }
        .buttonStyle(.saudadePlayDisc)
        .keyboardShortcut(.space, modifiers: [])
        .accessibilityLabel(station.isSounding || station.state == .tuningIn ? L("Pause") : L("Play"))
        .accessibilityIdentifier("radio-play")
    }

    private var nextButton: some View {
        Button { Task { await station.skip() } } label: {
            Image(systemName: "forward.end")
        }
        .buttonStyle(RadioStageButtonStyle())
        .disabled(station.currentSong == nil || station.state == .tuningIn)
        .keyboardShortcut(.rightArrow, modifiers: .command)
        .accessibilityLabel("Next")
        .accessibilityHint("Starts a new song now")
        .help("Next song")
        .accessibilityIdentifier("radio-skip")
    }

    private var saveButton: some View {
        Button(action: save) {
            Label(isSaved ? L("Saved") : L("Save"), systemImage: isSaved ? "bookmark.fill" : "bookmark")
        }
        .buttonStyle(RadioStageButtonStyle(showsTitle: true))
        .fixedSize()
        .disabled(station.currentSong == nil)
        .accessibilityLabel("Save Song")
        .accessibilityHint("Keeps this song in your library, to edit and export")
        .accessibilityIdentifier("radio-save")
    }

    @ViewBuilder private var offButton: some View {
        if station.isOn {
            Button { station.stop() } label: {
                Label("Turn Off", systemImage: "power")
            }
            .buttonStyle(RadioStageButtonStyle(showsTitle: true))
            .fixedSize()
            .accessibilityHint("Stops the Radio and frees its memory")
            .accessibilityIdentifier("radio-off")
        }
    }

    /// Quiet when all is well: how far ahead the station has written, in mono.
    private var statusText: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(status)
                .saudadeFont(.readout)
                .foregroundStyle(Color.stageInk2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityIdentifier("radio-status")
            if let error = station.lastError, station.state == .tuningIn || station.state == .fallingBehind {
                Label(error, systemImage: "exclamationmark.triangle")
                    .saudadeFont(.caption)
                    .foregroundStyle(Color.stageInk2)
                    .lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var status: String {
        let ahead = formatTimecode(station.secondsAhead)
        switch station.state {
        case .idle:
            if case .offline = session.generator.currentStatus { return session.generator.currentStatus.label }
            return L("Off")
        case .tuningIn: return L("Writing…")
        case .playing: return L("Writing ahead · \(ahead) ready")
        case .paused: return L("\(ahead) ready")
        case .fallingBehind: return L("Writing…")
        }
    }
}

/// Icon (and optional title) buttons on the dark transport: `stage-ink-2`, brighter when pressed
/// or hovered, 32 pt on the Mac and 44 pt on touch.
struct RadioStageButtonStyle: ButtonStyle {
    var showsTitle = false

    func makeBody(configuration: Configuration) -> some View {
        StageButtonBody(configuration: configuration, showsTitle: showsTitle)
    }

    private struct StageButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let showsTitle: Bool
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovered = false

        var body: some View {
            let side: CGFloat = SaudadePlatform.current.isTouch ? SaudadeSize.Touch.hit : 32
            let shape = RoundedRectangle(cornerRadius: SaudadeRadius.control, style: .continuous)
            Group {
                if showsTitle {
                    configuration.label.labelStyle(.titleAndIcon)
                        .saudadeFont(.label)
                        .padding(.horizontal, SaudadeSpace.s12)
                } else {
                    configuration.label.labelStyle(.iconOnly)
                        .font(.system(size: 17, weight: .regular))
                        .frame(width: side)
                }
            }
            .lineLimit(1)
            .foregroundStyle(!isEnabled ? Color.stageInk2.opacity(0.45)
                             : configuration.isPressed || isHovered ? Color.stageInk : .stageInk2)
            .frame(minHeight: side)
            .background(shape.fill(Color.stageInk.opacity(configuration.isPressed ? 0.16 : isHovered ? 0.08 : 0)))
            .contentShape(shape)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(SaudadeMotion.animation(SaudadeMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
            .saudadeFocusRing(isFocused, in: shape, onStage: true)
            .focusEffectDisabled()
            .onHover { isHovered = $0 }
        }
    }
}

// MARK: - Lanes

/// The current song's four tracks on the dark stage, scrolling past a fixed playhead at 40% of
/// the width. Under Reduce Motion the lanes page every 4 bars and the playhead walks across the
/// page instead.
struct RadioLanes: View {
    let station: RadioStation
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.saudadeStyle) private var style

    /// Where the playhead stands, as a share of the width.
    static let playheadShare = 0.4

    var body: some View {
        let laneHeight: CGFloat = compact ? 56 : SaudadePlatform.current.isTouch ? 76 : 68
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : 1.0 / 30, paused: station.state != .playing)) { _ in
            let song = station.currentSong
            let position = station.songPosition() ?? 0
            let view = RadioLaneWindow(position: position, tempo: song?.tempo ?? 80,
                                       seconds: compact ? 10 : 14, paged: reduceMotion)
            VStack(spacing: 0) {
                ForEach(Array(TrackID.core.enumerated()), id: \.element) { index, id in
                    let notes = song?.snapshot.track(id).notes ?? []
                    RadioLane(track: id, notes: notes, view: view, position: position,
                              tempo: song?.tempo, outlined: contrast == .increased)
                        .frame(minHeight: laneHeight, maxHeight: laneHeight * 2)
                        .overlay(alignment: .top) {
                            if index > 0 { Rectangle().fill(Color.stageLine).frame(height: SaudadeStroke.hairline) }
                        }
                        .accessibilityElement()
                        .accessibilityLabel(Text("\(id.title), \(notes.count) notes"))
                }
            }
            .overlay {
                GeometryReader { geo in
                    let x = view.playheadShare * geo.size.width
                    Rectangle()
                        .fill(Color.playhead)
                        .frame(width: SaudadeStroke.playhead)
                        .shadow(color: style.glow.opacity(contrast == .increased ? 0 : 0.9), radius: 5)
                        .offset(x: x - SaudadeStroke.playhead / 2)
                }
                .allowsHitTesting(false)
                .opacity(song == nil ? 0 : 1)
                .accessibilityHidden(true)
            }
        }
        .padding(.vertical, SaudadeSpace.s8)
        .frame(maxHeight: .infinity)
        .background(style.stage)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tracks")
    }
}

/// The span of song time the lanes show, and where the playhead stands in it.
struct RadioLaneWindow: Equatable {
    var start: Double
    var seconds: Double
    var playheadShare: Double

    /// Scrolling: the playhead fixed at 40%. Paged (Reduce Motion): pages of 4 bars.
    init(position: Double, tempo: Double, seconds: Double, paged: Bool) {
        if paged {
            let page = 4 * 4 * 60 / max(tempo, 1)
            let index = (max(position, 0) / page).rounded(.down)
            start = index * page
            self.seconds = page
            playheadShare = (position - start) / page
        } else {
            start = position - RadioLanes.playheadShare * seconds
            self.seconds = seconds
            playheadShare = RadioLanes.playheadShare
        }
    }

    func x(_ time: Double, width: CGFloat) -> CGFloat { CGFloat((time - start) / seconds) * width }
}

/// One lane: bar lines and the track's notes. Heard notes at full strength, those still to
/// come at 62%, notes under the playhead with a halo. The track's shape and name sit top left.
struct RadioLane: View {
    let track: TrackID
    let notes: [Note]
    let view: RadioLaneWindow
    let position: Double
    let tempo: Double?
    var outlined = false

    var body: some View {
        Canvas { ctx, size in
            let width = size.width
            // Bar lines, every fourth one stronger.
            if let tempo, tempo > 0 {
                let bar = 4 * 60 / tempo
                var n = (view.start / bar).rounded(.down)
                while n * bar <= view.start + view.seconds {
                    let x = view.x(n * bar, width: width)
                    if x >= 0 {
                        let strong = Int(n) % 4 == 0
                        ctx.fill(Path(CGRect(x: x, y: 0, width: SaudadeStroke.hairline, height: size.height)),
                                 with: .color(strong ? .stageLineStrong : .stageLine))
                    }
                    n += 1
                }
            }
            guard !notes.isEmpty else { return }
            let thickness = SaudadeSize.noteThickness()
            let pitches = notes.map(\.pitch)
            let lo = pitches.min() ?? 0, hi = pitches.max() ?? 0
            let span = Double(max(hi - lo, 11))
            let top: CGFloat = 22, bottom: CGFloat = 8
            let color = track.stageColor
            for note in notes {
                let x = view.x(note.start, width: width)
                let w = max(view.x(note.start + note.duration, width: width) - x, 3)
                guard x + w >= 0, x <= width else { continue }
                let t = 1 - Double(note.pitch - lo) / span
                let y = top + CGFloat(t) * (size.height - top - bottom - thickness)
                let rect = CGRect(x: x, y: y, width: w, height: thickness)
                let velocity = 0.55 + 0.45 * Double(min(max(note.velocity, 1), 127)) / 127
                let sounding = note.start <= position && position < note.start + note.duration
                let ahead = note.start > position
                if sounding {
                    ctx.fill(Path(roundedRect: rect.insetBy(dx: -4, dy: -4), cornerRadius: SaudadeRadius.note + 4),
                             with: .color(color.opacity(0.3)))
                }
                let path = Path(roundedRect: rect, cornerRadius: SaudadeRadius.note)
                ctx.fill(path, with: .color(color.opacity(velocity * (ahead ? 0.62 : 1))))
                if outlined { ctx.stroke(path, with: .color(Color.stageInk.opacity(0.3)), lineWidth: 1) }
            }
        }
        .overlay(alignment: .topLeading) {
            HStack(spacing: SaudadeSpace.s4) {
                TrackShapeCue(track: track, onStage: true, size: 7)
                Text(track.title).saudadeFont(.caption).foregroundStyle(Color.stageInk2)
            }
            .padding(.leading, SaudadeSpace.contentInset)
            .padding(.top, SaudadeSpace.s4)
            .accessibilityHidden(true)
        }
        .clipped()
    }
}

// MARK: - Sleeve

/// The Radio's sleeve, drawn in code: a dark record with faint grooves on the style's stage,
/// a glow ring for a label and the four note bars in the track colours (the app icon's disc).
/// Also the lock-screen artwork.
struct RadioSleeve: View {
    let style: MusicStyle

    var body: some View {
        let theme = SaudadeStyle(style)
        Canvas { ctx, size in
            let side = min(size.width, size.height)
            let rect = CGRect(origin: .zero, size: size)
            ctx.fill(Path(roundedRect: rect, cornerRadius: SaudadeRadius.sleeve), with: .color(theme.stage))
            // A faint wash of the band from the top corner, so Lo-Fi and Bossa sleeves differ at a glance.
            ctx.fill(Path(roundedRect: rect, cornerRadius: SaudadeRadius.sleeve),
                     with: .linearGradient(Gradient(colors: [theme.glow.opacity(0.28), .clear]),
                                           startPoint: .zero, endPoint: CGPoint(x: size.width * 0.7, y: size.height)))
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            func circle(_ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
            }
            let disc = side * 0.42
            ctx.fill(circle(disc), with: .color(Color(red: 0.04, green: 0.035, blue: 0.07)))
            var r = disc - side * 0.04
            while r > side * 0.17 {
                ctx.stroke(circle(r), with: .color(.white.opacity(0.07)), lineWidth: max(side / 240, 0.5))
                r -= side * 0.035
            }
            let label = side * 0.15
            ctx.fill(circle(label), with: .color(theme.glow))
            ctx.fill(circle(label - max(side * 0.02, 1.5)), with: .color(Color(red: 0.06, green: 0.05, blue: 0.1)))
            let heights: [CGFloat] = [0.5, 0.9, 0.38, 0.7]
            let barW = side * 0.022, gap = side * 0.014
            let total = 4 * barW + 3 * gap
            for (i, track) in TrackID.core.enumerated() {
                let h = label * 1.1 * heights[i]
                let bar = CGRect(x: center.x - total / 2 + CGFloat(i) * (barW + gap), y: center.y - h / 2, width: barW, height: h)
                ctx.fill(Path(roundedRect: bar, cornerRadius: barW / 2), with: .color(track.stageColor))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.sleeve))
        .accessibilityHidden(true)
    }
}

// MARK: - Settings

/// Mood, style, background sound and budget. Mood and style shape the next song; the background
/// changes at once.
struct RadioSettingsPanel: View {
    @Bindable var station: RadioStation
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s20) {
            section("Mood") {
                VStack(spacing: SaudadeSpace.s8) {
                    ForEach(ScenePreset.all) { mood in
                        RadioMoodRow(mood: mood, isSelected: station.settings.mood == mood) { chosen in
                            withAnimation(.snappy) { station.settings.choose(chosen) }
                        }
                    }
                }
            }
            .accessibilityHint("New songs take this mood. Choose Next to hear it now.")
            section("Style") {
                Picker("Style", selection: settings.style) {
                    ForEach(MusicStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("radio-style")
            }
            section("Background") {
                BackgroundSoundPicker(background: settings.background,
                                      minimumTileWidth: SaudadePlatform.current.isTouch ? 84 : 72)
            }
            section("Budget") {
                VStack(spacing: 0) {
                    ForEach(RadioBudget.allCases) { budget in
                        if budget != RadioBudget.allCases.first {
                            Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline)
                        }
                        budgetRow(budget)
                    }
                }
                if station.isOn, station.pacing.budget != station.settings.budget {
                    Label("Running at \(station.pacing.budget.title)", systemImage: "thermometer.medium")
                        .saudadeFont(.caption).foregroundStyle(Color.ink2)
                        .help("The device is warm or in Low Power Mode")
                        .accessibilityHint("The device is warm or in Low Power Mode")
                }
            }
        }
        .onChange(of: station.settings) { _, new in new.save() }
    }

    private var settings: Binding<RadioSettings> { $station.settings }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
            Text(title).saudadeFont(.headline).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func budgetRow(_ budget: RadioBudget) -> some View {
        let isOn = station.settings.budget == budget
        return Button {
            station.settings.budget = budget
        } label: {
            HStack(spacing: SaudadeSpace.s12) {
                Glyph(budget.glyph, line: isOn ? style.accent : .ink2, accent: style.accent)
                    .font(.system(size: 20))
                    .frame(width: 24)
                Text(budget.title).saudadeFont(.body).foregroundStyle(Color.ink)
                Spacer(minLength: SaudadeSpace.s8)
                Text(budget.ahead).saudadeFont(.readout).foregroundStyle(Color.ink2)
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(style.accent)
                    .opacity(isOn ? 1 : 0)
            }
            .frame(minHeight: SaudadeSize.hitTarget())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(budget.caption)
        .accessibilityHint(budget.caption)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("radio-budget-\(budget.rawValue)")
    }
}

/// A mood in the list variant of MoodCard: the style band with the mood's glyph standing in for
/// its art, the name in the display face and its recipe in mono. Selected: accent ring and check.
struct RadioMoodRow: View {
    let mood: ScenePreset
    let isSelected: Bool
    let choose: (ScenePreset) -> Void
    @Environment(\.saudadeStyle) private var style
    @Environment(\.colorSchemeContrast) private var contrast
    @FocusState private var isFocused: Bool
    @State private var isHovered = false

    /// "A MIN", the compact key of the liner-note line.
    private var compactKey: String {
        mood.key.replacingOccurrences(of: "minor", with: "min").replacingOccurrences(of: "major", with: "maj")
    }

    var body: some View {
        let theme = SaudadeStyle(mood.style)
        let shape = RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous)
        Button { choose(mood) } label: {
            HStack(spacing: SaudadeSpace.s12) {
                ZStack {
                    RoundedRectangle(cornerRadius: SaudadeRadius.sleeve).fill(theme.band)
                    Glyph(mood.glyph, line: theme.bandInk, accent: theme.bandAction)
                        .font(.system(size: 24))
                }
                .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: SaudadeSpace.s2) {
                    Text(LocalizedStringKey(mood.name)).saudadeFont(.displayS).foregroundStyle(Color.ink)
                    Text("\(mood.style.title) · \(Int(mood.tempo)) BPM · \(compactKey)")
                        .saudadeFont(.meta).foregroundStyle(Color.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(style.onAccent, style.accent)
                }
            }
            .padding(SaudadeSpace.s8)
            .padding(.trailing, SaudadeSpace.s4)
            .background(shape.fill(Color.surface))
            .overlay(shape.strokeBorder(isSelected ? style.accent : Color.hairline,
                                        lineWidth: isSelected ? 2 : SaudadeStroke.hairline))
            .contentShape(shape)
            .background { if isHovered { shape.fill(Color.surface).saudadeShadow(.raised, in: shape) } }
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .focusEffectDisabled()
        .saudadeFocusRing(isFocused, in: shape)
        .onHover { isHovered = $0 }
        .accessibilityLabel(Text("\(mood.name), \(mood.style.title), \(Int(mood.tempo)) BPM, \(mood.key)"))
        .accessibilityHint(LocalizedStringKey(mood.blurb))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("radio-mood-\(mood.id)")
    }
}

extension RadioBudget {
    var title: String {
        switch self {
        case .eco: L("Eco")
        case .balanced: L("Balanced")
        case .fast: L("Fast")
        }
    }

    /// How far ahead it writes, as a readout.
    var ahead: String { formatTimecode(aheadSeconds) }

    var caption: String {
        switch self {
        case .eco: L("Least battery and heat. Writes 45 s ahead, resting most of the time.")
        case .balanced: L("Writes a minute and a half ahead, resting between steps.")
        case .fast: L("Writes 3 minutes ahead at full speed. Best when plugged in.")
        }
    }
}

// MARK: - Entry points

/// The Radio row in the Mac / iPad sidebar, with a moving glyph and the On Air dot while it plays.
struct RadioSidebarLabel: View {
    @Environment(AppSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let playing = session.radioIfCreated?.isSounding ?? false
        Label {
            HStack(spacing: SaudadeSpace.s8) {
                Text("Radio")
                if playing {
                    Spacer(minLength: 0)
                    Circle().fill(Color.statusLive).frame(width: 7, height: 7).accessibilityHidden(true)
                }
            }
        } icon: {
            Image(saudade: .radio)
                .symbolRenderingMode(.hierarchical)
                .symbolEffect(.variableColor.iterative, options: .repeating, isActive: playing && !reduceMotion)
        }
        .accessibilityValue(playing ? L("On Air") : "")
        .accessibilityIdentifier("sidebar-radio")
    }
}

/// The Radio card at the top of the iPhone and Duo libraries: opens the Radio, and while it is
/// on shows the song with a play / pause disc.
struct RadioLibraryCard: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        let station = session.radioIfCreated
        let isOn = station?.isOn ?? false
        let style = station?.shownStyle ?? .lofi
        let theme = SaudadeStyle(style)
        let shape = RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous)
        HStack(spacing: SaudadeSpace.s12) {
            Button(action: session.openRadio) {
                HStack(spacing: SaudadeSpace.s12) {
                    RadioSleeve(style: style)
                        .frame(width: 56, height: 56)
                        .saudadeShadow(.sleeve, cornerRadius: SaudadeRadius.sleeve)
                    VStack(alignment: .leading, spacing: SaudadeSpace.s2) {
                        HStack(spacing: SaudadeSpace.s4) {
                            if station?.isSounding == true {
                                Circle().fill(Color.statusLive).frame(width: 7, height: 7)
                            }
                            Text(station?.isSounding == true ? L("On Air") : L("Radio"))
                                .saudadeFont(.meta).foregroundStyle(Color.ink2)
                        }
                        Text(isOn ? (station?.currentSong?.title ?? L("Tuning in…")) : (station?.settings.mood.name ?? L("Radio")))
                            .saudadeFont(.displayS).foregroundStyle(Color.ink)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if !isOn { Image(systemName: "chevron.right").foregroundStyle(Color.ink3) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Endless music, written as you listen")
            .accessibilityIdentifier("library-radio")
            if isOn, let station {
                let playing = station.isSounding || station.state == .tuningIn
                Button(action: session.toggleRadio) {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.onGlow)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(theme.glow))
                        .frame(width: SaudadeSize.hitTarget(), height: SaudadeSize.hitTarget())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(playing ? L("Pause Radio") : L("Play Radio"))
            }
        }
        .padding(SaudadeSpace.s12)
        .background(shape.fill(Color.surface))
        .overlay(shape.strokeBorder(Color.hairline, lineWidth: SaudadeStroke.hairline))
    }
}

#if os(iOS)
/// The Radio on the unfolded Duo: the player on one page, its settings on the other.
struct DuoRadioView: View {
    let station: RadioStation
    var axis: FoldInfo.Axis = .vertical
    @Environment(AppSession.self) private var session

    var body: some View {
        DuoPages(axis: axis) {
            VStack(spacing: 0) {
                HStack {
                    Button { session.selection = .allProjects } label: {
                        Label("Projects", systemImage: "chevron.left")
                    }
                    .saudadeFont(.body)
                    .accessibilityIdentifier("duo-radio-back")
                    Spacer()
                }
                .padding(.horizontal, SaudadeSpace.s12).frame(height: SaudadeSize.Phone.hit)
                ScrollView { RadioPlayerPanel(station: station, compact: true) }
            }
        } second: {
            ScrollView { RadioSettingsPanel(station: station).padding(SaudadeSpace.s12) }
                .background(Color.surface, in: RoundedRectangle(cornerRadius: SaudadeRadius.card))
        }
        .padding(.top, axis == .vertical ? SaudadeSpace.s8 : 0)
        .radioStyle(station)
    }
}
#endif
