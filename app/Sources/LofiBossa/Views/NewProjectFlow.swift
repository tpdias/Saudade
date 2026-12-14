import SwiftUI

/// Making a new project, in two steps, on every layout:
/// 1. **Style**: Lo-Fi or Bossa Nova as two style bands, or a mood (MoodCard) that fills in
///    everything at once and skips to step 2.
/// 2. **Your song**: name and length, style, feel, key and tempo, sound, and seed. Short labels
///    only; what each setting does is in its `.help()` and accessibility hint.
///
/// Shown as a sheet from `AdaptiveRootView` (New Project, ⌘N, the + buttons), from the first
/// launch's moods (`mood`), and inline on the iPhone's first launch (`welcome`), where there is
/// nothing to cancel. The accent follows the chosen style, as it does in the project.
struct NewProjectFlow: View {
    var welcome = false
    var onCancel: (() -> Void)? = nil

    @Environment(AppSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft = ProjectDraft()
    @State private var step = Step.style
    @State private var mood: ScenePreset?
    /// "Start from a picture or words".
    @State private var inspire = InspireModel()

    enum Step { case style, song }

    init(welcome: Bool = false, onCancel: (() -> Void)? = nil) {
        self.welcome = welcome
        self.onCancel = onCancel
    }

    /// Starts on the song step with the mood's settings filled in.
    init(mood: ScenePreset, onCancel: (() -> Void)? = nil) {
        self.onCancel = onCancel
        var draft = ProjectDraft()
        draft.apply(mood)
        _draft = State(initialValue: draft)
        _step = State(initialValue: .song)
        _mood = State(initialValue: mood)
    }

    private var status: GeneratorStatus { session.generator.currentStatus }
    private var onboarding: Onboarding { session.onboarding }
    /// The tutorial is walking through this flow.
    private var guided: Bool { onboarding.locksSettings || onboarding.step == .newSong }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 680
            VStack(spacing: 0) {
                header
                ScrollViewReader { proxy in
                    ScrollView {
                        Group {
                            switch step {
                            case .style:
                                NewProjectStyleStep(draft: $draft, mood: mood, wide: wide, onRadio: radioAction, next: { go(.song) },
                                          onMood: choose, onlyMood: guided ? Onboarding.mood : nil,
                                          inspire: inspire,
                                          takenTitles: session.store.projects.map(\.name), onIdea: use)
                                    .transition(stepTransition(edge: .leading))
                            case .song:
                                NewProjectSongStep(draft: $draft, wide: wide, locked: onboarding.locksSettings)
                                    .transition(stepTransition(edge: .trailing))
                            }
                        }
                        .padding(.horizontal, SaudadeSpace.contentInset)
                        .padding(.vertical, SaudadeSpace.s20)
                        .frame(maxWidth: 920, alignment: .leading)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .onChange(of: tutorialSpot) { _, spot in
                        guard let spot else { return }
                        withAnimation(SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion)) {
                            proxy.scrollTo(spot, anchor: .center)
                        }
                    }
                }
                footer
            }
        }
        .onboardingHost(onboarding, cards: false)
        .onAppear {
            guard onboarding.isRunning else { return }
            draft = onboarding.draft
            // `--onboarding-step` past the mood lands on the song's settings, mood picked.
            if let at = onboarding.step, at > .mood { mood = Onboarding.mood; step = .song }
            onboarding.newSongOpened()
        }
        // The callout's own "Rainy Study" button moves the tutorial on: pick the mood here too.
        .onChange(of: draft.name) { _, now in if onboarding.isRunning { onboarding.name = now } }
        // The style (or a mood's) is picked well before Generate: load its model now, not inside
        // Generate (iPhone/iPad keep one model loaded).
        .onChange(of: draft.style, initial: true) { _, style in session.generator.prepare(style: style) }
        .onChange(of: onboarding.step) { _, now in
            if now == .name && step == .style { choose(Onboarding.mood) }
        }
        .background(Color.canvas)
        .saudadeStyle(draft.style)
        .animation(SaudadeMotion.animation(SaudadeMotion.themeAnimation, reduceMotion: reduceMotion), value: draft.style)
        #if os(macOS)
        // A sheet takes its minimum size (the GeometryReader has no ideal one): wide enough for
        // the two-column layout.
        .frame(minWidth: welcome ? nil : 760, minHeight: welcome ? nil : 640)
        #endif
    }

    /// What the tutorial points at on this page, scrolled into view.
    private var tutorialSpot: OnboardingTarget? {
        switch onboarding.step {
        case .picture: .picture
        case .name: .name
        case .settings: .section(onboarding.settingsPart)
        default: nil
        }
    }

    private var radioAction: (() -> Void)? {
        guard welcome else { return nil }
        let session = session
        return { session.openRadio() }
    }

    private func stepTransition(edge: Edge) -> AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: edge), removal: .move(edge: edge)).combined(with: .opacity)
    }

    private func go(_ next: Step) {
        withAnimation(SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion)) { step = next }
    }

    /// The idea from a picture and words: its settings (and the picture, if kept) on the next page.
    private func use(_ idea: BlendedIdea, picture: Data?) {
        var next = idea.draft
        next.seed = draft.seed
        next.picture = picture
        draft = next
        mood = nil
        go(.song)
    }

    private func choose(_ preset: ScenePreset) {
        draft.apply(preset)
        mood = preset
        go(.song)
        onboarding.moodPicked()
    }

    // MARK: Header and footer

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: SaudadeSpace.s12) {
            if welcome && step == .style {
                SaudadeMark(size: 28).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 6 }
                SaudadeWordmark(style: .displayM)
            } else {
                Text(step == .style ? "New Project" : "Your Song")
                    .saudadeFont(.displayM)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            StepDots(current: step == .style ? 0 : 1)
            if let onCancel {
                Button("Cancel") { if onboarding.isRunning { onboarding.skip() } else { onCancel() } }
                    .buttonStyle(.saudadePlain)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("new-project-cancel")
            }
        }
        .padding(.horizontal, SaudadeSpace.contentInset)
        .padding(.top, SaudadeSpace.s20)
        .padding(.bottom, SaudadeSpace.s8)
    }

    /// Back, the generator's status, then Create Empty and Generate (Next on the first step), on
    /// one line. Where that doesn't fit (iPhone, large text) the primary button gets its own
    /// full-width line under the rest, and Back keeps only its chevron.
    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: SaudadeSpace.s12) {
                backButton(compact: false)
                Spacer(minLength: 0)
                GeneratorStatusPill(status: status)
                secondaryButton
                primaryButton(wide: false)
            }
            VStack(spacing: SaudadeSpace.s8) {
                HStack(spacing: SaudadeSpace.s12) {
                    backButton(compact: true)
                    Spacer(minLength: 0)
                    GeneratorStatusPill(status: status)
                    secondaryButton
                }
                primaryButton(wide: true)
            }
        }
        .padding(.horizontal, SaudadeSpace.contentInset)
        .padding(.vertical, SaudadeSpace.s12)
        .background(Color.surface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline) }
    }

    @ViewBuilder private func backButton(compact: Bool) -> some View {
        if step == .song && !guided {
            Button { go(.style) } label: {
                if compact {
                    Image(systemName: "chevron.left").frame(minWidth: 20)
                } else {
                    Label("Back", systemImage: "chevron.left")
                }
            }
            .buttonStyle(.saudadeSecondary)
            .accessibilityLabel("Back")
            .accessibilityIdentifier("new-project-back")
        }
    }

    @ViewBuilder private var secondaryButton: some View {
        if step == .song && !guided {
            Button("Create Empty") { session.createProject(from: draft, generate: false) }
                .buttonStyle(.saudadeSecondary)
                .help("Makes the project without writing any music yet")
                .accessibilityHint("Makes the project without writing any music yet")
                .accessibilityIdentifier("new-project-create")
        }
    }

    @ViewBuilder private func primaryButton(wide: Bool) -> some View {
        switch step {
        case .style:
            Button { go(.song) } label: {
                Text("Next").frame(maxWidth: wide ? .infinity : nil)
            }
            .buttonStyle(.saudadePrimary)
            .disabled(guided)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("new-project-next")
        case .song:
            Button {
                // In the tutorial the song has been writing since launch: it opens as is.
                if guided { onboarding.generate(name: draft.name) } else { session.createProject(from: draft, generate: true) }
            } label: {
                Label("Generate", systemImage: "sparkles").frame(maxWidth: wide ? .infinity : nil)
            }
            .buttonStyle(.saudadePrimary)
            .disabled(guided ? onboarding.step != .generate : !isReady)
            .onboardingTarget(.generate)
            .keyboardShortcut(.defaultAction)
            .help("Makes the project and writes its first take")
            .accessibilityHint("Makes the project and writes its first take")
            .accessibilityInputLabels(["Generate", "Make music"])
            .accessibilityIdentifier("new-project-generate")
        }
    }

    private var isReady: Bool { status.acceptsJobs }   // a model still loading is waited for
}

