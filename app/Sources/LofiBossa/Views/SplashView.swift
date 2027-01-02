import SwiftUI

/// The splash at launch: the app icon's clay record on the dark stage. It flips up, settles and
/// keeps turning; the four note bars come up in its label one by one, and the wordmark rises in
/// under it. At the end it melts: record and stage run down together and uncover the app.
///
/// One layout for every screen: the record is sized from the window (iPhone ≈ 280 pt,
/// iPad 440–520, Mac ≈ 330) and the type follows it. It sits over the app while the library
/// loads and leaves by itself; taps go through to the app underneath. Reduce Motion: it stays
/// still, and fades.
struct SplashView: View {
    /// It has left, or is to fade now.
    var onEnd: @MainActor () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var melts: Date?

    var body: some View {
        GeometryReader { proxy in
            let disc = Self.discSize(for: proxy.size)
            let title = min(max(disc * 0.19, 48), 96)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                ClayRecordView(size: disc, isMoving: !reduceMotion, melts: melts, below: Self.below(disc, title: title, in: proxy.size))
                    .zIndex(1)      // it runs over the words
                Text(verbatim: "Saudade")
                    .font(SaudadeTextStyle.displayXL.font(size: title))
                    .tracking(-0.02 * title)
                    .foregroundStyle(Color.stageInk)
                    .padding(.top, disc * 0.23)
                    .offset(y: appeared || reduceMotion ? 0 : 14)
                    .opacity(appeared || reduceMotion ? 1 : 0)
                    .opacity(melts == nil ? 1 : 0)
                    .animation(.easeOut(duration: 0.25), value: melts)
                Text("LO-FI · BOSSA NOVA")
                    .font(.system(size: title > 70 ? 15 : 12, weight: .medium, design: .monospaced))
                    .tracking(0.06 * (title > 70 ? 15 : 12))
                    .foregroundStyle(Color.stageInk2)
                    .padding(.top, 10)
                    .offset(y: appeared || reduceMotion ? 0 : 14)
                    .opacity(appeared || reduceMotion ? 1 : 0)
                    .opacity(melts == nil ? 1 : 0)
                    .animation(.easeOut(duration: 0.25), value: melts)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            TimelineView(.animation(paused: melts == nil)) { timeline in
                MeltingEdge(way: melts.map { timeline.date.timeIntervalSince($0) / ClayRecordRenderer.Pose.meltTime } ?? 0)
                    .fill(Color.stage)
            }
            .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Saudade"))
        .task {
            guard !reduceMotion else { return }
            // With the record, which can take a moment to be ready the first time.
            _ = await ClayRecordRenderer.shared()
            withAnimation(.spring(response: 0.9, dampingFraction: 0.8).delay(0.5)) { appeared = true }
        }
        .task {
            await Self.waitWhileShown()
            if !reduceMotion {
                melts = .now
                try? await Task.sleep(for: .seconds(ClayRecordRenderer.Pose.meltTime))
            }
            onEnd()
        }
    }

    /// iPhone 390×844 → 281, iPad 1032×1376 → 520, iPad landscape → 444, Mac 1180×760 → 327.
    static func discSize(for size: CGSize) -> CGFloat {
        min(max(min(size.width * 0.72, size.height * 0.43), 200), 520)
    }

    /// From the record's middle to the bottom of the window, with some to spare for the safe area.
    private static func below(_ disc: CGFloat, title: CGFloat, in size: CGSize) -> CGFloat {
        let words = disc * 0.23 + title * 1.6 + 30
        return size.height / 2 + words / 2 + 60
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

/// What is left of the dark stage, whose upper edge runs down in round drips: 0 is all of it, 1 nothing.
struct MeltingEdge: Shape {
    var way: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for x in stride(from: rect.minX, through: rect.maxX + 3, by: 4) {
            path.addLine(to: CGPoint(x: x, y: rect.minY + Self.top(at: x - rect.midX, way, height: rect.height)))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }

    /// How far down the edge is, `x` points from the middle. Each place falls a little in its own time.
    static func top(at x: Double, _ way: Double, height: Double) -> Double {
        let wave = 0.5 + 0.32 * cos(x / 31 + 0.6) + 0.18 * cos(x / 47 - 1.3)
        let late = min(max((way - 0.12 - 0.05 * wave) / 0.83, 0), 1)
        return late * late * height * 1.02
    }
}

#Preview("iPhone") { SplashView().frame(width: 390, height: 844) }
#Preview("iPad") { SplashView().frame(width: 1032, height: 1376) }
