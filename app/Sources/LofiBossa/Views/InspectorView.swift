import SwiftUI

/// Inspector: Sound tab (three EffectCards), Versions tab (history list) and Talk (the song chat).
struct InspectorView: View {
    @Bindable var model: ProjectViewModel

    var body: some View {
        VStack(spacing: 0) {
            SaudadePicker("Inspector", selection: $model.inspectorTab, options: InspectorTab.allCases) {
                $0 == .talk ? TalkBadge.title(hasNote: model.chat.currentNote != nil) : Text(LocalizedStringKey($0.rawValue))
            }
            .padding(SaudadeSpace.s16)
            switch model.inspectorTab {
            case .sound: SoundTab(model: model)
            case .versions: VersionsTab(model: model)
            case .talk: TalkView(model: model)
            }
        }
        .background(Color.surface)
        .saudadeStyle(model.project.style)
    }
}

/// Sound: the song's recipe for the next take, then the mix and the background. Value rows with
/// short labels; what each one does is in its tooltip.
struct SoundTab: View {
    @Bindable var model: ProjectViewModel
    @State private var showSongSettings = false

    private var effects: MixEffects { model.currentEffects }
    private var defaults: MixEffects { model.project.style.defaultEffects }

    /// One effect's amount; setting it keeps every other part of the mix (the background too).
    private func binding(_ key: WritableKeyPath<MixEffects, Double>) -> Binding<Double> {
        Binding(get: { effects[keyPath: key] }, set: { var e = effects; e[keyPath: key] = $0; model.setEffects(e) })
    }

    var body: some View {
        ScrollViewReader { reader in
            tab.task(id: model.wantsSongMix) {
                guard model.wantsSongMix else { return }
                try? await Task.sleep(for: .milliseconds(50))   // once laid out, if it has just appeared
                withAnimation { reader.scrollTo(Self.mix, anchor: .top) }
                model.wantsSongMix = false
            }
        }
    }

    private static let mix = "mix"

    private var tab: some View {
        StillAwareScroll {
            VStack(alignment: .leading, spacing: SaudadeSpace.s20) {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHead("Song")
                    VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                        HStack {
                            Text("Style").saudadeFont(.body).foregroundStyle(Color.ink)
                            Spacer(minLength: SaudadeSpace.s8)
                            SaudadePicker("Style", selection: Binding(get: { model.project.style }, set: { model.setStyle($0) }),
                                          options: Array(MusicStyle.allCases)) { Text($0.shortTitle) }
                                .frame(maxWidth: 160)
                                .accessibilityIdentifier("style-picker")
                        }
                        Text("Applies to the next take.").saudadeFont(.caption).foregroundStyle(Color.ink3)
                    }
                    .help("The style of the next take. The takes you have stay as they are.")
                    .padding(.vertical, SaudadeSpace.s4)
                    .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 1) }
                    ValueSlider(title: "Length",
                                value: Binding(get: { model.project.lengthSeconds }, set: { model.setLength($0) }),
                                range: 15...180, step: 15, format: formatTimecode,
                                help: "How long the next take is")
                    ValueSlider(title: "Busyness",
                                value: Binding(get: { model.project.songBusyness }, set: { model.setBusyness($0) }),
                                defaultValue: Project.defaultBusyness,
                                help: "How many notes the model may play, sparse to everything. Your own edits are never limited.",
                                accessibilityIdentifier: "busyness")
                    row("Key and Feel") {
                        Button { showSongSettings.toggle() } label: {
                            HStack(spacing: 4) {
                                Text(verbatim: model.musicSummary).saudadeFont(.readout)
                                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                            }
                        }
                        .buttonStyle(.saudadePlain)
                        .popover(isPresented: $showSongSettings, arrowEdge: .leading) { SongSettingsPopover(model: model) }
                        .help("Key, note length, tempo, groove and dynamics for the next take or rewrite")
                        .accessibilityIdentifier("songSettings")
                        .accessibilityLabel("Song settings")
                        .accessibilityValue(model.musicSummary)
                    }
                    row("Seed") { SeedField(model: model).frame(maxWidth: 140) }
                    row("Model") { ModelPopup(model: model) }
                }
                OlderVersionNote(model: model)
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        SectionHead("Mix")
                        Spacer()
                        if !model.effectsAreAtStyleDefault {
                            Button("Reset", action: model.resetEffectsToStyleDefault)
                                .buttonStyle(.saudadePlain).controlSize(.small)
                                .accessibilityHint("Puts the mix effects back to the style's defaults")
                        }
                    }
                    EffectCard(title: "Warmth", caption: "Low-pass filter on the whole mix", symbol: "thermometer.sun",
                               amount: binding(\.warmth), defaultValue: defaults.warmth)
                    EffectCard(title: "Reverb", caption: "Space and depth on the whole mix", symbol: "waveform.path.ecg",
                               amount: binding(\.reverb), defaultValue: defaults.reverb)
                    EffectCard(title: "Vinyl", caption: "Hiss and crackle", symbol: "circle.dotted",
                               amount: binding(\.vinyl), defaultValue: defaults.vinyl)
                    EffectCard(title: "Wobble", caption: "Wow and flutter: the pitch drifts like an old tape",
                               symbol: "water.waves", amount: binding(\.wobble), defaultValue: defaults.wobble)
                    EffectCard(title: "Pump", caption: "The band ducks under each kick and swells back",
                               symbol: "metronome", amount: binding(\.pump), defaultValue: defaults.pump)
                    EffectCard(title: "Tape", caption: "Tape tone and soft saturation on the whole mix",
                               symbol: "recordingtape", amount: binding(\.tape), defaultValue: defaults.tape)
                }
                .disabled(model.mixBlocker != nil)
                .id(Self.mix)
                BackgroundSoundSection(model: model)
                    .disabled(model.mixBlocker != nil)
            }
            .padding(.horizontal, SaudadeSpace.s16)
            .padding(.bottom, SaudadeSpace.s16)
        }
    }

    private func row<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(title).saudadeFont(.body).foregroundStyle(Color.ink)
            Spacer(minLength: SaudadeSpace.s8)
            content()
        }
        .frame(minHeight: SaudadePlatform.current.isTouch ? 44 : 32)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }
}

