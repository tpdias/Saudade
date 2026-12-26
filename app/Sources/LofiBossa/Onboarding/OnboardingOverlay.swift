import SwiftUI

// The tutorial's two surfaces (docs/design/saudade-new-assets, overlay-tokens.json):
// - a card (welcome, writing and done, and any pointing step whose target isn't on screen),
//   420 pt wide on the
//   Mac and iPad, full width minus 16 pt at the bottom on iPhone;
// - a coach mark: the window dimmed, the target left bright inside a ring with the style's
//   glow, and a callout with an arrow beside it.
//
// Views mark what can be pointed at with `.onboardingTarget(_:)`. A host (`.onboardingHost`)
// collects the targets in its view tree and draws the current step if its target is there.
// The New Song flow is a sheet, a separate presentation, so it has its own host: the root's
// host draws the cards and the +, note and Talk coach marks, the sheet's the mood and Generate.

enum OnboardingTarget: Hashable {
    case newSong, moods, generate, note, talk
    /// Talk's text field: not pointed at, but left open on the Talk step, so a request can be typed.
    case talkField
}

private struct OnboardingAnchors: PreferenceKey {
    static let defaultValue: [OnboardingTarget: Anchor<CGRect>] = [:]
    static func reduce(value: inout [OnboardingTarget: Anchor<CGRect>], nextValue: () -> [OnboardingTarget: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Something the tutorial can point at.
    func onboardingTarget(_ target: OnboardingTarget) -> some View {
        anchorPreference(key: OnboardingAnchors.self, value: .bounds) { [target: $0] }
    }

    /// Draws the tutorial over this view tree: the cards when `cards` (the root), and a coach
    /// mark when the current step's target is inside.
    func onboardingHost(_ onboarding: Onboarding, cards: Bool) -> some View {
        overlayPreferenceValue(OnboardingAnchors.self) { anchors in
            OnboardingLayer(onboarding: onboarding, anchors: anchors, cards: cards)
        }
    }
}

/// What a step says and shows.
private struct StepCopy {
    var title: LocalizedStringKey
    var body: LocalizedStringKey
    /// nil: no button (the writing step moves on by itself).
    var action: LocalizedStringKey? = "Next"
    var target: OnboardingTarget?
    /// What VoiceOver reads instead of `body`, where the step is done differently without
    /// sight (the note step: no dragging, swipe up or down on the note).
    var spokenBody: LocalizedStringKey? = nil
    /// Next is off until the step is done (the note moved, the Talk reply in).
    var actionEnabled = true
    /// What VoiceOver says about Next while it is off.
    var actionHint: LocalizedStringKey? = nil
    /// The app under the scrim still takes taps (the settings' ? buttons): the locked controls
    /// stay disabled, so only help, the target and Cancel react.
    var passesTouches = false
    /// The card asks to open Talk again: **Open Talk** does it.
    var opensTalk = false

    @MainActor
    static func of(_ onboarding: Onboarding) -> StepCopy? {
        guard let step = onboarding.step else { return nil }
        switch step {
        case .welcome:
            return StepCopy(title: "Make a song",
                            body: "**Saudade** is a Portuguese word for the warm ache of missing something. Here, a feeling becomes a song, written on this device.",
                            action: "Start")
        case .newSong:
            return StepCopy(title: "New song",
                            body: "Start from a **mood**, a **picture** or a **few words**.",
                            action: "New Song", target: .newSong)
        case .mood:
            return StepCopy(title: "Pick a mood",
                            body: "It sets the **tempo, key and sound**. Start with **Rainy study**.",
                            action: "Rainy Study", target: .moods, passesTouches: true)
        case .generate:
            return StepCopy(title: "Generate",
                            body: "These are the song's settings. Tap a **?** to learn more.",
                            action: "Generate", target: .generate, passesTouches: true)
        case .writing:
            return StepCopy(title: "Your first song",
                            body: "Here's a song Saudade made earlier. Your next one is written **on this device**.",
                            action: nil)
        case .note:
            if onboarding.noteMoved {
                return StepCopy(title: "Nice!",
                                body: "Hear it in the loop, then press **Next**.",
                                target: .note)
            }
            return StepCopy(title: "Change a note",
                            body: "Drag this note **up or down** and hear it in the loop.",
                            target: .note,
                            spokenBody: "Find the highlighted piano note, then swipe up or down on it. You hear it in the loop.",
                            actionEnabled: false, actionHint: "Move the note first")
        case .talk:
            switch onboarding.talkResult {
            case .changed(.now)?:
                return StepCopy(title: "Your song changed",
                                body: "Ask for more any time. Press **Next** to finish.",
                                target: .talk)
            case .changed(.nextTake)?:
                return StepCopy(title: "Your change is in",
                                body: "You'll hear it in the **next take**. Press **Next** to finish.",
                                target: .talk)
            case .changed(.whenWritten)?:
                return StepCopy(title: "Your change is in",
                                body: "You'll hear it once it's written. Press **Next** to finish.",
                                target: .talk)
            case .waiting?:
                return StepCopy(title: "Almost there",
                                body: "Answer the question, or try **Softer drums**.",
                                target: .talk)
            case .declined?:
                return StepCopy(title: "Nothing changed",
                                body: "Try **Softer drums**, or press **Next**.",
                                target: .talk)
            case .nothing?:
                return StepCopy(title: "That one didn't work",
                                body: "Try **Softer drums**, or press **Next**.",
                                target: .talk)
            case nil:
                break
            }
            if onboarding.talkSent { return nil }   // the reply is coming: nothing in its way
            return StepCopy(title: "Ask for a change",
                            body: "Use your own words, or tap **Softer drums**.",
                            target: .talk,
                            actionEnabled: false, actionHint: "Ask for a change first")
        case .done:
            // Its song was made earlier and changed here; only new ones are written on the device.
            return onboarding.canWriteOwnSong
                ? StepCopy(title: "Now, your own song",
                           body: "What should it feel like? It's written **on this device**. The one you changed is in your **Library**.",
                           action: "Done")
                : StepCopy(title: "It's yours", body: "The song you changed is saved in your **Library**.", action: "Done")
        }
    }

    /// The note and Talk steps while there is nothing on screen to point at.
    @MainActor
    static func of(_ standIn: Onboarding.StandIn, _ onboarding: Onboarding) -> StepCopy {
        switch standIn {
        case .openTalk:
            // Next stays on once a reply has been heard.
            StepCopy(title: "Ask for a change",
                     body: "Open **Talk**, then use your own words or tap **Softer drums**.",
                     action: onboarding.talkHeard ? "Next" : nil, opensTalk: true)
        }
    }
}

extension Onboarding.Step {
    /// The callout keeps VoiceOver to itself only where its own button does the step. On the
    /// note and Talk steps the thing to use is outside it, and on the mood and Generate steps
    /// so are the ? buttons.
    var calloutIsModal: Bool {
        switch self {
        case .welcome, .newSong, .writing, .done: true
        case .mood, .generate, .note, .talk: false
        }
    }

    /// Esc is Skip, except on the note and Talk steps, where it means something in the app
    /// (Deselect in the piano roll).
    var escSkips: Bool { self != .note && self != .talk }
}

private struct OnboardingLayer: View {
    let onboarding: Onboarding
    let anchors: [OnboardingTarget: Anchor<CGRect>]
    let cards: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            if let step = onboarding.step {
                let copy = StepCopy.of(onboarding)
                let onScreen = switch step {
                case .note: anchors[.note] != nil
                case .talk: anchors[.talk] != nil
                default: true
                }
                Group {
                    if let copy, let target = copy.target, let anchor = anchors[target] {
                        CoachMark(onboarding: onboarding, copy: copy, step: step, target: geo[anchor],
                                  alsoOpen: step == .talk ? anchors[.talkField].map { geo[$0] } : nil, container: geo.size)
                    } else if cards, let standIn = onboarding.standIn(targetOnScreen: onScreen) {
                        OnboardingCard(onboarding: onboarding, copy: .of(standIn, onboarding), step: step,
                                       compact: geo.size.width < 560)
                    } else if cards, let copy, copy.target != .moods && copy.target != .generate, !onboarding.talkIsElsewhere {
                        // The cards, and a pointing step whose target isn't on screen (the +
                        // on a narrow window). On an iPhone, Talk is a sheet with its own host.
                        OnboardingCard(onboarding: onboarding, copy: copy, step: step, compact: geo.size.width < 560)
                    } else if onboarding.floatsSkip(talkOnScreen: anchors[.talkField] != nil, inSheet: !cards) {
                        // Talk is opening, or out of view while a reply is read.
                        LoneSkip(onboarding: onboarding)
                            .frame(maxWidth: .infinity)
                            // Above Talk's text field, or clear of the transport.
                            .padding(.bottom, anchors[.talkField].map { max(geo.size.height - geo[$0].minY, 0) + 12 } ?? 96)
                            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                    }
                }
                .id(stepID(step))
                .transition(.opacity)
            }
            // Drawn by the root only, over everything, from what the user changed (the middle
            // of the window when that isn't on screen, as in an iPhone sheet).
            // Or by a sheet's host when it starts in there (the iPhone's Talk sheet), which the
            // root's layer is under.
            let anchor = onboarding.celebration?.origin.flatMap { anchors[$0] }
            if let celebration = onboarding.celebration, cards || anchor != nil {
                let origin = anchor.map { geo[$0] }
                ConfettiBurst(origin: origin.map { CGPoint(x: $0.midX, y: $0.midY) }
                                ?? CGPoint(x: geo.size.width / 2, y: geo.size.height * 0.45),
                              colors: confettiColors)
                    .id(celebration.id)
            }
        }
        .animation(SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion),
                   value: onboarding.step.map(stepID))
        // The last card has a text field: it moves up with the keyboard.
        .ignoresSafeArea(onboarding.step == .done ? .container : .all)
    }

    private func stepID(_ step: Onboarding.Step) -> Int { step.rawValue }

    /// The song's style, and its four core instruments' colours.
    private var confettiColors: [Color] {
        let style = SaudadeStyle(onboarding.celebratedStyle)
        return [style.glow, style.accent] + TrackID.core.map(\.stageColor) + [.white]
    }
}

