import SwiftUI

/// The tutorial's stage: the whole window, before there is a song to show. A *picture* and
/// *controls*; only how they are arranged changes with the window, the fold, the keyboard and the
/// text size (`StagePlan`). What was typed and chosen is in `Onboarding`, so none of that loses it.
struct OnboardingStage: View {
    let onboarding: Onboarding
    @Environment(\.foldInfo) private var fold
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let style = SaudadeStyle(onboarding.feeling.style)
        GeometryReader { geo in
            let plan = StagePlan(size: geo.size, origin: geo.frame(in: .global).origin, fold: fold,
                                 hasLargeText: typeSize.isAccessibilitySize)
            let layout = plan.isSideBySide ? AnyLayout(HStackLayout(spacing: plan.gap)) : AnyLayout(VStackLayout(spacing: plan.gap))
            layout {
                PlacePicture(onboarding: onboarding)
                    .frame(width: plan.isSideBySide ? plan.picture : nil, height: plan.isSideBySide ? nil : plan.picture)
                    .opacity(plan.picture > 0 ? 1 : 0)
                Group {
                    switch onboarding.step {
                    case .shape: ShapeControls(onboarding: onboarding)
                    case .note: PhraseNoteControls(onboarding: onboarding)
                    case .yours: YoursControls(onboarding: onboarding)
                    default: FeelingControls(onboarding: onboarding)
                    }
                }
                .frame(maxWidth: plan.isSideBySide ? 420 : 560)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .environment(\.stageIsShort, !plan.isSideBySide && geo.size.height < StagePlan.shortHeight)
        }
        .background(style.stage.ignoresSafeArea())
        .saudadeStyle(style)
        .environment(\.colorScheme, .dark)   // the stage is dark in every appearance
        .animation(SaudadeMotion.animation(SaudadeMotion.themeAnimation, reduceMotion: reduceMotion), value: style)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

extension EnvironmentValues {
    /// Little height, as on a closed Duo: the page's parts sit closer, so nothing has to be scrolled to.
    @Entry var stageIsShort = false
}

/// Where the stage's picture and controls go.
struct StagePlan: Equatable {
    var isSideBySide: Bool
    /// The picture's width beside the controls, its height above them; 0: there is no room for it.
    var picture: CGFloat
    /// Between them: the fold itself on a Duo.
    var gap: CGFloat = 0

    /// What the controls need to be usable.
    static let controlsHeight: CGFloat = 260
    /// Below this the picture is only a strip.
    static let shortHeight: CGFloat = 720

    init(isSideBySide: Bool, picture: CGFloat, gap: CGFloat = 0) {
        self.isSideBySide = isSideBySide
        self.picture = picture
        self.gap = gap
    }

    /// `origin`: of the stage in the window, as the fold is measured there.
    init(size: CGSize, origin: CGPoint = .zero, fold: FoldInfo?, hasLargeText: Bool) {
        if let fold, fold.axis == .vertical {
            isSideBySide = true
            let page = fold.frame.map { $0.minX - origin.x } ?? size.width / 2
            picture = min(max(page, 0), size.width * 0.6)
            gap = fold.frame?.width ?? 0
            return
        }
        // Above the fold, unless the keyboard is over the page below it.
        if let fold, fold.axis == .horizontal {
            let page = fold.frame.map { $0.minY - origin.y } ?? size.height / 2, gap = fold.frame?.height ?? 0
            if size.height - page - gap >= Self.controlsHeight {
                isSideBySide = false
                picture = max(page, 0)
                self.gap = gap
                return
            }
        }
        // A Mac or iPad window, or an iPhone on its side.
        if size.width >= 760 && size.width > size.height * 0.95 || size.width >= 600 && size.height < 460 {
            isSideBySide = true
            picture = size.width - min(max(size.width * 0.46, 360), 520)
            return
        }
        isSideBySide = false
        // It goes first when room is short: for large text, then the keyboard.
        picture = hasLargeText || size.height < 440 ? 0 : size.height < Self.shortHeight ? 88 : size.height * (size.height > 1000 ? 0.42 : 0.22)
    }
}

// MARK: - The picture

/// The place, as a clay scene that crossfades to the next; the person's own picture once there is one.
private struct PlacePicture: View {
    let onboarding: Onboarding
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let rolling = reduceMotion ? nil : onboarding.rollingPlace, place = rolling ?? onboarding.feeling.place
        ZStack {
            if let own = onboarding.inspire.picture {
                CoverImage(image: own).transition(.opacity)
            } else if let image = place.cover.flatMap({ CoverArt.mood($0) }) {
                CoverImage(image: image)
                    .overlay { SceneMotion(place: place, image: image, sound: onboarding.openingSound, isPaused: !onboarding.isMusicOn || onboarding.step != .feeling) }
                    .id(place).transition(.opacity)
            } else {
                ForestScene().transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: rolling != nil ? 0.12 : reduceMotion ? 0.2 : 0.5), value: place)
        // Light: the lamp is turned down, or up.
        .brightness(onboarding.feeling.light == .bright ? 0.07 : 0)
        .overlay { Color.black.opacity(onboarding.feeling.light == .dark ? 0.22 : 0) }
        .animation(.easeInOut(duration: 0.6), value: onboarding.feeling.light)
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Stands in for the clay forest until it is made: rows of trees, paler the farther they are.
private struct ForestScene: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .linearGradient(Gradient(colors: [Color(red: 0.93, green: 0.83, blue: 0.58), Color(red: 0.45, green: 0.62, blue: 0.48)]),
                                               startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            let greens = [Color(red: 0.55, green: 0.70, blue: 0.52), Color(red: 0.30, green: 0.50, blue: 0.38), Color(red: 0.13, green: 0.29, blue: 0.24)]
            for (row, green) in greens.enumerated() {
                let near = Double(row + 1) / Double(greens.count)
                let height = size.height * (0.35 + 0.35 * near), width = height * 0.42
                let ground = size.height * (0.72 + 0.16 * Double(row))
                context.fill(Path(CGRect(x: 0, y: ground - 1, width: size.width, height: size.height - ground + 1)), with: .color(green))
                var x = -width * (row.isMultiple(of: 2) ? 0.2 : 0.6), i = 0
                while x < size.width {
                    let tall = height * [1, 0.82, 0.93, 0.74][i % 4]
                    for tier in 0..<3 {
                        let w = width * (0.5 + 0.25 * Double(tier)), top = ground - tall + tall * 0.24 * Double(tier)
                        var tree = Path()
                        tree.move(to: CGPoint(x: x + width / 2, y: top))
                        tree.addLine(to: CGPoint(x: x + width / 2 + w / 2, y: top + tall * 0.5))
                        tree.addLine(to: CGPoint(x: x + width / 2 - w / 2, y: top + tall * 0.5))
                        tree.closeSubpath()
                        context.fill(tree, with: .color(green))
                        context.stroke(tree, with: .color(green), style: StrokeStyle(lineWidth: height * 0.04, lineJoin: .round))
                    }
                    x += width * 1.05
                    i += 1
                }
            }
        }
    }
}

// MARK: - What the steps share

/// A step's words and controls, which scroll when they don't fit, over its buttons, which are
/// always on screen.
struct StagePage<Content: View, Buttons: View>: View {
    let step: Onboarding.Step
    let title: LocalizedStringKey
    @ViewBuilder let content: Content
    @ViewBuilder let buttons: Buttons
    @AccessibilityFocusState private var focused: Bool
    @Environment(\.stageIsShort) private var isShort

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: isShort ? SaudadeSpace.s8 : SaudadeSpace.s12) {
                    StageProgress(step: step)
                    Text(title)
                        .saudadeFont(.displayL)
                        .foregroundStyle(Color.sgInk)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($focused)
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, SaudadeSpace.s20)
                .padding(.vertical, isShort ? SaudadeSpace.s8 : SaudadeSpace.s16)
            }
            .scrollBounceBehavior(.basedOnSize)
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .defaultScrollAnchor(SaudadePlatform.current == .phone ? .top : .center, for: .alignment)
            VStack(spacing: 0) { buttons }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, SaudadeSpace.s20)
                .padding(.vertical, SaudadeSpace.s8)
        }
        .onAppear { focused = true }
    }
}