struct VersionsTab: View {
    @Bindable var model: ProjectViewModel

    private var groups: [(day: Date, versions: [Version])] {
        let cal = Calendar.current
        let sorted = model.project.versions.sorted { $0.number > $1.number }
        var out: [(Date, [Version])] = []
        for v in sorted {
            let day = cal.startOfDay(for: v.createdAt)
            if out.last?.0 == day { out[out.count - 1].1.append(v) } else { out.append((day, [v])) }
        }
        return out.map { ($0.0, $0.1) }
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .none; return f
    }()
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .none; f.timeStyle = .short; return f
    }()

    var body: some View {
        StillAwareScroll {
            if model.project.versions.isEmpty {
                EmptyStateView(title: "No versions yet", message: "Generate a take to start the history.")
                    .padding(SaudadeSpace.s16)
                    .padding(.top, SaudadeSpace.s20)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(groups, id: \.day) { group in
                        Text(Self.dayFormatter.string(from: group.day))
                            .textCase(.uppercase).saudadeFont(.label).foregroundStyle(Color.ink3)
                            .padding(.horizontal, SaudadeSpace.s16).padding(.top, SaudadeSpace.s12).padding(.bottom, SaudadeSpace.s4)
                        ForEach(group.versions) { version in
                            VersionRow(version: version, isCurrent: version.id == model.project.currentVersionID,
                                      isListening: version.id == model.listeningVersionID,
                                      onPlay: { model.listen(to: version) },
                                      onToggleKept: { model.toggleKept(version) })
                        }
                    }
                }
                .padding(.bottom, SaudadeSpace.s16)
            }
        }
    }
}

private struct VersionRow: View {
    let version: Version
    let isCurrent: Bool
    let isListening: Bool
    let onPlay: () -> Void
    let onToggleKept: () -> Void
    @Environment(\.saudadeStyle) private var style

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .none; f.timeStyle = .short; return f
    }()

    var body: some View {
        HStack(spacing: SaudadeSpace.s8) {
            HStack(spacing: 2) {
                ForEach(version.snapshot.trackIDs) { id in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(version.changedTracks.contains(id) ? id.inkColor : Color.controlStroke)
                        .frame(width: 4, height: 16)
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(version.kind.title).saudadeFont(.body).foregroundStyle(Color.ink).lineLimit(1)
                HStack(spacing: 4) {
                    Text(verbatim: "\(version.number) · \(Self.timeFormatter.string(from: version.createdAt))")
                        .saudadeFont(.readout).foregroundStyle(Color.ink2)
                    if isCurrent { Badge(text: "Current", tint: style.accent) }
                    else if isListening { Badge(text: "Listening", tint: .ink2) }
                }
            }
            Spacer()
            Button(action: onToggleKept) {
                Image(systemName: version.isKept ? "star.fill" : "star")
                    .foregroundStyle(version.isKept ? style.accent : Color.ink3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(version.isKept ? "Unkeep version \(version.number)" : "Keep version \(version.number)")
            .accessibilityHint("Kept versions are never pruned from the history")
            Button(action: onPlay) { Image(systemName: "play.fill") }
                .buttonStyle(.plain).foregroundStyle(Color.ink2)
                .accessibilityIdentifier("version-play-\(version.number)")
                .accessibilityLabel("Listen to version \(version.number)")
        }
        .padding(.horizontal, SaudadeSpace.s16).padding(.vertical, 6)
        .background(isCurrent ? style.wash : .clear)
        .overlay(alignment: .leading) { if isCurrent { Rectangle().fill(style.accent).frame(width: 2) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Version \(version.number), \(version.kind.title)")
        .accessibilityValue(isCurrent ? "Current" : (isListening ? "Listening" : ""))
    }
}

private struct Badge: View {
    let text: LocalizedStringKey
    let tint: Color
    var body: some View {
        Text(text).saudadeFont(.caption)
            .foregroundStyle(tint)
    }
}