// MARK: - Scrim

/// Dims the app (45% light, 55% dark; 60% / 70% with Increase Contrast), with holes that let
/// taps through (the target).
private struct Scrim: View {
    var holes: [CGRect] = []
    var radius: CGFloat = 12
    /// A lighter dimming, for the steps that let the person read and use the screen (the ?
    /// buttons and their titles stay easy to see).
    var light = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let dark = scheme == .dark
        let high = contrast == .increased
        let full = dark ? (high ? 0.7 : 0.55) : (high ? 0.6 : 0.45)
        let opacity = light ? full * 0.5 : full
        let color = dark ? Color.black : Color(red: 12 / 255, green: 10 / 255, blue: 22 / 255)
        GeometryReader { geo in
            let shape = ScrimShape(holes: holes, radius: radius)
            shape.fill(color.opacity(opacity))
                .contentShape(shape)
                .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityHidden(true)
    }
}

private struct ScrimShape: Shape {
    var holes: [CGRect]
    var radius: CGFloat

    /// Cut out one by one, so two holes that overlap stay open where they do.
    func path(in rect: CGRect) -> Path {
        holes.reduce(Path(rect)) { path, hole in
            path.subtracting(Path(roundedRect: hole, cornerRadius: radius, style: .continuous))
        }
    }
}

