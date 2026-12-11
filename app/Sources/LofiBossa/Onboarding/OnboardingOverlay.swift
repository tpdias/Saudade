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
                            body: "Saudade writes **piano, guitar, bass and drums** for you, right on this device. Let's make your first one.",
                            action: "Start")
        case .newSong:
            return StepCopy(title: "New song", body: "Every song starts here.", action: "New Song", target: .newSong)
        case .mood:
            return StepCopy(title: "Pick a mood",
                            body: "Each mood sets the **tempo, key and sound**. Let's start with **Rainy study**.",
                            action: "Rainy Study", target: .moods)
        case .name:
            return StepCopy(title: "Name it", body: "Give your song a **name**, or keep this one.", target: .name)
        case .settings:
            switch onboarding.settingsPart {
            case .song:
                return StepCopy(title: "Song", body: "How **long** it is, and its **style**: Lo-Fi at night, Bossa Nova by day.",
                                target: .section(.song))
            case .feel:
                return StepCopy(title: "Feel",
                                body: "How **busy** it is, how long the **notes ring**, how tight the **groove** and how much it **breathes**.",
                                target: .section(.feel))
            case .keyAndTempo:
                return StepCopy(title: "Key and tempo", body: "Leave them on **Auto** and the model chooses, or set your own.",
                                target: .section(.keyAndTempo))
            case .sound:
                return StepCopy(title: "Sound",
                                body: "**Rain**, **sea** or a soft noise under the music. Tap **?** next to any section to learn more.",
                                target: .section(.sound))
            }
        case .generate:
            return StepCopy(title: "Generate",
                            body: "It has been **writing this song** since you opened the app, so it's nearly ready.",
                            action: "Generate", target: .generate)
        case .done:
            return StepCopy(title: "You're all set",
                            body: "Your song plays **as soon as it's written**. Shape it in **Sound**; every change is kept in **Versions**.",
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

    @Environment(\.saudadeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var focused: Bool
    @State private var appeared = false

    /// The character on top of the card: the DJ to start, the writer while it writes, the
    /// headphones at the end.
    private var art: CharacterArt {
        switch step { case .welcome: .dj; case .done: .vibing; default: .thinking }
    }

    var body: some View {
        ZStack(alignment: compact ? .bottom : .center) {
            Scrim()
            VStack(alignment: .leading, spacing: 0) {
                StepDotsRow(current: step.rawValue)
                    .padding(.bottom, SaudadeSpace.s16)
                Text(copy.title)
                    .saudadeFont(.displayM)
                    .fontWeight(.bold)
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($focused)
                Text(copy.body)
                    .saudadeFont(.body)
                    .fontWeight(.medium)
                    .foregroundStyle(.white.opacity(0.9))
                    .tint(style.glow)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, SaudadeSpace.s8)
                HStack {
                    if step != .done {
                        Button("Skip") { onboarding.skip() }
                            .buttonStyle(OnboardingSkipStyle())
                            .keyboardShortcut(.cancelAction)
                            .accessibilityIdentifier("onboarding-skip")
                    }
                    Spacer(minLength: SaudadeSpace.s12)
                    Button(copy.action) { onboarding.next() }
                        .buttonStyle(OnboardingNextStyle())
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("onboarding-next")
                }
                .padding(.top, SaudadeSpace.s20)
            }
            .padding(24)
            .padding(.top, 36)   // room for the character
            .frame(maxWidth: compact ? .infinity : 420, alignment: .leading)
            .background { OnboardingBubbleFill(radius: 24) }
            .overlay(alignment: .top) {
                CharacterView(art: art, isPlaying: true, glow: style.glow)
                    .frame(height: 96)
                    .offset(y: -52)
                    .scaleEffect(appeared || reduceMotion ? 1 : 0.6, anchor: .bottom)
                    .opacity(appeared || reduceMotion ? 1 : 0)
            }
            .scaleEffect(appeared || reduceMotion ? 1 : 0.94)
            .opacity(appeared || reduceMotion ? 1 : 0)
            .padding(.horizontal, 16)
            .padding(.bottom, compact ? 16 : 0)
            .padding(.top, 56)
            .safeAreaPadding(.bottom)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
        .onAppear {
            focused = true
            withAnimation(.spring(response: 0.5, dampingFraction: 0.72)) { appeared = true }
        }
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
    @Environment(\.saudadeStyle) private var style
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .bold, design: .rounded))
            .foregroundStyle(style.onGlow)
            .padding(.horizontal, 18).padding(.vertical, 8)
            .background(Capsule().fill(style.glow))
            .shadow(color: style.glow.opacity(0.6), radius: configuration.isPressed ? 4 : 10)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

private struct OnboardingSkipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.5 : 0.75))
            .padding(.vertical, 6)
    }
}

