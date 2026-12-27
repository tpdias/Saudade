import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Back to start, play/pause, loop and the time, on a strip that continues the stage
/// (components/Transport). The play disc is the only filled circle in the app. The generator's
/// state shows as text only when it isn't ready: Starting…, Offline or Failed.
struct StageTransport: View {
    @Bindable var model: ProjectViewModel
    var metrics: StageMetrics = .current
    @Environment(\.saudadeStyle) private var style
    @State private var width: CGFloat = 1000

    private var hasSong: Bool { model.displayedSnapshot != nil }

    var body: some View {
        HStack(spacing: SaudadeSpace.s16) {
            HStack(spacing: SaudadeSpace.s8) {
                Button { model.seek(to: 0) } label: { Image(systemName: "backward.end.fill") }
                    .buttonStyle(StageIconButtonStyle(size: metrics.transportButton))
                    .disabled(!hasSong)
                    .help("Go to start (⌥⌘←)")
                    .accessibilityLabel("Go to start")
                    .accessibilityShowsLargeContentViewer { Label("Go to start", systemImage: "backward.end.fill") }
                Button(action: togglePlay) {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .offset(x: model.isPlaying ? 0 : 1.5)   // optical centre of the triangle
                }
                .buttonStyle(.saudadePlayDisc)
                .disabled(!hasSong)
                .keyboardShortcut(.space, modifiers: [])
                .help(model.isPlaying ? L("Pause (Space)") : L("Play (Space)"))
                .accessibilityIdentifier("play")
                .accessibilityLabel(model.isPlaying ? L("Pause") : L("Play"))
                .accessibilityInputLabels(["Play", "Pause", "Play music"])
                .accessibilityShowsLargeContentViewer {
                    Label(model.isPlaying ? "Pause" : "Play", systemImage: model.isPlaying ? "pause.fill" : "play.fill")
                }
                Button(action: toggleLoop) { Image(systemName: "repeat") }
                    .buttonStyle(StageIconButtonStyle(size: metrics.transportButton, isOn: model.isLoopEnabled))
                    .disabled(model.loopRange == nil)
                    .help("Loop the range in the ruler (⌘L)")
                    .accessibilityLabel("Loop")
                    .accessibilityValue(model.isLoopEnabled ? L("On") : L("Off"))
                    .accessibilityAddTraits(model.isLoopEnabled ? .isSelected : [])
                    .accessibilityShowsLargeContentViewer { Label("Loop", systemImage: "repeat") }
            }

            (Text(verbatim: formatTimecode(model.position)).foregroundStyle(Color.sgInk)
             + Text(verbatim: " / \(formatTimecode(model.duration))").foregroundStyle(Color.sgInk2))
                .saudadeFont(.timecode)
                .monospacedDigit()
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Position")
                .accessibilityValue("\(formatTimecode(model.position)) of \(formatTimecode(model.duration))")

            Spacer(minLength: SaudadeSpace.s16)

            if let range = model.loopRange {
                HStack(spacing: SaudadeSpace.s4) {
                    // Where there is no room for the times, the ruler shows them.
                    if width >= 900 {
                        Text(verbatim: "\(formatTimecode(range.lowerBound))–\(formatTimecode(range.upperBound))")
                            .saudadeFont(.readout)
                            .lineLimit(1)
                            .fixedSize()
                            .foregroundStyle(model.isLoopEnabled ? style.stageGlow : Color.sgInk2)
                            .accessibilityLabel("Loop range")
                            .accessibilityValue("\(formatTimecode(range.lowerBound)) to \(formatTimecode(range.upperBound))")
                    }
                    Button { model.clearLoop() } label: { Image(systemName: "xmark") }
                        .buttonStyle(StageIconButtonStyle(size: metrics.isTouch ? SaudadeSize.Touch.hit : 22))
                        .help("Clear the loop range")
                        .accessibilityLabel("Clear loop")
                }
            }

            GeneratorStateText(status: model.status, phase: model.phase, writtenUpTo: model.writtenUpTo, of: model.duration)
            StageModePicker(model: model, isNarrow: width < 640)
        }
        .padding(.horizontal, SaudadeSpace.contentInset)
        .frame(minWidth: 0, maxWidth: .infinity)   // the room there is, not what the row would like
        .frame(height: SaudadeSize.transportHeight())
        .background(style.transportGround)
        .mixerInvitation(model, fromEnd: SaudadeSpace.contentInset + (width < 640 ? 22 : 42), open: model.openMixer)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
    }

    private func togglePlay() {
        model.togglePlay()
        StageHaptics.impactLight()
    }

    private func toggleLoop() {
        model.toggleLoop()
        StageHaptics.selection()
    }
}