/// A line with a part for each step.
struct StageProgress: View {
    let step: Onboarding.Step
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        let count = Onboarding.Step.yours.rawValue - 1
        HStack(spacing: SaudadeSpace.s4) {
            ForEach(1...count, id: \.self) { i in
                Capsule().fill(i <= step.rawValue ? style.glow : Color.white.opacity(0.2)).frame(height: 3)
            }
        }
        .frame(maxWidth: 160)
        .accessibilityElement()
        .accessibilityLabel("Step \(min(step.rawValue, count)) of \(count)")
    }
}

// MARK: - 1. What do you miss?

private struct FeelingControls: View {
    @Bindable var onboarding: Onboarding
    @State private var pictureProblem: String?
    @FocusState private var typing: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.saudadeStyle) private var style

    private var feeling: Feeling { onboarding.feeling }

    var body: some View {
        StagePage(step: .feeling, title: "What do you miss?") {
            Text("**Saudade** is a Portuguese word for the warm ache of missing something. Here, it becomes a song.")
                .saudadeFont(.body).foregroundStyle(Color.sgInk2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: SaudadeSpace.s12) {
                VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                    TextField("the sea in July, my grandmother's kitchen…", text: $onboarding.words)
                        .textFieldStyle(.plain)
                        .saudadeFont(.body)
                        .foregroundStyle(Color.sgInk)
                        .padding(.horizontal, SaudadeSpace.s12)
                        .frame(minHeight: 44)
                        .background(Color.white.opacity(typing ? 0.16 : 0.1), in: .rect(cornerRadius: 10))
                        .focused($typing)
                        .submitLabel(.done)
                        .onSubmit { typing = false }
                        .accessibilityLabel("What you miss, in a few words")
                        .accessibilityIdentifier("onboarding-words")
                    Text(note)
                        .saudadeFont(.caption).foregroundStyle(Color.sgInk2)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("onboarding-reading")
                }
                PictureWell(model: onboarding.inspire, problem: $pictureProblem)
            }
            .onChange(of: onboarding.inspire.picture) { pictureProblem = nil; onboarding.pictureChanged() }
            places
            // Side by side, so an iPhone shows both without scrolling.
            let sliders = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: SaudadeSpace.s12)) : AnyLayout(HStackLayout(spacing: SaudadeSpace.s20))
            sliders {
                feelingSlider("Feeling", id: "onboarding-energy", IdeaEnergy.allCases, feeling.energy, \.title) { onboarding.choose($0) }
                feelingSlider("Light", id: "onboarding-light", IdeaBrightness.allCases, feeling.light, \.title) { onboarding.choose($0) }
            }
        } buttons: {
            // Always in view: what a choice does to the music.
            becomes.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, SaudadeSpace.s8)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: SaudadeSpace.s12) { skip; Spacer(minLength: 0); surprise; write }
                VStack(spacing: SaudadeSpace.s4) {
                    write
                    HStack(spacing: SaudadeSpace.s12) { skip; Spacer(minLength: 0); surprise }
                }
            }
        }
    }

    /// Under the field: what is going on with it, else that nothing leaves the device.
    private var note: String {
        if let pictureProblem { return pictureProblem }
        if onboarding.isReading { return L("Reading…") }
        return onboarding.readingNote ?? L("Read on this device. Never uploaded.")
    }

    private var places: some View {
        WrapLayout(spacing: 8) {
            ForEach(Feeling.Place.allCases) { place in
                let isOn = feeling.place == place
                Button(place.title) {
                    StageHaptics.selection()
                    onboarding.choose(place)
                }
                .buttonStyle(OnboardingNextStyle(quiet: !isOn))
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityIdentifier("onboarding-place-\(place.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Where")
    }

    private func feelingSlider<T: Equatable>(_ title: LocalizedStringKey, id: String, _ all: [T], _ now: T,
                                             _ name: @escaping (T) -> String, choose: @escaping (T) -> Void) -> some View {
        ValueSlider(title: title, value: Binding(get: { Double(all.firstIndex(of: now) ?? 0) }, set: {
            StageHaptics.selection()
            choose(all[min(max(Int($0.rounded()), 0), all.count - 1)])
        }), range: 0...Double(all.count - 1), step: 1,
                    format: { name(all[min(max(Int($0.rounded()), 0), all.count - 1)]) },
                    showsRule: false, accessibilityIdentifier: id)
    }

    /// Cause and effect: the choices, and the music they are.
    private var becomes: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
            #if os(macOS)
            SoundOffLine()
            #endif
            Text(feeling.because).saudadeFont(.body).foregroundStyle(Color.sgInk2)
            WrapLayout(spacing: 8) {
                Button {
                    onboarding.choose(feeling.style == .lofi ? MusicStyle.bossa : .lofi)
                } label: {
                    HStack(spacing: SaudadeSpace.s4) {
                        Text(feeling.style.title)
                        Image(systemName: "arrow.left.arrow.right").accessibilityHidden(true)
                    }
                    .saudadeFont(.label)
                    .foregroundStyle(style.glow)
                    .frame(minHeight: SaudadePlatform.current.isTouch ? 44 : 22)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Change the style")
                .accessibilityHint("Changes the style")
                .accessibilityIdentifier("onboarding-style")
                BecomesLine(parts: feeling.becomes(from: onboarding.readIdea))
                    .frame(minHeight: SaudadePlatform.current.isTouch ? 44 : 22)
                Button { onboarding.toggleMusic() } label: {
                    Image(systemName: onboarding.isMusicOn ? "pause.fill" : "play.fill")
                        .frame(width: SaudadePlatform.current.isTouch ? 44 : 28, height: SaudadePlatform.current.isTouch ? 44 : 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.sgInk)
                .help(onboarding.isMusicOn ? L("Pause") : L("Play"))
                .accessibilityLabel(onboarding.isMusicOn ? L("Pause") : L("Play"))
                .accessibilityIdentifier("onboarding-music")
            }
        }
        .animation(.easeOut(duration: 0.2), value: feeling)
    }

    private var skip: some View {
        Button("Skip") { onboarding.skip() }
            .buttonStyle(OnboardingSkipStyle())
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("onboarding-skip")
    }
    private var surprise: some View {
        Button("Surprise Me") { StageHaptics.selection(); onboarding.surprise() }
            .buttonStyle(OnboardingNextStyle(quiet: true))
            .accessibilityIdentifier("onboarding-surprise")
    }
    private var write: some View {
        Button("Write It") { typing = false; onboarding.next() }
            .buttonStyle(OnboardingNextStyle())
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("onboarding-next")
    }
}

#if os(macOS)
/// One line while the Mac's volume is at zero: this is a page to listen to.
private struct SoundOffLine: View {
    @State private var isSilent = false

    var body: some View {
        Group {
            if isSilent {
                Label("Turn the sound on to hear your song.", systemImage: "speaker.slash.fill")
                    .saudadeFont(.label).foregroundStyle(Color.sgInk)
                    .accessibilityIdentifier("onboarding-sound-off")
            }
        }
        .task {
            while !Task.isCancelled {
                isSilent = SoundOutput.isSilent
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}
#endif

/// What the choices are in music. What one of them has just changed lights up for a moment.
private struct BecomesLine: View {
    let parts: [String]
    @State private var lit: Set<Int> = []
    @State private var change = 0
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        parts.enumerated().reduce(Text(verbatim: "")) { line, part in
            Text("\(line)\(Text(verbatim: part.offset == 0 ? "" : " · "))\(Text(verbatim: part.element).foregroundStyle(lit.contains(part.offset) ? style.glow : Color.sgInk))")
        }
        .saudadeFont(.label).foregroundStyle(Color.sgInk)
        .contentTransition(.numericText())
        .accessibilityIdentifier("onboarding-becomes")
        .onChange(of: parts) { old, new in
            lit = Set(new.indices.filter { !old.indices.contains($0) || old[$0] != new[$0] })
            change += 1
        }
        .task(id: change) {
            guard change > 0 else { return }
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.4)) { lit = [] } }
        }
    }
}