private struct StepDots: View {
    let current: Int
    @Environment(\.saudadeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: SaudadeSpace.s4) {
            ForEach(0..<2) { i in
                Capsule().fill(i == current ? style.accent : Color.controlStroke)
                    .frame(width: i == current ? 18 : 7, height: 7)
            }
        }
        .animation(SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion), value: current)
        .accessibilityElement()
        .accessibilityLabel(L("Step \(current + 1) of 2"))
    }
}

// MARK: - Step 1: style

struct NewProjectStyleStep: View {
    @Binding var draft: ProjectDraft
    let mood: ScenePreset?
    let wide: Bool
    /// iPhone first launch only: opens the Radio instead of making a project.
    var onRadio: (() -> Void)? = nil
    let next: () -> Void
    let onMood: (ScenePreset) -> Void
    /// The tutorial: only this mood can be picked, and the styles are fixed.
    var onlyMood: ScenePreset? = nil
    /// "Start from a picture or words" (shown but locked in the tutorial).
    var inspire: InspireModel? = nil
    var takenTitles: [String] = []
    var onIdea: (BlendedIdea, Data?) -> Void = { _, _ in }

    /// A mood's (or a picture's) mix is for its own style: picking the other style drops it.
    private func choose(_ style: MusicStyle) {
        if draft.style != style { draft.effects = nil }
        draft.style = style
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s28) {
            let layout = wide ? AnyLayout(HStackLayout(spacing: SaudadeSpace.s20))
                              : AnyLayout(VStackLayout(spacing: SaudadeSpace.s16))
            layout {
                ForEach(MusicStyle.allCases) { style in
                    StyleBandChoice(style: style, isSelected: draft.style == style, wide: wide) {
                        choose(style)
                    }
                    .simultaneousGesture(TapGesture(count: 2).onEnded { choose(style); next() })
                }
            }
            .disabled(onlyMood != nil)

            if let inspire {
                InspireCard(model: inspire, length: draft.length, takenTitles: takenTitles, onUse: onIdea,
                            locked: onlyMood != nil)
                    .onboardingTarget(.picture)
                    .id(OnboardingTarget.picture)
            }

            VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
                Text("Start from a mood")
                    .saudadeFont(.headline)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                    .help("A mood fills in the style, tempo, key, feel and sound.")
                MoodStrip(selected: mood, only: onlyMood, onSelect: onMood)
                    .padding(.horizontal, -SaudadeSpace.contentInset)
                    .onboardingTarget(.moods)
            }

