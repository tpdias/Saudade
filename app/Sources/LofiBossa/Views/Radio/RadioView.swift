import SwiftUI

/// The Radio screen on the Mac, iPad and iPhone: the player (cover, the song's four lanes
/// scrolling, Play / Skip / Save) and its settings (mood, style, background sound, budget).
/// Wide windows show the settings beside the player; narrow ones open them as a sheet. The
/// unfolded Duo uses `DuoRadioView`, the player and settings on facing pages.
struct RadioView: View {
    let station: RadioStation
    @State private var showSettings = false

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 820
            HStack(spacing: 0) {
                ScrollView {
                    RadioPlayerPanel(station: station, compact: geo.size.width < 520)
                        .padding(wide ? LFBSpace.xl : LFBSpace.lg)
                        .frame(maxWidth: 760)
                        .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                if wide {
                    Divider()
                    ScrollView {
                        RadioSettingsPanel(station: station)
                            .padding(LFBSpace.lg)
                    }
                    .frame(width: 340)
                    .background(Color.lfbSurface)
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
        .background(Color.lfbWindow)
        .navigationTitle("Radio")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                ScrollView { RadioSettingsPanel(station: station).padding(LFBSpace.lg) }
                    .background(Color.lfbWindow)
                    .navigationTitle("Radio Settings")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showSettings = false } }
                    }
            }
            .radioTheme(station)
            #if os(iOS)
            .presentationDetents([.medium, .large])
            #else
            .frame(minWidth: 420, minHeight: 560)
            #endif
        }
        .radioTheme(station)
    }
}

extension View {
    /// The station's style colours (purple for lo-fi, teal for bossa).
    func radioTheme(_ station: RadioStation) -> some View {
        environment(\.lfbTheme, LFBTheme(station.settings.style))
            .tint(LFBTheme(station.settings.style).accent)
    }
}

// MARK: - Player

/// Cover, lanes, transport and the status line.
struct RadioPlayerPanel: View {
    let station: RadioStation
    var compact = false