// MARK: - 2. While it is written

private struct ShapeControls: View {
    let onboarding: Onboarding

    var body: some View {
        StagePage(step: .shape, title: "Shape your sound") {
            Text("Drag the blob while the band writes. **Your song gets this sound.** Go on whenever you like it.")
                .saudadeFont(.body).foregroundStyle(Color.sgInk2)
                .fixedSize(horizontal: false, vertical: true)
            if let pad = onboarding.pad { SoundPad(model: pad, id: onboarding.padTrack, isTried: onboarding.madeSound).id(ObjectIdentifier(pad)) }
        } buttons: {
            BandStatus(onboarding: onboarding).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, SaudadeSpace.s8)
            ShapeButtons(onboarding: onboarding)
        }
    }
}

/// The Mixer's own pad, on the tutorial's phrase.
private struct SoundPad: View {
    let model: ProjectViewModel
    let id: TrackID
    /// The blob was moved.
    let isTried: Bool
    @State private var levels: MixerLevels
    @State private var isNudged = false
    @Environment(\.stageIsShort) private var isShort
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: ProjectViewModel, id: TrackID, isTried: Bool) {
        self.model = model
        self.id = id
        self.isTried = isTried
        _levels = State(initialValue: MixerLevels(model))
    }

    var body: some View {
        VStack(spacing: SaudadeSpace.s12) {
            CharacterPad(model: model, id: id, levels: levels, isNudged: isNudged).frame(height: isShort ? 220 : 260)
                // Eight seconds without a touch: it shows, once, that it can move.
                .task(id: isTried) {
                    guard !isTried, !reduceMotion else { return }
                    try? await Task.sleep(for: .seconds(8))
                    guard !Task.isCancelled else { return }
                    isNudged = true
                    try? await Task.sleep(for: .milliseconds(550))
                    isNudged = false
                }
            HStack(spacing: SaudadeSpace.s12) {
                Button { model.togglePlay() } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill").frame(width: 44, height: 44).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.sgInk)
                .accessibilityLabel(model.isPlaying ? "Pause" : "Play")
                .accessibilityIdentifier("onboarding-phrase-play")
                Text(verbatim: model.soundDescription(id)).saudadeFont(.displayS).foregroundStyle(Color.sgInk)
                    .lineLimit(2).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                SurpriseButton(model: model, id: id, height: 44)
            }
        }
    }
}

