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
    /// The style on screen: the playing song's, or the chosen one (tuning in, or retuning to a
    /// new mood or style).
    var shownStyle: MusicStyle { isRetuning ? settings.style : currentSong?.style ?? settings.style }

    /// The song the screen shows: the playing one, but none while retuning, so the title, the
    /// picture and the colours follow the newly chosen mood at once.
    var shownSong: RadioSong? { isRetuning ? nil : currentSong }

    /// The name on screen: the shown song's title, else the chosen mood's while retuning.
    var shownTitle: String? { shownSong?.title ?? (isRetuning ? settings.mood.name : nil) }

    /// The state on screen: "Tuning in" while retuning, even though the old music still plays.
    /// Not "Catching up" when nothing can be written: what is there plays again.
    var shownState: State {
        if cantWriteReason != nil, isSounding { return .playing }
        return isRetuning && isSounding ? .tuningIn : state
    }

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
    /// A page as short as the open Duo's: a low band with a small sleeve beside the title, so the
    /// transport stays on the page.
    var isShort = false
    var laneHeight: CGFloat?

    @Environment(AppSession.self) private var session
    @Environment(\.saudadeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var saved: Project?

    var body: some View {
        VStack(spacing: 0) {
            if let reason = station.cantWriteReason {
                StatusBanner(.caution, Text("Saudade can't write new music right now."),
                             action: .init("Try Again", identifier: "radio-retry", perform: station.tryAgain)) {
                    Text(verbatim: reason).saudadeFont(.caption).foregroundStyle(Color.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            RadioHeroBand(station: station, compact: compact, isShort: isShort)
                .fixedSize(horizontal: false, vertical: true)   // the stage, not the band, takes spare height
            RadioLanes(station: station, compact: compact, fixedLaneHeight: laneHeight)
                .frame(maxHeight: .infinity)
            RadioTransport(station: station, compact: compact, saved: station.songToSave.flatMap { session.savedProject(ofRadioSong: $0.id) },
                           save: { save() }, open: open)
                .fixedSize(horizontal: false, vertical: true)
            RadioSteerBar(station: station, compact: compact)
                .fixedSize(horizontal: false, vertical: true)
            if let saved { savedNote(saved) }
            RadioHistoryList(station: station, save: { save($0) }, open: open)
                .fixedSize(horizontal: false, vertical: true)
        }
        .animation(SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion), value: saved?.id)
        .animation(SaudadeMotion.animation(SaudadeMotion.themeAnimation, reduceMotion: reduceMotion), value: station.shownStyle)
        .onChange(of: station.currentSong?.id) { old, new in
            guard old != nil, let new, let song = station.currentSong, song.id == new else { return }
            AccessibilityNotification.Announcement(L("Now playing \(song.title)")).post()
        }
        .onChange(of: station.isNextComing) { _, coming in
            if coming { AccessibilityNotification.Announcement(L("Next song coming")).post() }
        }
    }

    private func open(_ project: Project) {
        station.pause()
        session.open(project)
    }

    /// Saves `song` (from Recently played), or the song playing now.
    private func save(_ song: RadioSong? = nil) {
        guard let project = session.saveRadioSong(song) else { return }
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
            Button("Open") { open(project) }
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
    var isShort = false
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        let sleeve: CGFloat = isShort ? 96 : compact ? 168 : SaudadeSize.sleeveHero
        let layout = compact && !isShort
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: SaudadeSpace.s20))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: isShort ? SaudadeSpace.s16 : SaudadeSpace.s28))
        layout {
            RadioSleeve(style: station.shownStyle, song: station.shownSong, mood: station.settings.mood.name)
                .frame(width: sleeve, height: sleeve)
                .saudadeShadow(.sleeve, cornerRadius: SaudadeRadius.sleeve)
            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                RadioOnAir(state: station.shownState)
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
        .songCoverAppearance(wideCover != nil)
        .background {
            if let wideCover { SongCover(image: wideCover) } else { style.band }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// The style's clay wide cover (darkened like a song's cover); the flat band until it ships.
    private var wideCover: CGImage? {
        CoverArt.radioWide(style)
    }

    /// The song's name (or the mood's), never broken at a " · ".
    private var title: String {
        (station.shownTitle ?? station.settings.mood.name).replacingOccurrences(of: " · ", with: "\u{00A0}·\u{00A0}")
    }

    /// KEY · BPM · STYLE, the liner-note line.
    private var meta: String {
        if let song = station.shownSong {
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
    /// The project the song playing is saved as: Save is Open then.
    let saved: Project?
    let save: () -> Void
    let open: (Project) -> Void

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
            if station.isNextComing {
                ProgressView().controlSize(.small).tint(Color.stageInk2)
            } else {
                Image(systemName: "forward.end")
            }
        }
        .buttonStyle(RadioStageButtonStyle())
        .disabled(!station.canSkip)
        .keyboardShortcut(.rightArrow, modifiers: .command)
        .accessibilityLabel("Next")
        .accessibilityValue(station.isNextComing ? L("Next song coming") : "")
        .accessibilityHint("Starts a new song now")
        .help("Next song")
        .accessibilityIdentifier("radio-skip")
    }

    private var saveButton: some View {
        Button { if let saved { open(saved) } else { save() } } label: {
            Label(saved != nil ? L("Open") : L("Save"), systemImage: saved != nil ? "bookmark.fill" : "bookmark")
        }
        .buttonStyle(RadioStageButtonStyle(showsTitle: true))
        .fixedSize()
        .disabled(station.currentSong == nil)
        .accessibilityLabel(saved != nil ? L("Open Song") : L("Save Song"))
        .accessibilityHint(saved != nil ? L("Pauses the Radio and opens the saved song") : L("Keeps this song in your library, to edit and export"))
        .accessibilityIdentifier(saved != nil ? "radio-open-song" : "radio-save")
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
            if let left = station.sleepSecondsLeft {
                Label(L("Sleep in \(formatTimecode(Double(left)))"), systemImage: "moon.zzz")
                    .saudadeFont(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Color.stageInk2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityIdentifier("radio-sleep-left")
            }
            if let error = problem {
                Label(error, systemImage: "exclamationmark.triangle")
                    .saudadeFont(.caption)
                    .foregroundStyle(Color.stageInk2)
                    .lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var problem: String? {
        switch station.state {
        case .paused: station.soundProblem
        case .tuningIn, .fallingBehind: station.cantWriteReason == nil ? station.lastError : nil   // else the banner says it
        case .idle, .playing: nil
        }
    }

    private var status: String {
        if station.isNextComing, station.state != .tuningIn { return L("Next song coming") }
        let ahead = formatTimecode(station.secondsAhead)
        switch station.state {
        case .idle:
            if case .offline = session.generator.currentStatus { return session.generator.currentStatus.label }
            return L("Off")
        case .tuningIn, .fallingBehind:
            return station.cantWriteReason == nil ? L("Writing…") : GeneratorStatus.offline(reason: nil).label
        case .playing: return L("Writing ahead · \(ahead) ready")
        case .paused: return L("\(ahead) ready")
        }
    }
}

// MARK: Steering

/// 👍 / 👎 on the playing song, under the transport: they nudge the songs written next in this
/// mood, and an honest line says how ("Leaning slower and sparser"). 👎 also offers to skip.
struct RadioSteerBar: View {
    let station: RadioStation
    var compact = false
    @Environment(\.saudadeStyle) private var style
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let song = station.shownSong
        let rating = song.flatMap { station.ratings[$0.id] }
        Group {
            if compact || typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                    HStack(spacing: SaudadeSpace.s8) {
                        rateButton(.like, song: song, rating: rating)
                        rateButton(.dislike, song: song, rating: rating)
                        Spacer(minLength: SaudadeSpace.s8)
                        trailing(rating: rating)
                    }
                    readout(rating: rating)
                }
            } else {
                HStack(spacing: SaudadeSpace.s8) {
                    rateButton(.like, song: song, rating: rating)
                    rateButton(.dislike, song: song, rating: rating)
                    readout(rating: rating).padding(.leading, SaudadeSpace.s4).layoutPriority(1)
                    Spacer(minLength: SaudadeSpace.s12)
                    trailing(rating: rating)
                }
            }
        }
        .padding(.horizontal, SaudadeSpace.contentInset)
        .padding(.vertical, SaudadeSpace.s8)
        .background(style.transport)
        .overlay(alignment: .top) { Rectangle().fill(Color.stageLine).frame(height: SaudadeStroke.hairline) }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Steer the Radio")
    }

    private func rateButton(_ kind: RadioRating, song: RadioSong?, rating: RadioRating?) -> some View {
        let isOn = rating == kind
        let symbol = kind == .like ? "hand.thumbsup" : "hand.thumbsdown"
        return Button {
            station.rate(kind)
            let note = station.taste.readout ?? (kind == .like ? L("More like this") : L("Less like this"))
            AccessibilityNotification.Announcement(note).post()
        } label: {
            Label(kind == .like ? L("Like") : L("Dislike"), systemImage: isOn ? symbol + ".fill" : symbol)
        }
        .buttonStyle(RadioStageButtonStyle())
        .disabled(song == nil)
        .accessibilityLabel(kind == .like ? L("Like") : L("Dislike"))
        .accessibilityHint(kind == .like ? L("Writes more songs like this one") : L("Writes fewer songs like this one"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .help(kind == .like ? L("More like this") : L("Less like this"))
        .accessibilityIdentifier(kind == .like ? "radio-like" : "radio-dislike")
    }

    private func readout(rating: RadioRating?) -> some View {
        Text(station.taste.readout ?? L("Like or dislike to steer the next songs"))
            .saudadeFont(.caption)
            .foregroundStyle(Color.stageInk2)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .contentTransition(.opacity)
            .accessibilityIdentifier("radio-taste")
    }

    /// After 👎 on the playing song: Skip. Otherwise Reset, once something has been learnt.
    @ViewBuilder private func trailing(rating: RadioRating?) -> some View {
        if rating == .dislike, station.isSounding {
            Button { Task { await station.skip() } } label: {
                Label("Skip It", systemImage: "forward.end")
            }
            .buttonStyle(RadioStageButtonStyle(showsTitle: true))
            .fixedSize()
            .disabled(!station.canSkip)
            .accessibilityHint("Starts a new song now")
            .accessibilityIdentifier("radio-dislike-skip")
        } else if !station.taste.isNeutral {
            Button { station.resetTaste() } label: {
                Label("Reset", systemImage: "arrow.counterclockwise")
            }
            .buttonStyle(RadioStageButtonStyle(showsTitle: true))
            .fixedSize()
            .accessibilityLabel("Reset Steering")
            .accessibilityHint("Forgets your likes and dislikes for this mood")
            .help("Forget your likes and dislikes for this mood")
            .accessibilityIdentifier("radio-taste-reset")
        }
    }
}

// MARK: Recently played

/// The last songs heard (newest first, at most five), each with its mood picture, key and tempo
/// and a Save button, so a song that has gone by can still be kept. Once saved, Open.
struct RadioHistoryList: View {
    let station: RadioStation
    let save: (RadioSong) -> Void
    let open: (Project) -> Void
    @Environment(AppSession.self) private var session

    var body: some View {
        let songs = station.recentlyPlayed
        VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
            Text("Recently Played")
                .saudadeFont(.headline).foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            if songs.isEmpty {
                Text("Songs you hear show up here, so you can still save one after it ends.")
                    .saudadeFont(.caption).foregroundStyle(Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) {
                    ForEach(songs) { song in
                        if song.id != songs.first?.id {
                            Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline)
                        }
                        let saved = session.savedProject(ofRadioSong: song.id)
                        RadioHistoryRow(song: song, rating: station.ratings[song.id], isSaved: saved != nil) {
                            if let saved { open(saved) } else { save(song) }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, SaudadeSpace.contentInset)
        .padding(.vertical, SaudadeSpace.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.canvas)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("radio-history")
    }
}

/// One song in Recently played: its picture, title, KEY · BPM, its 👍 / 👎 if rated, and Save (or Open).
struct RadioHistoryRow: View {
    let song: RadioSong
    let rating: RadioRating?
    let isSaved: Bool
    let saveOrOpen: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacked = typeSize.isAccessibilitySize
        HStack(spacing: SaudadeSpace.s12) {
            RadioSleeve(style: song.style, song: song)
                .frame(width: 44, height: 44)
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: SaudadeSpace.s8))
                : AnyLayout(HStackLayout(spacing: SaudadeSpace.s12))
            layout {
                VStack(alignment: .leading, spacing: SaudadeSpace.s2) {
                    Text(song.title.replacingOccurrences(of: " · ", with: "\u{00A0}·\u{00A0}"))
                        .saudadeFont(.displayS).foregroundStyle(Color.ink)
                        .lineLimit(2)
                    HStack(spacing: SaudadeSpace.s4) {
                        Text(verbatim: "\(song.key) · \(Int(song.tempo)) BPM")
                            .saudadeFont(.meta).foregroundStyle(Color.ink3)
                        if let rating {
                            Image(systemName: rating == .like ? "hand.thumbsup.fill" : "hand.thumbsdown.fill")
                                .font(.caption).foregroundStyle(Color.ink3)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
                Button(action: saveOrOpen) {
                    Label(isSaved ? L("Open") : L("Save"), systemImage: isSaved ? "bookmark.fill" : "bookmark")
                }
                .buttonStyle(.saudadeSecondary)
                .controlSize(.small)
                .fixedSize()
                .accessibilityLabel(isSaved ? L("Open \(song.title)") : L("Save \(song.title)"))
                .accessibilityHint(isSaved ? L("Pauses the Radio and opens the saved song") : L("Keeps this song in your library, to edit and export"))
                .accessibilityIdentifier("radio-history-\(isSaved ? "open" : "save")-\(song.id)")
            }
        }
        .padding(.vertical, SaudadeSpace.s8)
        .frame(minHeight: SaudadeSize.hitTarget())
    }

    private var label: String {
        let base = L("\(song.title), \(song.key), \(Int(song.tempo)) BPM")
        switch rating {
        case .like: return L("\(base), liked")
        case .dislike: return L("\(base), disliked")
        case nil: return base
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
    var fixedLaneHeight: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.saudadeStyle) private var style

    /// Where the playhead stands, as a share of the width.
    static let playheadShare = 0.4

    var body: some View {
        let laneHeight: CGFloat = fixedLaneHeight ?? (compact ? 56 : SaudadePlatform.current.isTouch ? 76 : 68)
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : 1.0 / 30, paused: !station.isSounding)) { _ in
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

/// The Radio's sleeve: the shared `RecordDisc` on the style's dark stage, so it stands off the
/// hero band (the shared `SleeveArt` sits on the band colour, which would melt into it). Also the
/// lock-screen artwork.
struct RadioSleeve: View {
    let style: MusicStyle
    /// The playing song: its mood's picture (`MoodArt`), varied by the song.
    var song: RadioSong? = nil
    /// No song yet (tuning in, retuning): this mood's picture. Neither: the record.
    var mood: String? = nil

    var body: some View {
        Group {
            if let song {
                MoodArt(mood: song.moodName, style: song.style, variant: song.artVariant)
            } else if let mood {
                MoodArt(mood: mood, style: style, variant: 0)
            } else {
                RadioDisc(style: style)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.sleeve))
        .accessibilityHidden(true)
    }
}

/// The shared `RecordDisc` on the style's dark stage.
struct RadioDisc: View {
    let style: MusicStyle

    var body: some View {
        let theme = SaudadeStyle(style)
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height) * 0.84
            ZStack {
                theme.stage
                LinearGradient(colors: [theme.glow.opacity(0.28), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                RecordDisc(style: theme, grooves: d >= 48)
                    .frame(width: d, height: d)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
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
            .accessibilityHint("The Radio changes to this mood right away.")
            section("Style") {
                SaudadePicker("Style", selection: settings.style, options: Array(MusicStyle.allCases)) { Text($0.title) }
                    .accessibilityIdentifier("radio-style")
            }
            section("Background") {
                BackgroundSoundPicker(background: settings.background)
            }
            .help("A bed of sound under the music")
            section("Sleep Timer") {
                VStack(spacing: 0) {
                    ForEach(RadioSleepTimer.allCases) { timer in
                        if timer != RadioSleepTimer.allCases.first {
                            Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline)
                        }
                        sleepRow(timer)
                    }
                }
                .disabled(!station.isOn)
                .opacity(station.isOn ? 1 : 0.45)
                Text(station.isOn ? L("The music fades out, then the Radio pauses.") : L("Start the Radio to set it."))
                    .saudadeFont(.caption).foregroundStyle(Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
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

    private func sleepRow(_ timer: RadioSleepTimer) -> some View {
        let isChosen = station.sleepTimer == timer
        let left = isChosen ? station.sleepSecondsLeft.map { formatTimecode(Double($0)) } : nil
        return Button { station.setSleepTimer(timer) } label: {
            HStack(spacing: SaudadeSpace.s12) {
                Text(timer.title).saudadeFont(.body).foregroundStyle(Color.ink)
                Spacer(minLength: SaudadeSpace.s8)
                if let left { Text(verbatim: left).saudadeFont(.readout).foregroundStyle(Color.ink2) }
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(style.accent)
                    .opacity(isChosen ? 1 : 0)
            }
            .frame(minHeight: SaudadeSize.hitTarget())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(timer.title)
        .accessibilityValue(left ?? "")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("radio-sleep-\(timer.rawValue)")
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
        case .eco: L("Least battery and heat. Writes about a minute ahead, resting most of the time.")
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
                    RadioSleeve(style: style, song: isOn ? station?.shownSong : nil, mood: station?.settings.mood.name)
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
                        Text(isOn ? (station?.shownTitle ?? L("Tuning in…")) : (station?.settings.mood.name ?? L("Radio")))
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
/// The Radio on the open Duo: the player on one page, its settings on the other.
struct DuoRadioView: View {
    let station: RadioStation
    var axis: FoldInfo.Axis = .vertical

    var body: some View {
        DuoPages(axis: axis) {
            GeometryReader { geo in
                ScrollView {
                    RadioPlayerPanel(station: station, compact: true, isShort: true,
                                     laneHeight: axis == .horizontal ? 34 : nil)
                        .frame(minHeight: geo.size.height)   // the stage takes the spare height
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .clipShape(RoundedRectangle(cornerRadius: axis == .vertical ? SaudadeRadius.card : 0, style: .continuous))
            .padding(.leading, axis == .vertical ? SaudadeSpace.s16 : 0)
            .padding(.vertical, axis == .vertical ? SaudadeSpace.s12 : 0)
        } second: {
            ScrollView { RadioSettingsPanel(station: station).padding(SaudadeSpace.s16) }
                .background(Color.surface)
                .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous))
                .padding(.horizontal, axis == .horizontal ? SaudadeSpace.s16 : 0)
                .padding(.vertical, axis == .vertical ? SaudadeSpace.s12 : 0)
        }
        .background(Color.canvas.ignoresSafeArea())
        // Side by side, a title would add a bar across both pages: the band says Radio.
        .navigationTitle(axis == .horizontal ? L("Radio") : "")
        .navigationBarTitleDisplayMode(.inline)
        .radioStyle(station)
    }
}
#endif
