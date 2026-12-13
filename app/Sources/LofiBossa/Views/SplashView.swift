import SwiftUI

/// The splash at launch ("The record", docs: the Saudade splash art canvas): the app icon's
/// record on the dark stage, its grooves turning under a passing shine, the four note bars in
/// the label pulsing in the instrument colours, and the wordmark rising in under it.
///
/// One layout for every screen: the record is sized from the window (iPhone ≈ 280 pt,
/// iPad 440–520, Mac ≈ 330) and the type follows it. It sits over the app while the library
/// loads and fades out by itself; taps go through to the app underneath. Reduce Motion: it
/// stays still.
struct SplashView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        GeometryReader { proxy in
            let disc = Self.discSize(for: proxy.size)
            let title = min(max(disc * 0.19, 48), 96)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                SplashRecord(size: disc, animated: !reduceMotion)
                    .scaleEffect(appeared || reduceMotion ? 1 : 0.82)
                    .opacity(appeared || reduceMotion ? 1 : 0)
                Text(verbatim: "Saudade")
                    .font(SaudadeTextStyle.displayXL.font(size: title))
                    .tracking(-0.02 * title)
                    .foregroundStyle(Color.stageInk)
                    .padding(.top, disc * 0.23)
                    .offset(y: appeared || reduceMotion ? 0 : 14)
                    .opacity(appeared || reduceMotion ? 1 : 0)
                Text("LO-FI · BOSSA NOVA")
                    .font(.system(size: title > 70 ? 15 : 12, weight: .medium, design: .monospaced))
                    .tracking(0.06 * (title > 70 ? 15 : 12))
                    .foregroundStyle(Color.stageInk2)
                    .padding(.top, 10)
                    .offset(y: appeared || reduceMotion ? 0 : 14)
                    .opacity(appeared || reduceMotion ? 1 : 0)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.stage.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Saudade"))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.spring(response: 0.9, dampingFraction: 0.8)) { appeared = true }
        }
    }

    /// iPhone 390×844 → 281, iPad 1032×1376 → 520, iPad landscape → 444, Mac 1180×760 → 327.
    static func discSize(for size: CGSize) -> CGFloat {
        min(max(min(size.width * 0.72, size.height * 0.43), 200), 520)
    }

    /// Whether this launch shows the splash: not for UI tests (`--no-splash`) or the Mac's
    /// `--screenshot` QA pictures.
    static var isEnabled: Bool {
        let args = CommandLine.arguments
        return !args.contains("--no-splash") && !args.contains("--screenshot")
    }

    /// Waits until the splash has been on screen ~2.5 s, so the record turns and the wordmark
    /// settles before it fades. Counted in short steps on the main actor, so time the launch spends busy
    /// (loading the library, before the first frame is drawn) doesn't count: one long sleep
    /// would run out unseen behind the launch screen.
    static func waitWhileShown(steps: Int = 25, step: Duration = .milliseconds(100)) async {
        for _ in 0..<steps {
            try? await Task.sleep(for: step)
        }
    }
}

/// The record: grooves, a moving shine, the glowing label ring and four pulsing bars.
private struct SplashRecord: View {
    let size: CGFloat
    let animated: Bool

    private static let bars: [Color] = [.trackPiano, .trackGuitar, .trackBass, .trackDrums]

    var body: some View {
        TimelineView(.animation(paused: !animated)) { timeline in
            let t = animated ? timeline.date.timeIntervalSinceReferenceDate : 0
            let label = size * 0.43
            ZStack {
                grooves
                    .overlay {
                        AngularGradient(stops: [
                            .init(color: .white.opacity(0), location: 0),
                            .init(color: .white.opacity(0.11), location: 0.08),
                            .init(color: .white.opacity(0), location: 0.17),
                            .init(color: .white.opacity(0), location: 0.5),
                            .init(color: .white.opacity(0.08), location: 0.58),
                            .init(color: .white.opacity(0), location: 0.67),
                        ], center: .center)
                        .clipShape(Circle())
                    }
                    .rotationEffect(.degrees(t.truncatingRemainder(dividingBy: 6) / 6 * 360))
                Circle()
                    .fill(Color.lofiBand)
                    .overlay(Circle().strokeBorder(Color.lofiGlow, lineWidth: max(size * 0.021, 6)))
                    .frame(width: label, height: label)
                HStack(spacing: label * 0.058) {
                    ForEach(Self.bars.indices, id: \.self) { i in
                        let phase = (t / 1.2 + Double(i) * 0.25) * 2 * .pi
                        let scale = animated ? 0.675 - 0.325 * cos(phase) : 1
                        RoundedRectangle(cornerRadius: label * 0.025)
                            .fill(Self.bars[i])
                            .frame(width: label * 0.075, height: label * 0.367)
                            .scaleEffect(x: 1, y: scale)
                    }
                }
            }
            .frame(width: size, height: size)
            .shadow(color: Color.lofiGlow.opacity(animated ? 0.12 + 0.13 * (1 - cos(t / 3.2 * 2 * .pi)) : 0.18),
                    radius: size * 0.2)
        }
        .accessibilityHidden(true)
    }

    /// Dark vinyl with fine concentric grooves.
    private var grooves: some View {
        Canvas { context, canvasSize in
            let rect = CGRect(origin: .zero, size: canvasSize)
            context.fill(Path(ellipseIn: rect), with: .color(Color(red: 0.043, green: 0.035, blue: 0.086)))
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let step = max(canvasSize.width / 112, 2.5)
            var r = canvasSize.width / 2 - step / 2
            while r > canvasSize.width * 0.22 {
                let ring = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
                context.stroke(ring, with: .color(Color(red: 0.09, green: 0.075, blue: 0.165)), lineWidth: step * 0.6)
                r -= step
            }
        }
    }
}

#Preview("iPhone") { SplashView().frame(width: 390, height: 844) }
#Preview("iPad") { SplashView().frame(width: 1032, height: 1376) }