    @Environment(AppSession.self) private var session
    @Environment(\.lfbTheme) private var theme
    @State private var saved: Project?

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? LFBSpace.lg : LFBSpace.xl) {
            cover
            RadioLanes(station: station)
                .frame(height: compact ? 132 : 168)
            transport
            if let saved { savedBanner(saved) }
        }
        .animation(.snappy, value: saved?.id)
        .animation(.snappy, value: station.state)
        .onChange(of: station.currentSong?.id) { old, new in
            guard old != nil, let new, let song = station.currentSong, song.id == new else { return }
            AccessibilityNotification.Announcement(L("Now playing \(song.title)")).post()
        }
    }

    // MARK: Cover

    private var cover: some View {
        ZStack(alignment: .bottomLeading) {
            StyleArt(style: station.currentSong?.style ?? station.settings.style, showsTracks: false)
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 6) {
                OnAirPill(state: station.state)
                Text(title)
                    .font(.system(compact ? .title : .largeTitle, design: .rounded, weight: .bold))
                    .lineLimit(2)
                    .contentTransition(.opacity)
                    .accessibilityIdentifier("radio-title")
                Text(subtitle)
                    .font(.lfbBodyMedium).opacity(0.85)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 6, y: 1)
            .padding(compact ? LFBSpace.lg : LFBSpace.xl)
        }
        .frame(minHeight: compact ? 210 : 270)   // grows with large text rather than clipping it
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var title: String {
        if let song = station.currentSong { return song.title }
        return station.settings.mood.name
    }

    private var subtitle: String {
        if let song = station.currentSong {
            return "\(song.key) · \(Int(song.tempo)) BPM · \(song.style.title)"
        }
        return "\(station.settings.style.title) · \(L("endless, written live on this device"))"
    }

    // MARK: Transport

    private var transport: some View {
        VStack(spacing: LFBSpace.md) {
            HStack(spacing: compact ? LFBSpace.lg : LFBSpace.xl) {
                Spacer(minLength: 0)
                Button(action: save) {
                    Image(systemName: saved != nil && saved?.name == station.songToSave?.title ? "bookmark.fill" : "bookmark")
                }
                .buttonStyle(RadioRoundButtonStyle())
                .disabled(station.currentSong == nil)
                .accessibilityLabel("Save Song")
                .accessibilityHint("Keeps this song in your library, to edit and export")
                .accessibilityIdentifier("radio-save")

                Button(action: session.toggleRadio) {
                    Group {
                        if station.state == .tuningIn {
                            ProgressView().controlSize(.regular).tint(theme.onAccent)
                        } else {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        }
                    }
                    .frame(width: 30, height: 30)
                }
                .buttonStyle(RadioRoundButtonStyle(primary: true))
                .keyboardShortcut(.space, modifiers: [])
                .accessibilityLabel(isPlaying || station.state == .tuningIn ? L("Pause") : L("Play"))
                .accessibilityIdentifier("radio-play")

                Button { Task { await station.skip() } } label: { Image(systemName: "forward.fill") }
                    .buttonStyle(RadioRoundButtonStyle())
                    .disabled(station.currentSong == nil || station.state == .tuningIn)
                    .keyboardShortcut(.rightArrow, modifiers: .command)
                    .accessibilityLabel("Next Song")
                    .accessibilityHint("Starts a new song now")
                    .accessibilityIdentifier("radio-skip")
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                Text(status)
                    .font(.lfbCaption).foregroundStyle(Color.lfbTextSecondary)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("radio-status")
                if station.isOn {
                    Text("·").foregroundStyle(Color.lfbTextTertiary)
                    Button("Turn Off") { station.stop() }
                        .buttonStyle(.plain).font(.lfbCaption.weight(.semibold)).foregroundStyle(theme.accent)
                        .accessibilityHint("Stops the Radio and frees its memory")
                        .accessibilityIdentifier("radio-off")
                }
            }
            .frame(maxWidth: .infinity)
            if let error = station.lastError, station.state == .tuningIn || station.state == .fallingBehind {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.lfbCaption).foregroundStyle(Color.lfbTextSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var isPlaying: Bool { station.state == .playing || station.state == .fallingBehind }

    private var status: String {
        let ahead = formatTimecode(station.secondsAhead)
        switch station.state {
        case .idle:
            if case .offline = session.generator.currentStatus { return session.generator.currentStatus.label }
            return L("Press play: new songs, one after another, written as you listen.")
        case .tuningIn: return L("Tuning in… writing the first bars")
        case .playing: return L("Writing ahead · \(ahead) ready")
        case .paused: return L("Paused · \(ahead) ready")
        case .fallingBehind: return L("Catching up · replaying a moment while the next bars are written")
        }
    }

    private func save() {
        guard let project = session.saveRadioSong() else { return }
        saved = project
        AccessibilityNotification.Announcement(L("Saved \(project.name) to your library")).post()
        Task {
            try? await Task.sleep(for: .seconds(6))
            if saved?.id == project.id { saved = nil }
        }
    }

    private func savedBanner(_ project: Project) -> some View {
        HStack(spacing: LFBSpace.sm) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.accent)
            Text("Saved “\(project.name)” to your library").font(.lfbBodyMedium)
                .lineLimit(2)
            Spacer(minLength: LFBSpace.sm)
            Button("Open") {
                station.pause()
                session.open(project)
            }
            .buttonStyle(LFBChipStyle(capsule: true))
            .accessibilityIdentifier("radio-open-saved")
        }
        .padding(LFBSpace.md)
        .background(theme.wash, in: RoundedRectangle(cornerRadius: LFBRadius.card))
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}

/// "On air", "Tuning in", "Paused"…
private struct OnAirPill: View {
    let state: RadioStation.State
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .symbolEffect(.variableColor.iterative, options: .repeating, isActive: state == .playing && !reduceMotion)
            Text(label).textCase(.uppercase)
        }
        .font(.system(.caption2, design: .rounded, weight: .bold))
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.black.opacity(0.3), in: Capsule())
    }

    private var label: String {
        switch state {
        case .idle: L("Radio")
        case .tuningIn: L("Tuning in")
        case .playing, .fallingBehind: L("On air")
        case .paused: L("Paused")
        }
    }
}

struct RadioRoundButtonStyle: ButtonStyle {
    var primary = false
    @Environment(\.lfbTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let size: CGFloat = primary ? 72 : 52
        configuration.label
            .font(.system(size: primary ? 26 : 19, weight: .semibold))
            .foregroundStyle(primary ? theme.onAccent : theme.accent)
            .frame(width: size, height: size)
            .background(primary ? AnyShapeStyle(theme.accent) : AnyShapeStyle(theme.wash), in: Circle())
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Circle())
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - Lanes

/// The current song's four tracks scrolling past a playhead: 4 s heard, 8 s still to come.
struct RadioLanes: View {
    let station: RadioStation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lfbTheme) private var theme