/// What the band is doing, in one line.
struct BandStatus: View {
    let onboarding: Onboarding

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SaudadeSpace.s8) {
            if !onboarding.canHear { ProgressView().controlSize(.small) }
            Text(text).saudadeFont(.body).foregroundStyle(Color.sgInk2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("onboarding-band")
        .onChange(of: onboarding.band) { AccessibilityNotification.Announcement(text).post() }
    }

    private var text: String {
        switch onboarding.band {
        case .gettingReady: L("Getting the music model ready…")
        case .writing: L("The band is writing your song, on this device.")
        case .late: L("Your song needs a little longer. Carry on meanwhile.")
        case .ready: L("Your song is ready.")
        case .earlier(.noModel): L("This device can't write music, so here is one written earlier, in your key, tempo and sound.")
        case .earlier: L("That song didn't finish, so here is one written earlier, in your key, tempo and sound.")
        }
    }
}

struct ShapeButtons: View {
    let onboarding: Onboarding

    var body: some View {
        HStack(spacing: SaudadeSpace.s12) {
            EndTutorialButton(onboarding: onboarding)
            Spacer(minLength: 0)
            Button { onboarding.next() } label: {
                switch onboarding.band {
                case .gettingReady, .writing, .late: Text("Next")
                case .ready: Text("Hear Your Song")
                case .earlier: Text("Hear It")
                }
            }
            .buttonStyle(OnboardingNextStyle())
            .disabled(!onboarding.canHear && !onboarding.hasShaped)
            .modifier(OnboardingHint(text: onboarding.canHear || onboarding.hasShaped ? nil : "Try a sound first"))
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("onboarding-next")
        }
    }
}