            if let onRadio {
                Button(action: onRadio) {
                    Label { Text("Start Radio") } icon: { Image(saudade: .radio) }
                }
                .buttonStyle(.saudadeSecondary)
                .help("Endless lo-fi and bossa, written as you listen")
                .accessibilityIdentifier("first-launch-radio")
            }
        }
    }
}

/// One style as a band of its colour (components/StyleBand, small): the record as its sleeve,
/// the style's liner-note line and its name in the display face. Selected gets the accent ring
/// and a check.
private struct StyleBandChoice: View {
    let style: MusicStyle
    let isSelected: Bool
    let wide: Bool
    let action: () -> Void

    private var theme: SaudadeStyle { SaudadeStyle(style) }

    /// Shown on the band in `meta` caps.
    private var meta: String {
        style == .lofi ? L("Night · Swung · Dusty keys") : L("Day · Syncopated · Nylon guitar")
    }

    private var blurb: String {
        style == .lofi
            ? L("Electric piano, soft guitar, round bass and a dusty kit, with tape warmth and a little vinyl.")
            : L("Nylon guitar, grand piano, upright bass and light percussion, with an open, airy room.")
    }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .bottom, spacing: SaudadeSpace.s16) {
                SleeveArt(style: theme, discScale: 0.78)
                    .frame(width: wide ? 112 : 80, height: wide ? 112 : 80)
                    .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.sleeve, style: .continuous))
                    .saudadeShadow(.sleeve, cornerRadius: SaudadeRadius.sleeve)
                VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                    Spacer(minLength: 0)
                    Text(meta)
                        .saudadeFont(.meta)
                        .foregroundStyle(theme.bandInk2)
                        .lineLimit(2)
                    Text(style.title)
                        .saudadeFont(wide ? .displayXL : .displayL)
                        .foregroundStyle(theme.bandInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(SaudadeSpace.s20)
            .frame(maxWidth: .infinity, minHeight: wide ? 152 : 120, alignment: .leading)
            .background(theme.band)
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(theme.onBandAction)
                        .frame(width: 24, height: 24)
                        .background(theme.bandAction, in: Circle())
                        .padding(SaudadeSpace.s12)
                        .accessibilityHidden(true)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous))
        }
        .buttonStyle(BandChoiceStyle(isSelected: isSelected, accent: theme.accent))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(style.title)
        .accessibilityHint(blurb)
        .help(blurb)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("style-\(style.rawValue)")
    }
}

