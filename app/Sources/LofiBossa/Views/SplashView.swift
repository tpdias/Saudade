import SwiftUI

/// The splash at launch: the app icon's clay record on the dark stage. It flips up, settles and
/// keeps turning; the four note bars come up in its label one by one, and the wordmark rises in
/// under it.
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
                ClayRecordView(size: disc, isMoving: !reduceMotion)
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
        .task {
            guard !reduceMotion else { return }
            // With the record, which can take a moment to be ready the first time.
            _ = await ClayRecordRenderer.shared()
            withAnimation(.spring(response: 0.9, dampingFraction: 0.8).delay(0.5)) { appeared = true }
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
        _ = await ClayRecordRenderer.shared()
        for _ in 0..<steps {
            try? await Task.sleep(for: step)
        }
    }
}

#Preview("iPhone") { SplashView().frame(width: 390, height: 844) }
#Preview("iPad") { SplashView().frame(width: 1032, height: 1376) }