/// Leaves the tutorial for good, where Skip, or Next, passes only the step.
private struct EndTutorialButton: View {
    let onboarding: Onboarding

    var body: some View {
        Button("End Tutorial") { onboarding.skip() }
            .buttonStyle(OnboardingSkipStyle())
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("onboarding-end")
    }
}

// MARK: - 4. Move one note, before there is a song

private struct PhraseNoteControls: View {
    let onboarding: Onboarding

    var body: some View {
        StagePage(step: .arrive, title: onboarding.noteMoved ? "Nice!" : "Change a note") {
            Text(onboarding.noteMoved ? "Hear it as the phrase goes round. Move it again if you like."
                                      : "Drag the bright note **up or down**. Try it on this phrase while the band writes.")
                .saudadeFont(.body).foregroundStyle(Color.sgInk2)
                .fixedSize(horizontal: false, vertical: true)
            if let pad = onboarding.pad, let note = onboarding.targetNote {
                PhraseRoll(model: pad, track: onboarding.noteTrack, noteID: note, celebration: onboarding.celebration)
                    .id(ObjectIdentifier(pad))
            }
            LoopPlaybackButton(onboarding: onboarding)
        } buttons: {
            BandStatus(onboarding: onboarding).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, SaudadeSpace.s8)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: SaudadeSpace.s12) { EndTutorialButton(onboarding: onboarding); Spacer(minLength: 0); skip; go }
                VStack(spacing: SaudadeSpace.s4) {
                    go
                    HStack(spacing: SaudadeSpace.s12) { EndTutorialButton(onboarding: onboarding); Spacer(minLength: 0); skip }
                }
            }
        }
    }

    private var skip: some View {
        Button("Skip") { onboarding.skipStep() }
            .buttonStyle(OnboardingSkipStyle())
            .accessibilityHint("Goes on without this step")
            .accessibilityIdentifier("onboarding-skip")
    }
    private var go: some View {
        Button { onboarding.next() } label: {
            switch onboarding.band {
            case .ready: Text("Hear Your Song")
            case .earlier: Text("Hear It")
            default: Text("Carry On With Another")
            }
        }
        .buttonStyle(OnboardingNextStyle())
        .disabled(!onboarding.canHear && !onboarding.noteMoved)
        .modifier(OnboardingHint(text: onboarding.canHear || onboarding.noteMoved ? nil : "Move the note first"))
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("onboarding-next")
    }
}