/// The selection ring sits outside the band, on the canvas, so it reads on both band colours.
private struct BandChoiceStyle: ButtonStyle {
    let isSelected: Bool
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        BandBody(configuration: configuration, isSelected: isSelected, accent: accent)
    }

    private struct BandBody: View {
        let configuration: Configuration
        let isSelected: Bool
        let accent: Color
        @Environment(\.isFocused) private var isFocused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let ring = RoundedRectangle(cornerRadius: SaudadeRadius.card + 3, style: .continuous)
            configuration.label
                .padding(3)
                .overlay {
                    if isSelected { ring.strokeBorder(accent, lineWidth: SaudadeStroke.playhead) }
                }
                .contentShape(ring)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
                .saudadeFocusRing(isFocused, cornerRadius: SaudadeRadius.card + 3)
                .focusEffectDisabled()
                .animation(SaudadeMotion.press, value: configuration.isPressed)
        }
    }
}

// MARK: - Step 2: the song's settings

struct NewProjectSongStep: View {
    @Binding var draft: ProjectDraft
    let wide: Bool
    /// The tutorial: everything but the name is shown and locked, so the song written in the
    /// background still matches.
    var locked = false

    var body: some View {
        if wide {
            HStack(alignment: .top, spacing: SaudadeSpace.s48) {
                VStack(alignment: .leading, spacing: SaudadeSpace.s24) { song; keyAndTempo; seed }
                VStack(alignment: .leading, spacing: SaudadeSpace.s24) { feel; sound }
            }
        } else {
            VStack(alignment: .leading, spacing: SaudadeSpace.s24) { song; feel; keyAndTempo; sound; seed }
        }
    }