/// A hand that taps the target: it bobs onto it, presses and lifts, with a ripple under the tap.
private struct TapHand: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            let phase = (t.truncatingRemainder(dividingBy: 1.6)) / 1.6   // 0...1 per tap
            // Down on the target at 0.45, press, then lift away.
            let reach = phase < 0.45 ? easeOut(phase / 0.45) : (phase < 0.6 ? 1 : 1 - easeOut((phase - 0.6) / 0.4))
            let press = phase > 0.4 && phase < 0.62 ? 1.0 : 0.0
            ZStack {
                Circle()
                    .stroke(style.glow, lineWidth: 3)
                    .frame(width: 44, height: 44)
                    .scaleEffect(0.4 + (phase > 0.45 ? (phase - 0.45) / 0.55 * 1.4 : 0))
                    .opacity(phase > 0.45 ? 1 - (phase - 0.45) / 0.55 : 0)
                Image(systemName: "hand.tap.fill")
                    .font(.system(size: 38))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.45), radius: 5, y: 3)
                    .shadow(color: style.glow.opacity(0.9), radius: 10)
                    .scaleEffect(1 - 0.12 * press, anchor: .topLeading)
                    .offset(x: 26 * (1 - reach), y: 34 * (1 - reach))
                    .opacity(0.35 + 0.65 * reach)
                    .offset(x: 14, y: 20)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func easeOut(_ x: Double) -> Double { 1 - pow(1 - min(max(x, 0), 1), 3) }
}

/// 7 dots, 6 pt, 8 pt apart; the current one in the style's accent with a 3 pt ring.
private struct StepDotsRow: View {
    let current: Int
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        HStack(spacing: 8) {
            ForEach(1...Onboarding.stepCount, id: \.self) { i in
                Circle()
                    .fill(i == current ? style.glow : (i < current ? style.glow.opacity(0.55) : Color.white.opacity(0.28)))
                    .frame(width: 6, height: 6)
                    .overlay {
                        if i == current { Circle().stroke(style.glow.opacity(0.4), lineWidth: 3).frame(width: 12, height: 12) }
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
    @State private var appeared = false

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
            PulsingRing(size: hole.size)
                .offset(x: hole.minX, y: hole.minY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            TapHand()
                .frame(width: 80, height: 80)
                .position(x: hole.midX + min(hole.width * 0.18, 30), y: hole.midY + min(hole.height * 0.18, 18))
                .allowsHitTesting(false)
            callout(arrowX: arrowX, pointsUp: below)
                .frame(width: calloutWidth)
                .fixedSize(horizontal: false, vertical: true)
                // Above: sits on the bottom of the space over the target. (An alignment guide
                // here would move the whole ZStack, scrim and all.)
                .frame(height: below ? nil : max(hole.minY - gap, 0), alignment: .bottom)
                .offset(x: x, y: below ? hole.maxY + gap : 0)
                .scaleEffect(appeared ? 1 : 0.9, anchor: below ? .top : .bottom)
                .opacity(appeared ? 1 : 0)
        }
        .frame(width: container.width, height: container.height, alignment: .topLeading)
        .onAppear {
            focused = true
            withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { appeared = true }
        }
    }

    private func callout(arrowX: CGFloat, pointsUp: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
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
            HStack(spacing: SaudadeSpace.s12) {
                Spacer(minLength: 0)
                Button("Skip") { onboarding.skip() }
                    .buttonStyle(OnboardingSkipStyle())
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("onboarding-skip")
                Button(copy.action) { onboarding.next() }
                    .buttonStyle(OnboardingNextStyle())
                    .accessibilityIdentifier("onboarding-next")
            }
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
        .accessibilityAddTraits(.isModal)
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
