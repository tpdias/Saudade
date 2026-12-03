import SwiftUI

// The tutorial's two surfaces (docs/design/saudade-new-assets, overlay-tokens.json):
// - a card (steps 1 and 7, and step 2 when its button can't be pointed at), 420 pt wide on the
//   Mac and iPad, full width minus 16 pt at the bottom on iPhone;
// - a coach mark: the window dimmed, the target left bright inside a ring with the style's
//   glow, and a callout with an arrow beside it.
//
// Views mark what can be pointed at with `.onboardingTarget(_:)`. A host (`.onboardingHost`)
// collects the targets in its view tree and draws the current step if its target is there.
// The New Song flow is a sheet, a separate presentation, so it has its own host: the root's
// host draws the cards and the + coach mark, the sheet's the mood, name, settings and Generate.

enum OnboardingTarget: Hashable {
    case newSong, moods, name, generate
    case section(Onboarding.SettingsPart)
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
    var action: LocalizedStringKey = "Next"
    var target: OnboardingTarget?

    @MainActor
    static func of(_ onboarding: Onboarding) -> StepCopy? {
        guard let step = onboarding.step else { return nil }
        switch step {
        case .welcome:
            return StepCopy(title: "Make a song",
                            body: "Saudade writes piano, guitar, bass and drums for you, on this device. Let's make your first one.",
                            action: "Start")
        case .newSong:
            return StepCopy(title: "New song", body: "Every song starts here.", action: "New Song", target: .newSong)
        case .mood:
            return StepCopy(title: "Pick a mood",
                            body: "Each mood sets the tempo, key and sound. Let's start with Rainy study.",
                            action: "Rainy Study", target: .moods)
        case .name:
            return StepCopy(title: "Name it", body: "Give your song a name, or keep this one.", target: .name)
        case .settings:
            switch onboarding.settingsPart {
            case .song:
                return StepCopy(title: "Song", body: "How long it is, and its style: Lo-Fi at night, Bossa Nova by day.",
                                target: .section(.song))
            case .feel:
                return StepCopy(title: "Feel",
                                body: "How busy it is, how long the notes ring, how tight the groove and how much it breathes.",
                                target: .section(.feel))
            case .keyAndTempo:
                return StepCopy(title: "Key and tempo", body: "Leave them on Auto and the model chooses, or set your own.",
                                target: .section(.keyAndTempo))
            case .sound:
                return StepCopy(title: "Sound",
                                body: "Rain, sea or a soft noise under the music. Tap ? next to any section to learn more.",
                                target: .section(.sound))
            }
        case .generate:
            return StepCopy(title: "Generate",
                            body: "It has been writing this song since you opened the app, so it's nearly ready.",
                            action: "Generate", target: .generate)
        case .done:
            return StepCopy(title: "You're all set",
                            body: "Your song plays as soon as it's written. Shape it in Sound; every change is kept in Versions.",
                            action: "Done")
        }
    }
}

private struct OnboardingLayer: View {
    let onboarding: Onboarding
    let anchors: [OnboardingTarget: Anchor<CGRect>]
    let cards: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            if let step = onboarding.step, let copy = StepCopy.of(onboarding) {
                Group {
                    if let target = copy.target, let anchor = anchors[target] {
                        CoachMark(onboarding: onboarding, copy: copy, target: geo[anchor], container: geo.size)
                    } else if cards && (copy.target == nil || copy.target == .newSong) {
                        // Steps 1 and 7, and step 2 when the + isn't on screen to point at.
                        OnboardingCard(onboarding: onboarding, copy: copy, step: step, compact: geo.size.width < 560)
                    }
                }
                .id(stepID(step))
                .transition(.opacity)
            }
        }
        .animation(SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion),
                   value: onboarding.step.map(stepID))
        .ignoresSafeArea()
    }

    private func stepID(_ step: Onboarding.Step) -> Int { step.rawValue * 10 + onboarding.settingsPart.rawValue }
}

// MARK: - Scrim

/// Dims the app (45% light, 55% dark; 60% / 70% with Increase Contrast), with an optional hole
/// that lets taps through to the target.
private struct Scrim: View {
    var hole: CGRect?
    var radius: CGFloat = 12
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let dark = scheme == .dark
        let high = contrast == .increased
        let opacity = dark ? (high ? 0.7 : 0.55) : (high ? 0.6 : 0.45)
        let color = dark ? Color.black : Color(red: 12 / 255, green: 10 / 255, blue: 22 / 255)
        GeometryReader { geo in
            let shape = ScrimShape(hole: hole, radius: radius)
            shape.fill(color.opacity(opacity), style: FillStyle(eoFill: true))
                .contentShape(shape, eoFill: true)
                .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityHidden(true)
    }
}

private struct ScrimShape: Shape {
    var hole: CGRect?
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path(rect)
        if let hole { p.addRoundedRect(in: hole, cornerSize: CGSize(width: radius, height: radius), style: .continuous) }
        return p
    }
}

// MARK: - Card