/// Notes or the Mixer, in the same place. A narrow window shows them as symbols.
private struct StageModePicker: View {
    let model: ProjectViewModel
    let isNarrow: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Mode: CaseIterable { case notes, mixer }

    var body: some View {
        let mode = Binding<Mode>(get: { model.isMixerOpen ? .mixer : .notes }, set: { new in
            withAnimation(SaudadeMotion.animation(SaudadeMotion.moveAnimation, reduceMotion: reduceMotion)) {
                new == .mixer ? model.openMixer() : model.closeMixer()
            }
        })
        SaudadePicker("View", selection: mode, options: Mode.allCases,
                      symbol: isNarrow ? { $0 == .notes ? "pianokeys" : "slider.vertical.3" } : nil) {
            Text($0 == .notes ? "Notes" : "Mixer")
        }
        .frame(width: isNarrow ? 88 : SaudadePlatform.current.isTouch ? 190 : 160)
        .disabled(model.displayedSnapshot == nil || !model.canOpenMixer)
        .help(model.writingBlocker ?? L("The song's notes, or the Mixer with each instrument's sound (⌥⌘X)"))
        .accessibilityIdentifier("stage-mode")
    }
}

/// The generator's state when it isn't ready, as text with its status glyph. Nothing when all is
/// well: there is no "Generator ready" indicator.
struct GeneratorStateText: View {
    let status: GeneratorStatus
    var phase: GenerationPhase = .idle
    /// A long take written in parts: how far it is, of how long.
    var writtenUpTo: Double? = nil
    var of: Double = 0

    var body: some View {
        switch (status, phase) {
        case (.ready, .generating) where writtenUpTo != nil:
            HStack(spacing: SaudadeSpace.s8) {
                ProgressView().controlSize(.small)
                Text("Writing… \(formatTimecode(writtenUpTo ?? 0)) of \(formatTimecode(of))").monospacedDigit()
            }
            .modifier(StateTextStyle())
            .help("Playing what's written; the rest follows. Stop keeps your current take.")
        case (.starting, _), (.loadingModel, _):
            HStack(spacing: SaudadeSpace.s8) {
                ProgressView().controlSize(.small)
                Text(status.waitingLabel)
            }
            .modifier(StateTextStyle())
        case (.offline, _):
            Label { Text("Offline").fixedSize() } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.statusCaution)
            }
            .modifier(StateTextStyle())
        case (.ready, .failed):
            Label { Text("Failed") } icon: {
                Image(systemName: "xmark.octagon.fill").foregroundStyle(Color.statusFailure)
            }
            .modifier(StateTextStyle())
        default:
            EmptyView()
        }
    }

    private struct StateTextStyle: ViewModifier {
        func body(content: Content) -> some View {
            content.saudadeFont(.label).foregroundStyle(Color.sgInk2)
                .accessibilityElement(children: .combine)
        }
    }
}

/// Icon buttons on the stage (back, loop, clear): `stage-ink-2` glyphs, a faint lift on hover and
/// press; when on, the glyph is the glow on 16% glow.
struct StageIconButtonStyle: ButtonStyle {
    var size: CGFloat = 32
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        StyledBody(configuration: configuration, size: size, isOn: isOn)
    }

    private struct StyledBody: View {
        let configuration: ButtonStyleConfiguration
        let size: CGFloat
        let isOn: Bool
        @Environment(\.saudadeStyle) private var style
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused
        @State private var hovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: SaudadeRadius.control, style: .continuous)
            configuration.label
                .font(.system(size: size >= 40 ? 17 : 13, weight: .semibold))
                .foregroundStyle(isOn ? style.stageGlow : (hovered || configuration.isPressed ? Color.sgInk : .sgInk2))
                .frame(width: size, height: size)
                .background(shape.fill(isOn ? style.stageGlow.opacity(0.16)
                                       : Color.sgInk.opacity(configuration.isPressed ? 0.12 : (hovered ? 0.06 : 0))))
                .saudadeHitTarget(shape)
                .opacity(isEnabled ? 1 : 0.4)
                .saudadeFocusRing(isFocused, in: shape, onStage: true)
                .focusEffectDisabled()
                .onHover { hovered = $0 }
        }
    }
}

/// iOS haptics from the README ("Haptics"). On the Mac only what is chosen or lands in a place
/// is felt, on a trackpad that can.
enum StageHaptics {
    static func impactLight() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
    static func impactMedium() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }
    static func selection() {
        #if os(iOS)
        UISelectionFeedbackGenerator().selectionChanged()
        #else
        tap(.alignment)
        #endif
    }
    /// Something dragged came to rest in a place made for it.
    static func landed() {
        #if os(iOS)
        impactLight()
        #else
        tap(.alignment)
        #endif
    }
    #if os(macOS)
    private static func tap(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        if Haptics.areOn { NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now) }
    }
    #endif
}