    private let before = 4.0, after = 8.0

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 1 : 1.0 / 30, paused: station.state != .playing)) { _ in
            let song = station.currentSong
            let position = station.songPosition() ?? 0
            let span = before + after
            let duration = max(song?.writtenSeconds ?? 0, span)
            let window = TimelineWindow(zoom: duration / span, start: position - before)
            VStack(spacing: 4) {
                ForEach(TrackID.core, id: \.self) { id in
                    HStack(spacing: LFBSpace.sm) {
                        Image(systemName: id.symbol)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(id.color)
                            .frame(width: 18)
                        NoteLaneView(notes: song?.snapshot.track(id).notes ?? [], duration: duration, window: window,
                                     color: id.color, isDrums: id == .drums)
                            .background(Color.lfbWell, in: RoundedRectangle(cornerRadius: 6))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
            .overlay {
                GeometryReader { geo in
                    let laneX: CGFloat = 18 + LFBSpace.sm
                    Rectangle().fill(theme.accent)
                        .frame(width: 2)
                        .offset(x: laneX + (geo.size.width - laneX) * before / span - 1)
                }
                .allowsHitTesting(false)
                .opacity(song == nil ? 0 : 1)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("The song's four tracks: piano, guitar, bass and drums")
    }
}

// MARK: - Settings

/// Mood, style, background sound and budget. Mood and style shape the next song; the background
/// changes at once.
struct RadioSettingsPanel: View {
    @Bindable var station: RadioStation
    @Environment(\.lfbTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: LFBSpace.xl) {
            section("Mood", caption: "New songs take its tempo, key, feel and sound. Skip to hear it now.") {
                VStack(spacing: LFBSpace.sm) {
                    ForEach(ScenePreset.all) { mood in moodRow(mood) }
                }
            }
            section("Style", caption: nil) {
                Picker("Style", selection: settings.style) {
                    ForEach(MusicStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("radio-style")
            }
            section("Background", caption: "A bed of sound under the music.") {
                BackgroundSoundPicker(background: settings.background, minimumTileWidth: LFBSize.isTouch ? 84 : 72)
            }
            section("Budget", caption: "How hard the device works to write ahead.") {
                VStack(spacing: LFBSpace.sm) {
                    ForEach(RadioBudget.allCases) { budgetRow($0) }
                }
                if station.isOn, station.pacing.budget != station.settings.budget {
                    Label("Running at \(station.pacing.budget.title) while the device is warm or in Low Power Mode.",
                          systemImage: "thermometer.medium")
                        .font(.lfbCaption).foregroundStyle(Color.lfbTextSecondary)
                }
            }
        }
        .onChange(of: station.settings) { _, new in new.save() }
    }

    private var settings: Binding<RadioSettings> { $station.settings }

    private func section<Content: View>(_ title: LocalizedStringKey, caption: LocalizedStringKey?,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: LFBSpace.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.lfbHeadline).accessibilityAddTraits(.isHeader)
                if let caption {
                    Text(caption).font(.lfbCaption).foregroundStyle(Color.lfbTextSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            content()
        }
    }

    private func moodRow(_ mood: ScenePreset) -> some View {
        let isOn = station.settings.mood == mood
        return Button {
            withAnimation(.snappy) { station.settings.choose(mood) }
        } label: {
            HStack(spacing: LFBSpace.md) {
                Image(systemName: mood.symbol)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(LFBTheme(mood.style).accent)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(LocalizedStringKey(mood.name)).font(.lfbBodyMedium).foregroundStyle(Color.lfbText)
                    Text("\(mood.style.title) · \(Int(mood.tempo)) BPM · \(mood.key)")
                        .font(.lfbCaption).foregroundStyle(Color.lfbTextSecondary)
                }
                Spacer(minLength: 0)
                if isOn { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(theme.accent) }
            }
            .padding(.horizontal, LFBSpace.md).padding(.vertical, LFBSpace.sm + 2)
            .background(isOn ? theme.wash : Color.lfbWell, in: RoundedRectangle(cornerRadius: LFBRadius.card))
            .contentShape(RoundedRectangle(cornerRadius: LFBRadius.card))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityHint(LocalizedStringKey(mood.blurb))
        .accessibilityIdentifier("radio-mood-\(mood.id)")
    }

    private func budgetRow(_ budget: RadioBudget) -> some View {
        let isOn = station.settings.budget == budget
        return Button {
            station.settings.budget = budget
        } label: {
            HStack(spacing: LFBSpace.md) {
                Image(systemName: budget.symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isOn ? theme.accent : Color.lfbTextSecondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(budget.title).font(.lfbBodyMedium).foregroundStyle(Color.lfbText)
                    Text(budget.caption).font(.lfbCaption).foregroundStyle(Color.lfbTextSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if isOn { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(theme.accent) }
            }
            .padding(.horizontal, LFBSpace.md).padding(.vertical, LFBSpace.sm + 2)
            .background(isOn ? theme.wash : Color.lfbWell, in: RoundedRectangle(cornerRadius: LFBRadius.card))
            .contentShape(RoundedRectangle(cornerRadius: LFBRadius.card))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("radio-budget-\(budget.rawValue)")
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

    var caption: String {
        switch self {
        case .eco: L("Least battery and heat. Writes 45 s ahead, resting most of the time.")
        case .balanced: L("Writes a minute and a half ahead, resting between steps.")
        case .fast: L("Writes 3 minutes ahead at full speed. Best when plugged in.")
        }
    }

    var symbol: String {
        switch self {
        case .eco: "leaf"
        case .balanced: "gauge.with.dots.needle.50percent"
        case .fast: "hare"
        }
    }
}

// MARK: - Entry points

/// The Radio row in the Mac / iPad sidebar, with a moving icon while it plays.
struct RadioSidebarLabel: View {
    @Environment(AppSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let playing = session.radioIfCreated.map { $0.state == .playing || $0.state == .fallingBehind } ?? false
        Label {
            Text("Radio")
        } icon: {
            Image(systemName: "dot.radiowaves.left.and.right")
                .symbolEffect(.variableColor.iterative, options: .repeating, isActive: playing && !reduceMotion)
        }
        .accessibilityValue(playing ? L("Playing") : "")
        .accessibilityIdentifier("sidebar-radio")
    }
}

/// The Radio card at the top of the iPhone and Duo libraries: opens the Radio, and while it is
/// on shows the song with a play / pause button.
struct RadioLibraryCard: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        let station = session.radioIfCreated
        let isOn = station?.isOn ?? false
        let style = station?.currentSong?.style ?? station?.settings.style ?? .lofi
        HStack(spacing: LFBSpace.md) {
            Button(action: session.openRadio) {
                HStack(spacing: LFBSpace.md) {
                    StyleArt(style: style)
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Radio", systemImage: "dot.radiowaves.left.and.right")
                            .font(.lfbHeadline).foregroundStyle(LFBTheme(style).accent)
                        Text(isOn ? (station?.currentSong?.title ?? L("Tuning in…")) : L("Endless music, written as you listen"))
                            .font(.lfbBodyMedium).foregroundStyle(Color.lfbText)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if !isOn { Image(systemName: "chevron.right").foregroundStyle(Color.lfbTextTertiary) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("library-radio")
            if isOn, let station {
                let playing = station.state == .playing || station.state == .fallingBehind || station.state == .tuningIn
                Button(action: session.toggleRadio) {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 17, weight: .semibold))
                }
                .buttonStyle(RadioRoundButtonStyle())
                .environment(\.lfbTheme, LFBTheme(style))
                .scaleEffect(0.8)
                .accessibilityLabel(playing ? L("Pause Radio") : L("Play Radio"))
            }
        }
        .padding(LFBSpace.md)
        .background(Color.lfbSurface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.lfbControlHairline))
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
                    .font(.lfbBodyMedium)
                    .accessibilityIdentifier("duo-radio-back")
                    Spacer()
                }
                .padding(.horizontal, 12).frame(height: LFBPhoneSize.navBar)
                ScrollView { RadioPlayerPanel(station: station, compact: true).padding(.horizontal, 12) }
            }
        } second: {
            ScrollView { RadioSettingsPanel(station: station).padding(12) }
                .background(Color.lfbSurface, in: RoundedRectangle(cornerRadius: 16))
        }
        .padding(.top, axis == .vertical ? 8 : 0)
        .radioTheme(station)
    }
}
#endif