private struct OnboardingCard: View {
    let onboarding: Onboarding
    let copy: StepCopy
    let step: Onboarding.Step
    /// iPhone-width: full width at the bottom instead of a centred 420 pt card.
    let compact: Bool

    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: compact ? .bottom : .center) {
            Scrim()
            VStack(alignment: .leading, spacing: 0) {
                StepDotsRow(current: step.rawValue)
                    .padding(.bottom, SaudadeSpace.s16)
                Text(copy.title)
                    .saudadeFont(.displayM)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($focused)
                Text(copy.body)
                    .saudadeFont(.body)
                    .foregroundStyle(Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, SaudadeSpace.s8)
                HStack {
                    if step != .done {
                        Button("Skip") { onboarding.skip() }
                            .buttonStyle(.saudadePlain)
                            .keyboardShortcut(.cancelAction)
                            .accessibilityIdentifier("onboarding-skip")
                    }
                    Spacer(minLength: SaudadeSpace.s12)
                    Button(copy.action) { onboarding.next() }
                        .buttonStyle(.saudadePrimary)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("onboarding-next")
                }
                .padding(.top, SaudadeSpace.s20)
            }
            .padding(24)
            .frame(maxWidth: compact ? .infinity : 420, alignment: .leading)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .saudadeShadow(.raised, cornerRadius: 20)
            .padding(.horizontal, 16)
            .padding(.bottom, compact ? 16 : 0)
            .safeAreaPadding(.bottom)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
        .onAppear { focused = true }
    }
}

/// 7 dots, 6 pt, 8 pt apart; the current one in the style's accent with a 3 pt ring.
private struct StepDotsRow: View {
    let current: Int
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        HStack(spacing: 8) {
            ForEach(1...Onboarding.stepCount, id: \.self) { i in
                Circle()
                    .fill(i == current ? style.accent : Color.controlStroke)
                    .frame(width: 6, height: 6)
                    .overlay {
                        if i == current { Circle().stroke(style.accent.opacity(0.3), lineWidth: 3).frame(width: 12, height: 12) }
                    }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(L("Step \(current) of \(Onboarding.stepCount)"))
    }
}

// MARK: - Coach mark

private struct CoachMark: View {
    let onboarding: Onboarding
    let copy: StepCopy
    let target: CGRect
    let container: CGSize

    @Environment(\.saudadeStyle) private var style
    @AccessibilityFocusState private var focused: Bool

    private let pad: CGFloat = 6           // highlight around the target
    private let arrow = CGSize(width: 18, height: 9)
    private let gap: CGFloat = 6           // highlight to arrow tip
    private let width: CGFloat = 280

    var body: some View {
        let hole = target.insetBy(dx: -pad, dy: -pad)
        // Below the target when there is room for a callout, otherwise above it.
        let below = container.height - hole.maxY > 190 || hole.minY < 190
        let calloutWidth = min(width, container.width - 32)
        let x = min(max(hole.midX - calloutWidth / 2, 16), container.width - calloutWidth - 16)
        let arrowX = min(max(hole.midX - x, 24), calloutWidth - 24)

        ZStack(alignment: .topLeading) {
            Scrim(hole: hole)
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(style.glow, lineWidth: 2)
                .shadow(color: style.glow.opacity(0.9), radius: 8)
                .frame(width: hole.width, height: hole.height)
                .offset(x: hole.minX, y: hole.minY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            callout(arrowX: arrowX, pointsUp: below)
                .frame(width: calloutWidth)
                .fixedSize(horizontal: false, vertical: true)
                // Above: sits on the bottom of the space over the target. (An alignment guide
                // here would move the whole ZStack, scrim and all.)
                .frame(height: below ? nil : max(hole.minY - gap, 0), alignment: .bottom)
                .offset(x: x, y: below ? hole.maxY + gap : 0)
        }
        .frame(width: container.width, height: container.height, alignment: .topLeading)
        .onAppear { focused = true }
    }

    private func callout(arrowX: CGFloat, pointsUp: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(copy.title)
                .saudadeFont(.headline)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($focused)
            Text(copy.body)
                .saudadeFont(.body)
                .foregroundStyle(Color.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, SaudadeSpace.s4)
            HStack(spacing: SaudadeSpace.s12) {
                Spacer(minLength: 0)
                Button("Skip") { onboarding.skip() }
                    .buttonStyle(.saudadePlain)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("onboarding-skip")
                Button(copy.action) { onboarding.next() }
                    .buttonStyle(.saudadePrimary)
                    .controlSize(.small)
                    .accessibilityIdentifier("onboarding-next")
            }
            .padding(.top, SaudadeSpace.s12)
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 12, trailing: 16))
        .background {
            CalloutShape(arrowX: arrowX, arrow: arrow, pointsUp: pointsUp, radius: 20)
                .fill(Color.surface)
                .saudadeShadow(.raised, in: CalloutShape(arrowX: arrowX, arrow: arrow, pointsUp: pointsUp, radius: 20))
        }
        .padding(pointsUp ? .top : .bottom, arrow.height)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

/// A rounded rectangle with a small arrow on its top or bottom edge at `arrowX`. The arrow
/// sits outside the rectangle, in the padding the callout leaves for it.
private struct CalloutShape: InsettableShape {
    var arrowX: CGFloat
    var arrow: CGSize
    var pointsUp: Bool
    var radius: CGFloat
    var inset: CGFloat = 0

    func inset(by amount: CGFloat) -> CalloutShape { var s = self; s.inset += amount; return s }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        var p = Path()
        p.addRoundedRect(in: r, cornerSize: CGSize(width: radius, height: radius), style: .continuous)
        let half = arrow.width / 2
        let x = r.minX + arrowX
        if pointsUp {
            p.move(to: CGPoint(x: x - half, y: r.minY + 1))
            p.addLine(to: CGPoint(x: x, y: r.minY - arrow.height))
            p.addLine(to: CGPoint(x: x + half, y: r.minY + 1))
        } else {
            p.move(to: CGPoint(x: x - half, y: r.maxY - 1))
            p.addLine(to: CGPoint(x: x, y: r.maxY + arrow.height))
            p.addLine(to: CGPoint(x: x + half, y: r.maxY - 1))
        }
        p.closeSubpath()
        return p
    }
}