// MARK: - Card

/// The last card: an idea for a song of their own (words, a picture, or a ready-made one), the
/// Radio, and Done. Without the music model, the Radio alone.
private struct OwnSongForm: View {
    let onboarding: Onboarding
    /// Above the fold of a laptop-posed Duo: the ready-made ones share one line that scrolls.
    var isShort = false
    @State private var pictureProblem: String?

    private var isBusy: Bool { onboarding.ownSong != .idle }

    var body: some View {
        @Bindable var inspire = onboarding.inspire
        VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
            if onboarding.canWriteOwnSong {
                Group {
                    HStack(alignment: .top, spacing: SaudadeSpace.s12) {
                        PictureWell(model: inspire, problem: $pictureProblem)
                        VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                            // One line, so Return writes the song on every device.
                            TextField("Rainy Sunday, a little hopeful…", text: $inspire.text)
                                .textFieldStyle(.roundedBorder)
                                .submitLabel(.go)
                                .onSubmit { onboarding.writeOwnSong() }
                                .accessibilityLabel("Describe the song")
                                .accessibilityIdentifier("onboarding-own-words")
                            Button("Write My Song") { onboarding.writeOwnSong() }
                                .buttonStyle(OnboardingNextStyle())
                                .disabled(!inspire.canRead)
                                .modifier(OptionalHint(text: inspire.canRead ? nil : "Describe it or add a picture first"))
                                .accessibilityIdentifier("onboarding-own-write")
                        }
                    }
                    if let problem { message(problem) }
                    Text("Or start from one of these:")
                        .saudadeFont(.label).foregroundStyle(.white.opacity(0.85))
                    if isShort {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: SaudadeSpace.s8) { ideas }
                        }
                    } else {
                        WrapLayout(spacing: 8) { ideas }
                    }
                }
                .disabled(isBusy)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var ideas: some View {
        ForEach(Onboarding.ideas) { idea in
            Button(idea.name) { onboarding.writeOwnSong(from: idea) }
                .buttonStyle(OnboardingNextStyle(quiet: true))
                .accessibilityHint(LocalizedStringKey(idea.blurb))
                .accessibilityIdentifier("onboarding-idea-\(idea.name)")
        }
    }

    /// Why the picture or the words gave no song.
    private var problem: String? {
        if isBusy { return nil }
        if let pictureProblem { return pictureProblem }
        if case .failed(let message) = onboarding.inspire.state {
            return ([message] + onboarding.inspire.notes).joined(separator: " ")
        }
        return nil
    }

    private func message(_ text: String) -> some View {
        Label(text, systemImage: "info.circle")
            .saudadeFont(.label)
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("onboarding-own-problem")
    }
}