    private var song: some View {
        SettingsGroup("Song", target: .song,
                      about: "Length sets how long the song is: shorter songs are written faster. Style picks the instruments and the feel: Lo-Fi is night, dusty keys and a swung beat; Bossa Nova is day, nylon guitar and light percussion.") {
            SettingRow("Name") {
                TextField("Name", text: $draft.name, prompt: Text("Untitled"))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Name")
                    .accessibilityIdentifier("new-project-name")
            }
            .help("Leave it empty for a numbered name")
            .onboardingTarget(.name)
            .id(OnboardingTarget.name)
            Group {
            SettingRow("Length") {
                Slider(value: $draft.length, in: ProjectDraft.lengthRange, step: 15)
                    .accessibilityLabel("Length").accessibilityValue(formatTimecode(draft.length))
                    .accessibilityHint("Shorter songs are written faster")
                    .accessibilityIdentifier("new-project-length")
                Readout(formatTimecode(draft.length))
            }
            .help("Shorter songs are written faster")
            SettingRow("Style") {
                Picker("Style", selection: $draft.style) {
                    ForEach(MusicStyle.allCases) { style in
                        Label {
                            Text(style.title)
                        } icon: {
                            Image(systemName: "circle.fill")
                                .foregroundStyle(SaudadeStyle(style).accent)
                        }
                        .tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("new-project-style")
            }
            }
            .disabled(locked)
        }
    }

    private var feel: some View {
        SettingsGroup("Feel", target: .feel,
                      about: "Busyness is how many of the model's notes are kept. Note Length stretches short notes, Groove pulls notes onto the beat, and Dynamics gives the song louder and softer moments.") {
            FeelRow(title: "Busyness", low: "Sparse", high: "Busy", id: "busyness", value: $draft.busyness)
            FeelRow(title: "Note Length", low: "Short", high: "Long", id: "noteLength", value: $draft.noteLength)
            FeelRow(title: "Groove", low: "Loose", high: "Tight", id: "groove", value: $draft.groove)
            FeelRow(title: "Dynamics", low: "Flat", high: "Expressive", id: "dynamics", value: $draft.dynamics)
        }
        .disabled(locked)
    }

    private var keyAndTempo: some View {
        SettingsGroup("Key and Tempo", target: .keyAndTempo,
                      about: "On Auto the model picks a key and a tempo, and the app detects them from what it writes. Choose a key to keep the notes in it, or set your own tempo.") {
            SettingRow("Key") {
                Picker("Key", selection: $draft.key) {
                    Text("Auto").tag(String?.none)
                    Divider()
                    ForEach(MusicKey.names, id: \.self) { Text(MusicKey.display($0)).tag(Optional($0)) }
                }
                .pickerStyle(.menu).labelsHidden().fixedSize()
                .accessibilityLabel("Key")
                .accessibilityIdentifier("new-project-key")
                Spacer(minLength: 0)
                if draft.key != nil {
                    Toggle("In Key Only", isOn: $draft.strictKey)
                        .checkboxToggleStyle()
                        .saudadeFont(.label)
                        .help("Only notes in the key")
                        .accessibilityHint("Only notes in the key")
                }
            }
            .help("Auto lets the model pick a key and detects it from what it writes")
            SettingRow("Tempo") {
                Toggle("Auto", isOn: Binding(get: { draft.tempo == nil }, set: { draft.tempo = $0 ? nil : 84 }))
                    .checkboxToggleStyle()
                    .saudadeFont(.label)
                    .fixedSize()
                    .help("Auto detects the tempo from the song")
                    .accessibilityIdentifier("new-project-tempo-auto")
                if let bpm = draft.tempo {
                    Slider(value: Binding(get: { bpm }, set: { draft.tempo = $0.rounded() }), in: Project.tempoRange, step: 1)
                        .accessibilityLabel("Tempo").accessibilityValue("\(Int(bpm)) beats per minute")
                    Readout(L("\(Int(bpm)) BPM"), minWidth: 64)
                } else {
                    Spacer(minLength: 0)
                }
            }
        }
        .disabled(locked)
    }

    private var sound: some View {
        SettingsGroup("Sound", help: "A bed of sound under the music while it plays", target: .sound,
                      about: "A bed of rain, sea, wind or soft noise plays under the music. It carries over to every new take and goes into exports.") {
            BackgroundSoundPicker(background: $draft.background)
        }
        .disabled(locked)
    }

    private var seed: some View {
        SettingsGroup("Seed", help: "The same seed and settings write the same song, so a take can be made again",
                      about: "The same seed and settings write the same song. Keep New Each Time for a fresh take on every Generate, or fix the seed to make a take again.") {
            Picker("Seed", selection: Binding(
                get: { draft.seed == nil },
                set: { draft.seed = $0 ? nil : (draft.seed ?? UInt32.random(in: 1...999_999)) })) {
                Text("New Each Time").tag(true)
                Text("Fixed").tag(false)
            }
            .pickerStyle(.segmented).labelsHidden()
            .fixedSize()
            .help("New Each Time rolls a seed on every Generate. Each take shows its seed.")
            .accessibilityIdentifier("new-project-seed-mode")
            if let seed = draft.seed {
                HStack(spacing: SaudadeSpace.s8) {
                    TextField("Seed", value: Binding(get: { seed }, set: { draft.seed = $0 }),
                              format: .number.grouping(.never))
                        .textFieldStyle(.roundedBorder)
                        .font(.saudade(.readout))
                        .frame(maxWidth: 160)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                        .accessibilityIdentifier("new-project-seed")
                    Button { draft.seed = UInt32.random(in: 1...999_999) } label: {
                        Label("Roll", systemImage: "dice")
                    }
                    .buttonStyle(.saudadeSecondary)
                    .help("Roll a new seed")
                    .accessibilityLabel("Roll a new seed")
                }
            }
        }
        .disabled(locked)
    }
}

/// A group of settings: a `headline` heading over its rows, a hairline above. No card.
private struct SettingsGroup<Content: View>: View {
    let title: LocalizedStringKey
    var help: LocalizedStringKey?
    /// What the tutorial calls this section (it points at the heading).
    var target: Onboarding.SettingsPart?
    /// The ? beside the heading.
    var about: LocalizedStringKey?
    @ViewBuilder var content: Content

    init(_ title: LocalizedStringKey, help: LocalizedStringKey? = nil, target: Onboarding.SettingsPart? = nil,
         about: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.help = help
        self.target = target
        self.about = about
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
            Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline)
            HStack(spacing: 6) {
                Text(title)
                    .saudadeFont(.headline)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                    .modifier(OptionalHelp(text: help))
                if let about { SectionHelp(title: title, text: about).padding(.vertical, -10) }
            }
            .modifier(TutorialTarget(part: target))
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id(target.map(OnboardingTarget.section))
    }
}

private struct TutorialTarget: ViewModifier {
    let part: Onboarding.SettingsPart?
    func body(content: Content) -> some View {
        if let part { content.onboardingTarget(.section(part)) } else { content }
    }
}

private struct OptionalHelp: ViewModifier {
    let text: LocalizedStringKey?
    func body(content: Content) -> some View {
        if let text { content.help(text).accessibilityHint(text) } else { content }
    }
}

/// Label on the left (`label`, `ink-2`), controls on the right.
private struct SettingRow<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: SaudadeSpace.s12) {
                label.frame(width: 92, alignment: .leading)
                content
            }
            VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                label
                HStack(spacing: SaudadeSpace.s12) { content }
            }
        }
    }

    private var label: some View {
        Text(title).saudadeFont(.label).foregroundStyle(Color.ink2)
    }
}

/// A number on the right, in mono, tabular.
private struct Readout: View {
    let text: String
    var minWidth: CGFloat = 40
    init(_ text: String, minWidth: CGFloat = 40) {
        self.text = text
        self.minWidth = minWidth
    }
    var body: some View {
        Text(verbatim: text)
            .saudadeFont(.readout)
            .foregroundStyle(Color.ink)
            .frame(minWidth: minWidth, alignment: .trailing)
            .accessibilityHidden(true)
    }
}

private struct FeelRow: View {
    let title: LocalizedStringKey
    let low: LocalizedStringKey
    let high: LocalizedStringKey
    let id: String
    @Binding var value: Double

    var body: some View {
        SettingRow(title) {
            Slider(value: $value, in: 0...1)
                .accessibilityLabel(title)
                .accessibilityValue(Text("\(Int((value * 100).rounded())) percent, \(Text(low)) to \(Text(high))"))
                .accessibilityIdentifier("new-project-\(id)")
            Readout("\(Int((value * 100).rounded()))")
        }
        .help(Text("\(Text(low)) to \(Text(high))"))
    }
}