// MARK: - 6. Yours

/// The song as a record, what it is made of, and where to go from here. It plays on.
private struct YoursControls: View {
    let onboarding: Onboarding
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        StagePage(step: .yours, title: "It's yours") {
            if let song = onboarding.song {
                let project = song.project
                HStack(spacing: SaudadeSpace.s16) {
                    PlayedSleeve(song: song)
                    VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                        Text(project.name).saudadeFont(.displayS).foregroundStyle(Color.sgInk)
                        Text(LibraryContinueBand.liner(for: project)).saudadeFont(.caption).foregroundStyle(Color.sgInk2)
                        Text("Saved in your Library.").saudadeFont(.caption).foregroundStyle(Color.sgInk2)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            // All of it takes its room at once, and is one sentence for VoiceOver.
            onboarding.made.enumerated().reduce(Text(verbatim: "")) { text, line in
                let word = Text(verbatim: (line.offset == 0 ? "" : " ") + line.element.words)
                return Text("\(text)\(word.foregroundStyle(line.offset < onboarding.saidCount ? style.glow : .clear))")
            }
                .saudadeFont(.displayS)
                .fixedSize(horizontal: false, vertical: true)
                .animation(.easeOut(duration: 0.25), value: onboarding.saidCount)
                .accessibilityLabel(onboarding.made.map(\.words).joined(separator: " "))
                .accessibilityIdentifier("onboarding-made")
            VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
                Text("There is more in here: another take, the Mixer, the band's answers.")
                    .saudadeFont(.body).foregroundStyle(Color.sgInk2)
                    .fixedSize(horizontal: false, vertical: true)
                WrapLayout(spacing: 8) {
                    if onboarding.canMakeLonger {
                        button("Make It Longer", "arrow.right.to.line", id: "onboarding-longer", onboarding.finishLonger)
                    }
                    button("Radio", "radio", id: "onboarding-next-radio", onboarding.finishWithRadio)
                    button("Explore", "square.grid.2x2", id: "onboarding-explore", onboarding.finishExploring)
                }
            }
            .opacity(onboarding.isEndTold ? 1 : 0)
            .animation(.easeOut(duration: 0.4), value: onboarding.isEndTold)
            .disabled(!onboarding.isEndTold)
            .accessibilityHidden(!onboarding.isEndTold)
        } buttons: {
            HStack {
                Spacer(minLength: 0)
                Button("Done") { onboarding.next() }
                    .buttonStyle(OnboardingNextStyle())
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("onboarding-next")
            }
        }
    }