/// Under the last card's form, always on screen: what is being waited for, the Radio and Done.
private struct OwnSongButtons: View {
    let onboarding: Onboarding

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
            switch onboarding.ownSong {
            case .reading: waiting("Reading…")
            case .waitingForModel: waiting("Getting the music model ready…")
            case .idle: EmptyView()
            }
            HStack(spacing: SaudadeSpace.s8) {
                Button("Radio") { onboarding.finishWithRadio() }
                    .buttonStyle(OnboardingNextStyle(quiet: onboarding.canWriteOwnSong))
                    .accessibilityHint("Plays music without end")
                    .accessibilityIdentifier("onboarding-next-radio")
                Spacer(minLength: 0)
                Button("Done") { onboarding.next() }
                    .buttonStyle(OnboardingSkipStyle())
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("onboarding-next")
            }
        }
    }

    private func waiting(_ text: LocalizedStringKey) -> some View {
        HStack(spacing: SaudadeSpace.s8) {
            HStack(spacing: SaudadeSpace.s8) {
                ProgressView().controlSize(.small).tint(.white)
                Text(text)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button("Cancel") { onboarding.cancelOwnSong() }
                .buttonStyle(OnboardingSkipStyle())
                .accessibilityIdentifier("onboarding-own-cancel")
        }
        .saudadeFont(.label)
        .foregroundStyle(.white.opacity(0.85))
    }
}

/// Stops and starts the note step's loop, without leaving the step.
private struct LoopPlaybackButton: View {
    let onboarding: Onboarding
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 14

    var body: some View {
        let isPlaying = onboarding.song?.isPlaying == true
        Button { onboarding.toggleLoopPlayback() } label: {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size * 2.2, height: size * 2.2)
                .background(Circle().fill(.white.opacity(0.18)))
                .modifier(TouchTarget())
        }
        .buttonStyle(.plain)
        .help(isPlaying ? L("Pause the loop") : L("Play the loop"))
        .accessibilityLabel(isPlaying ? L("Pause the loop") : L("Play the loop"))
        .accessibilityIdentifier("onboarding-loop")
    }
}

private struct OnboardingCard: View {
    let onboarding: Onboarding
    let copy: StepCopy
    let step: Onboarding.Step
    /// iPhone-width: full width at the bottom instead of a centred 420 pt card.
    let compact: Bool

    @Environment(\.saudadeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var focused: Bool
    @Environment(\.foldInfo) private var fold
    @State private var appeared = false
    /// The last card's words and form, measured.
    @State private var formHeight: CGFloat = 260

    /// The character on top of the card: the DJ to start, the writer while it writes, the
    /// headphones at the end.
    private var art: CharacterArt {
        switch step { case .welcome: .dj; case .done, .note, .talk: .vibing; default: .thinking }
    }

    /// The last card above the fold of a laptop-posed Duo: no character, so all of it shows.
    private var isShort: Bool { step == .done && fold?.isHalfFolded == true && fold?.axis == .horizontal }

    var body: some View {
        ZStack {
            Scrim()
            VStack(alignment: .leading, spacing: 0) {
                // The words scroll when they don't fit (the largest text sizes), so the buttons
                // are always on screen.
                if step == .done {
                    // Always the same scroll view, as tall as what's in it: `ViewThatFits` would
                    // swap the text field for another when the keyboard comes up, and lose it.
                    ScrollView {
                        VStack(alignment: .leading, spacing: SaudadeSpace.s16) {
                            words
                            OwnSongForm(onboarding: onboarding, isShort: isShort)
                        }
                        .padding(.bottom, 2)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { formHeight = $0 }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: formHeight)
                } else {
                    ViewThatFits(in: .vertical) {
                        words
                        ScrollView { words }.scrollBounceBehavior(.basedOnSize)
                    }
                }
                Group {
                    if step == .done {
                        OwnSongButtons(onboarding: onboarding)
                    } else {
                        OnboardingButtons(onboarding: onboarding, copy: copy, step: step, isCard: true)
                    }
                }
                .padding(.top, SaudadeSpace.s20)
                if step == .writing {
                    WritingBar(progress: onboarding.writingProgress)
                        .padding(.top, SaudadeSpace.s12)
                }
            }
            .padding(24)
            .padding(.top, isShort ? 0 : 36)   // room for the character
            .frame(maxWidth: compact ? .infinity : 420, alignment: .leading)
            .background { OnboardingBubbleFill(radius: 24) }
            .overlay(alignment: .top) {
                CharacterView(art: art, isPlaying: true, glow: style.glow)
                    .frame(height: 96)
                    .offset(y: -52)
                    .scaleEffect(appeared || reduceMotion ? 1 : 0.6, anchor: .bottom)
                    .opacity(isShort ? 0 : appeared || reduceMotion ? 1 : 0)
            }
            .scaleEffect(appeared || reduceMotion ? 1 : 0.94)
            .opacity(appeared || reduceMotion ? 1 : 0)
            .padding(.horizontal, 16)
            .padding(.bottom, compact ? 16 : 0)
            .padding(.top, isShort ? 16 : 56)
            .safeAreaPadding(.bottom)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(step.calloutIsModal ? .isModal : [])
            .modifier(FirstPage(fold: fold, alignment: compact ? .bottom : .center))
        }
        .onAppear {
            focused = true
            withAnimation(.spring(response: 0.5, dampingFraction: 0.72)) { appeared = true }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(copy.title)
                .saudadeFont(.displayM)
                .fontWeight(.bold)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($focused)
            Text(copy.body)
                .saudadeFont(.body)
                .fontWeight(.medium)
                .foregroundStyle(.white.opacity(0.9))
                .tint(style.glow)
                .modifier(SpokenBody(text: copy.spokenBody))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, SaudadeSpace.s8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// On a half-folded iPhone Duo a card stands on the first page, clear of the fold: the left one of
/// the book, or the upper one of the laptop (the keyboard comes up on the lower).
private struct FirstPage: ViewModifier {
    let fold: FoldInfo?
    let alignment: Alignment

    func body(content: Content) -> some View {
        let page = fold.flatMap { $0.isHalfFolded ? $0.frame : nil }
        // The same views in every pose, so the last card keeps its words as the hinge moves.
        GeometryReader { geo in
            content
                .frame(width: min(fold?.axis == .vertical ? page?.minX ?? .infinity : .infinity, geo.size.width),
                       height: min(fold?.axis == .horizontal ? page?.minY ?? .infinity : .infinity, geo.size.height),
                       alignment: alignment)
        }
    }
}

// MARK: - Buttons

/// Skip and the step's own button, on a card or a callout: side by side, or stacked when the
/// text is too large for that.
private struct OnboardingButtons: View {
    let onboarding: Onboarding
    let copy: StepCopy
    let step: Onboarding.Step
    /// On a card, Skip is at the leading edge and Return presses the step's button.
    let isCard: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: SaudadeSpace.s12) {
                if step == .note { LoopPlaybackButton(onboarding: onboarding) }
                if !isCard { Spacer(minLength: 0) }
                skip
                if isCard { Spacer(minLength: 0) }
                actions
            }
            VStack(alignment: .trailing, spacing: SaudadeSpace.s4) {
                actions
                skip
                if step == .note { LoopPlaybackButton(onboarding: onboarding) }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    @ViewBuilder private var skip: some View {
        Button("Skip") { onboarding.skip() }
            .buttonStyle(OnboardingSkipStyle())
            .keyboardShortcut(step.escSkips ? .cancelAction : nil)
            .accessibilityIdentifier("onboarding-skip")
    }

    @ViewBuilder private var actions: some View {
        if copy.opensTalk {
            Button("Open Talk") { onboarding.openTalk() }
                .buttonStyle(OnboardingNextStyle())
                .keyboardShortcut(isCard ? .defaultAction : nil)
                .accessibilityIdentifier("onboarding-open-talk")
        }
        if let action = copy.action {
            Button(action) { onboarding.next() }
                .buttonStyle(OnboardingNextStyle())
                .disabled(!copy.actionEnabled)
                .modifier(OptionalHint(text: copy.actionEnabled ? nil : copy.actionHint))
                .keyboardShortcut(isCard && !copy.opensTalk ? .defaultAction : nil)
                .accessibilityIdentifier("onboarding-next")
        }
    }
}

/// Skip without a card or callout, while a Talk reply is read: nothing dimmed, nothing covered.
struct LoneSkip: View {
    let onboarding: Onboarding
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        Button { onboarding.skip() } label: {
            Text("Skip").padding(.horizontal, SaudadeSpace.s16)
        }
        .buttonStyle(OnboardingSkipStyle())
        .background(Capsule().fill(Color.tutorialGradient(style)))
        .accessibilityHint("Ends the tutorial")
        .accessibilityIdentifier("onboarding-skip")
    }
}

/// Fingers get at least 44 pt; the Mac's pointer keeps the button's own size.
private struct TouchTarget: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        #else
        content
        #endif
    }
}

// MARK: - Look

/// The tutorial's bubbles: the style's colours, deep to bright, with a lit edge, so it reads as
/// part of the app's night (or day) instead of a white box.
private struct OnboardingBubbleFill: View {
    var radius: CGFloat
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape.fill(Color.tutorialGradient(style))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.08)],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            .shadow(color: style.glow.opacity(0.35), radius: 24, y: 8)
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
    }
}