    private func button(_ title: LocalizedStringKey, _ symbol: String, id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol) }
            .buttonStyle(OnboardingNextStyle(quiet: true))
            .accessibilityIdentifier(id)
    }
}

/// The song's sleeve, with its record sliding out and turning: once a bar, for as long as it plays.
private struct PlayedSleeve: View {
    let song: ProjectViewModel
    @State private var isOut = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let size: CGFloat = 128, out: CGFloat = 52

    var body: some View {
        ProjectSleeve(project: song.project)
            .frame(width: Self.size, height: Self.size)
            .clipShape(.rect(cornerRadius: SaudadeRadius.sleeve, style: .continuous))
            .saudadeShadow(.sleeve, cornerRadius: SaudadeRadius.sleeve)
            .background(alignment: .leading) {
                TurningRecord(song: song, isStill: reduceMotion)
                    .frame(width: Self.size - 8, height: Self.size - 8)
                    .offset(x: isOut || reduceMotion ? Self.out + 8 : 4)
            }
            .padding(.trailing, Self.out)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.spring(duration: 0.9, bounce: 0.15).delay(0.25)) { isOut = true }
            }
            .accessibilityHidden(true)
    }

    /// On its own, so that only it is drawn again as the song plays.
    private struct TurningRecord: View {
        let song: ProjectViewModel
        let isStill: Bool

        var body: some View {
            let bar = song.displayedSnapshot?.beatGrid?.bar ?? 3
            RecordDisc(style: SaudadeStyle(song.project.style))
                .overlay { Circle().strokeBorder(.white.opacity(0.28), lineWidth: 1) }
                .overlay {
                    // Light in the grooves: without it, nobody sees a record turn.
                    ForEach([0.02, 0.35, 0.52, 0.85], id: \.self) { at in
                        Circle().trim(from: at, to: at + 0.09)
                            .stroke(.white.opacity(0.3), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                            .padding(at < 0.1 || at > 0.8 ? 9 : 17)
                    }
                }
                .rotationEffect(.degrees(isStill ? 0 : song.position / bar * 360))
        }
    }
}

private extension Onboarding.Made {
    var words: String {
        switch self {
        case .memory: L("One memory.")
        case .sound: L("One sound.")
        case .note: L("One note.")
        case .wish: L("One wish.")
        }
    }
}