extension Color {
    /// Deep style colour into a brighter one, the same in light and dark.
    static func tutorialGradient(_ style: SaudadeStyle) -> LinearGradient {
        switch style {
        case .lofi: LinearGradient(colors: [Color(red: 0.16, green: 0.12, blue: 0.40), Color(red: 0.36, green: 0.25, blue: 0.80)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
        case .bossa: LinearGradient(colors: [Color(red: 0.07, green: 0.25, blue: 0.27), Color(red: 0.04, green: 0.50, blue: 0.48)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

private struct OnboardingNextStyle: ButtonStyle {
    /// Beside a brighter one: the last card's other choices.
    var quiet = false
    func makeBody(configuration: Configuration) -> some View { NextBody(configuration: configuration, quiet: quiet) }

    /// Dim while the step isn't done; when it turns on it pops and glows, so the eye finds it.
    private struct NextBody: View {
        let configuration: ButtonStyleConfiguration
        let quiet: Bool
        @Environment(\.saudadeStyle) private var style
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var pop = false
        @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 14

        var body: some View {
            configuration.label
                .font(.system(size: size, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(quiet ? .white : style.onGlow.opacity(isEnabled ? 1 : 0.6))
                .padding(.horizontal, 18).padding(.vertical, 8)
                .background(Capsule().fill(isEnabled && !quiet ? style.glow : .white.opacity(0.18)))
                .shadow(color: style.glow.opacity(isEnabled && !quiet ? 0.6 : 0), radius: configuration.isPressed ? 4 : 10)
                .scaleEffect(configuration.isPressed ? 0.95 : (pop ? 1.12 : 1))
                .modifier(TouchTarget())
                .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
                .onChange(of: isEnabled) { _, now in
                    guard now, !reduceMotion else { return }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { pop = true }
                    Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { pop = false }
                    }
                }
        }
    }
}

private struct OptionalHint: ViewModifier {
    let text: LocalizedStringKey?
    func body(content: Content) -> some View {
        if let text { content.accessibilityHint(text) } else { content }
    }
}

private struct OnboardingSkipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { SkipBody(configuration: configuration) }

    private struct SkipBody: View {
        let configuration: ButtonStyleConfiguration
        @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 13

        var body: some View {
            configuration.label
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(.white.opacity(configuration.isPressed ? 0.5 : 0.75))
                .padding(.vertical, 6)
                .modifier(TouchTarget())
        }
    }
}

// MARK: - Coach mark

private struct CoachMark: View {
    let onboarding: Onboarding
    let copy: StepCopy
    let step: Onboarding.Step
    let target: CGRect
    /// Another place that takes taps, which the callout stays above (Talk's text field).
    var alsoOpen: CGRect? = nil
    let container: CGSize

    @Environment(\.saudadeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var focused: Bool
    @State private var appeared = false
    /// The callout's measured height (an estimate until it is laid out), so it goes on the side
    /// of the target where it fits, also at large text sizes and in a half-height sheet.
    @State private var calloutHeight: CGFloat = 170
    /// The buttons' row, measured: what the words leave room for.
    @State private var buttonsHeight: CGFloat = 50
    /// The words' own height (title and body), measured, to know when they must scroll.
    @State private var wordsHeight: CGFloat = 0

    private let pad = TutorialHighlight.ringPad   // highlight around the target
    private let arrow = CGSize(width: 18, height: 9)
    private let gap: CGFloat = 6           // highlight to arrow tip
    private let width: CGFloat = 280

    var body: some View {
        let hole = target.insetBy(dx: -pad, dy: -pad)
        // Below the target when there is room for a callout, otherwise above it.
        let need = calloutHeight + gap + 8
        // A target running off the screen (a long list) leaves no room on that side.
        // A target starting below the screen (a long list at the largest text sizes) is pointed
        // at from the bottom edge.
        let top = min(hole.minY, container.height - 24)
        let bottom = min(alsoOpen.map { $0.minY - pad } ?? container.height, container.height)
        let roomBelow = max(bottom - hole.maxY, 0), roomAbove = max(top, 0)
        let below = roomBelow >= need || (roomAbove < need && roomBelow >= roomAbove)
        let calloutWidth = min(width, container.width - 32)
        let x = min(max(hole.midX - calloutWidth / 2, 16), container.width - calloutWidth - 16)
        let arrowX = min(max(hole.midX - x, 24), calloutWidth - 24)

        ZStack(alignment: .topLeading) {
            Scrim(holes: [hole] + (alsoOpen.map { [$0.insetBy(dx: -pad, dy: -pad)] } ?? []), light: copy.passesTouches)
                .allowsHitTesting(!copy.passesTouches)
            PulsingRing(size: hole.size)
                .offset(x: hole.minX, y: hole.minY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            callout(arrowX: arrowX, pointsUp: below,
                    maxHeight: max((below ? roomBelow : roomAbove) - gap - 8, 120))
                .frame(width: calloutWidth)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { calloutHeight = $0 }
                // Above: sits on the bottom of the space over the target. (An alignment guide
                // here would move the whole ZStack, scrim and all.)
                .frame(height: below ? nil : max(top - gap, 0), alignment: .bottom)
                // Never off the bottom, where the buttons are: over the target if there is no room.
                .offset(x: x, y: below ? max(min(hole.maxY + gap, bottom - calloutHeight - 8), 0) : 0)
                .scaleEffect(appeared || reduceMotion ? 1 : 0.9, anchor: below ? .top : .bottom)
                .opacity(appeared || reduceMotion ? 1 : 0)
        }
        .frame(width: container.width, height: container.height, alignment: .topLeading)
        .onAppear {
            focused = true
            withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { appeared = true }
        }
    }

    /// `maxHeight`: the room on its side of the target. At the largest text sizes the body
    /// scrolls inside it, so the buttons always stay on screen.
    private func callout(arrowX: CGFloat, pointsUp: Bool, maxHeight: CGFloat) -> some View {
        let words = VStack(alignment: .leading, spacing: 0) {
            Text(copy.title)
                .saudadeFont(.displayS)
                .fontWeight(.bold)
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($focused)
            Text(copy.body)
                .saudadeFont(.body)
                .fontWeight(.medium)
                .foregroundStyle(.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, SaudadeSpace.s4)
                .modifier(SpokenBody(text: copy.spokenBody))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        return VStack(alignment: .leading, spacing: 0) {
            // The words as they are when they fit, else scrolling, so the buttons stay on screen.
            // The callout's padding and arrow take about 40 pt.
            let room = max(maxHeight - buttonsHeight - SaudadeSpace.s12 - 40, 60)
            Group {
                if wordsHeight > room {
                    ScrollView { words }.scrollBounceBehavior(.basedOnSize).frame(height: room)
                } else {
                    words
                }
            }
            .background {
                words.fixedSize(horizontal: false, vertical: true).hidden()
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { wordsHeight = $0 }
            }
            OnboardingButtons(onboarding: onboarding, copy: copy, step: step, isCard: false)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { buttonsHeight = $0 }
            .padding(.top, SaudadeSpace.s12)
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 12, trailing: 16))
        .padding(pointsUp ? .top : .bottom, arrow.height)   // room for the arrow, which is part of the shape
        .background {
            let shape = CalloutShape(arrowX: arrowX, arrow: arrow, pointsUp: pointsUp, radius: 20)
            shape.fill(Color.tutorialGradient(style))
                .overlay(shape.stroke(.white.opacity(0.3), lineWidth: 1))
                .shadow(color: style.glow.opacity(0.35), radius: 20, y: 6)
                .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(step.calloutIsModal ? .isModal : [])
    }
}

/// A rounded rectangle with a small arrow on its top or bottom edge at `arrowX`, drawn as one
/// outline (the arrow is part of the edge, so a stroke has no line across its base). The arrow
/// sits outside the rectangle, in the padding the callout leaves for it, and its tip is rounded.
private struct CalloutShape: InsettableShape {
    var arrowX: CGFloat
    var arrow: CGSize
    var pointsUp: Bool
    var radius: CGFloat
    var inset: CGFloat = 0

    func inset(by amount: CGFloat) -> CalloutShape { var s = self; s.inset += amount; return s }

    func path(in rect: CGRect) -> Path {
        // The box is the rect without the room left for the arrow.
        var box = rect.insetBy(dx: inset, dy: inset)
        if pointsUp { box.origin.y += arrow.height; box.size.height -= arrow.height }
        else { box.size.height -= arrow.height }
        let r = min(radius, box.height / 2, box.width / 2)
        let half = arrow.width / 2
        let ax = min(max(box.minX + arrowX, box.minX + r + half), box.maxX - r - half)
        let tip = pointsUp ? box.minY - arrow.height : box.maxY + arrow.height
        let edge = pointsUp ? box.minY : box.maxY
        let soft: CGFloat = 2.5   // the tip's rounding

        var p = Path()
        p.move(to: CGPoint(x: box.minX + r, y: box.minY))
        // Top edge, with the arrow when it points up.
        if pointsUp {
            p.addLine(to: CGPoint(x: ax - half, y: edge))
            p.addLine(to: CGPoint(x: ax - soft, y: tip + soft * 0.6))
            p.addQuadCurve(to: CGPoint(x: ax + soft, y: tip + soft * 0.6), control: CGPoint(x: ax, y: tip - soft * 0.3))
            p.addLine(to: CGPoint(x: ax + half, y: edge))
        }
        p.addLine(to: CGPoint(x: box.maxX - r, y: box.minY))
        p.addArc(center: CGPoint(x: box.maxX - r, y: box.minY + r), radius: r, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: box.maxX, y: box.maxY - r))
        p.addArc(center: CGPoint(x: box.maxX - r, y: box.maxY - r), radius: r, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        // Bottom edge, right to left, with the arrow when it points down.
        if !pointsUp {
            p.addLine(to: CGPoint(x: ax + half, y: edge))
            p.addLine(to: CGPoint(x: ax + soft, y: tip - soft * 0.6))
            p.addQuadCurve(to: CGPoint(x: ax - soft, y: tip - soft * 0.6), control: CGPoint(x: ax, y: tip + soft * 0.3))
            p.addLine(to: CGPoint(x: ax - half, y: edge))
        }
        p.addLine(to: CGPoint(x: box.minX + r, y: box.maxY))
        p.addArc(center: CGPoint(x: box.minX + r, y: box.maxY - r), radius: r, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: box.minX, y: box.minY + r))
        p.addArc(center: CGPoint(x: box.minX + r, y: box.minY + r), radius: r, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// The highlight around the target: a glowing ring that breathes.
private struct PulsingRing: View {
    let size: CGSize
    @Environment(\.saudadeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            let pulse = (sin(t * 3.2) + 1) / 2
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(style.glow, lineWidth: 2.5)
                .shadow(color: style.glow.opacity(0.7 + 0.3 * pulse), radius: 6 + 8 * pulse)
                .frame(width: size.width, height: size.height)
        }
    }
}

/// The writing step's bar: fills over its few seconds, in the style's glow.
private struct WritingBar: View {
    let progress: Double
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill(style.glow)
                    .frame(width: max(geo.size.width * progress, 6))
                    .shadow(color: style.glow.opacity(0.7), radius: 6)
            }
        }
        .frame(height: 6)
        .animation(.linear(duration: 0.1), value: progress)
        .accessibilityElement()
        .accessibilityLabel("Getting your song ready")
        .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
    }
}

/// Reads `text` to VoiceOver in place of what's shown, when there is one.
private struct SpokenBody: ViewModifier {
    let text: LocalizedStringKey?
    func body(content: Content) -> some View {
        if let text { content.accessibilityLabel(Text(text)) } else { content }
    }
}
