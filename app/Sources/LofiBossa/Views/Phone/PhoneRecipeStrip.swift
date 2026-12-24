import SwiftUI

#if os(iOS)
// The recipe for the next take: style, length, seed, key and the song settings. On iPhone they
// live in the Next Take sheet (`PhoneNextTakeSheet`); the iPhone Duo's song page keeps them as a
// strip of small controls (`PhoneRecipeStrip`).

/// A small control in the Duo strip: 36 pt, `radius-tile` (not a capsule: capsules are only for
/// band actions and the play disc), 1 pt `control-stroke`; selected fills with the style wash.
struct PhoneChipStyle: ButtonStyle {
    var isOn = false
    func makeBody(configuration: Configuration) -> some View { ChipBody(configuration: configuration, isOn: isOn) }

    private struct ChipBody: View {
        let configuration: ButtonStyleConfiguration
        let isOn: Bool
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.saudadeStyle) private var style
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: SaudadeRadius.tile, style: .continuous)
            configuration.label
                .font(.subheadline.weight(.medium))   // grows with Dynamic Type
                .lineLimit(1)
                .foregroundStyle(isEnabled ? Color.ink : Color.ink3)
                .padding(.horizontal, SaudadeSpace.s12)
                .frame(minHeight: 36)
                .background(shape.fill(isOn ? style.wash : (configuration.isPressed ? Color.surfaceSunk : .clear)))
                .overlay(shape.strokeBorder(isOn ? style.accent : Color.controlStroke, lineWidth: SaudadeStroke.control))
                .saudadeHitTarget(shape)
        }
    }
}

/// The Duo strip: Style, Length, Seed and song settings, then Generate.
struct PhoneRecipeStrip: View {
    @Bindable var model: ProjectViewModel
    @State private var showLength = false
    @State private var showSeed = false
    @State private var showSettings = false

    private var isWaiting: Bool { !model.status.acceptsJobs || model.writingBlocker != nil }

    var body: some View {
        HStack(spacing: SaudadeSpace.s8) {
            ScrollView(.horizontal) {
                HStack(spacing: SaudadeSpace.s8) {
                    Menu {
                        Picker("Style", selection: Binding(get: { model.project.style }, set: { model.setStyle($0) })) {
                            ForEach(MusicStyle.allCases) { Text($0.title).tag($0) }
                        }
                    } label: {
                        Label(model.project.style.title, systemImage: "chevron.down").labelStyle(.titleOnly)
                    }
                    .buttonStyle(PhoneChipStyle())
                    .accessibilityLabel("Style, \(model.project.style.title)")

                    Button { showLength = true } label: { Text(formatTimecode(model.project.lengthSeconds)).monospacedDigit() }
                        .buttonStyle(PhoneChipStyle())
                        .accessibilityLabel("Length, \(formatTimecode(model.project.lengthSeconds))")
                        .popover(isPresented: $showLength) {
                            PhoneLengthControl(model: model).padding(SaudadeSpace.s16).frame(width: 280)
                                .presentationCompactAdaptation(.popover)
                        }

                    Button { showSeed = true } label: {
                        Label { (model.displaySeed.map { Text(verbatim: String($0)) } ?? Text("Random")).monospacedDigit() }
                            icon: { Image(systemName: "dice") }
                    }
                    .buttonStyle(PhoneChipStyle(isOn: model.isDiceOn))
                    .accessibilityLabel(model.displaySeed.map { L("Seed, \($0)") } ?? L("Seed, random"))
                    .accessibilityIdentifier("seed-chip")
                    .popover(isPresented: $showSeed) {
                        PhoneSeedControls(model: model).padding(SaudadeSpace.s16).frame(width: 300)
                            .presentationCompactAdaptation(.popover)
                    }

                    Button { showSettings = true } label: {
                        Label(model.musicSummary, systemImage: "tuningfork")
                    }
                    .buttonStyle(PhoneChipStyle())
                    .accessibilityLabel("Key and settings")
                    .accessibilityIdentifier("songSettings")
                    .popover(isPresented: $showSettings) {
                        ScrollView { PhoneSongSettings(model: model).padding(SaudadeSpace.s16) }
                            .frame(width: 320, height: 420)
                            .presentationCompactAdaptation(.popover)
                    }

                    if model.project.hasGenerated {
                        Button("Extend", systemImage: "arrow.right.to.line") { model.extend() }
                            .buttonStyle(PhoneChipStyle())
                            .disabled(!model.canExtend || isWaiting)
                            .accessibilityIdentifier("extend")
                    }
                }
                .padding(.vertical, SaudadeSpace.s4)
                .padding(.horizontal, SaudadeSpace.s16)
            }
            .scrollIndicators(.hidden)

            Button(model.project.hasGenerated ? L("New Take") : L("Generate")) { model.generate() }
                .buttonStyle(.saudadePrimary)
                .controlSize(.small)
                .disabled(model.isGeneratorBusy || isWaiting || !model.canGenerate)
                .accessibilityIdentifier("generate")
                .padding(.trailing, SaudadeSpace.s16)
        }
        .padding(.vertical, SaudadeSpace.s8)
    }
}

/// Length for the next take: a value row, 15 s steps.
struct PhoneLengthControl: View {
    @Bindable var model: ProjectViewModel
    var body: some View {
        PhoneValueRow(title: L("Length"),
                      value: Binding(get: { model.project.lengthSeconds }, set: { model.setLength($0) }),
                      range: 15...180, step: 15, format: { formatTimecode($0) })
    }
}

/// The seed: new every take (dice) or a pinned number, and Copy. The rule (same seed, style,
/// length and model write the same song) is in the hint.
struct PhoneSeedControls: View {
    @Bindable var model: ProjectViewModel
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
            Toggle(isOn: Binding(
                get: { model.isDiceOn },
                set: { on in
                    if on { model.clearPinnedSeed() } else if let s = model.displaySeed ?? UInt32(text) { model.pinSeed(s) }
                    else { model.pinSeed(UInt32.random(in: 0...99999)) }
                    text = model.displaySeed.map(String.init) ?? ""
                    PhoneHaptics.selection()
                })) {
                Label("New Seed Every Take", systemImage: "dice")
            }
            .frame(minHeight: SaudadeSize.Phone.hit)
            .accessibilityHint("The same seed, style, length and model write the same song")
            HStack(spacing: SaudadeSpace.s8) {
                TextField("Random", text: $text)
                    .keyboardType(.numberPad)
                    .font(.saudade(.readout))
                    .focused($focused)
                    .padding(.horizontal, SaudadeSpace.s12)
                    .frame(minHeight: SaudadeSize.Phone.hit)
                    .background(Color.surfaceSunk, in: RoundedRectangle(cornerRadius: SaudadeRadius.tile, style: .continuous))
                    .onSubmit(commit)
                    .onChange(of: focused) { _, f in if !f { commit() } }
                    .accessibilityLabel("Seed")
                Button("Copy", systemImage: "doc.on.doc", action: model.copySeedToPasteboard)
                    .buttonStyle(.saudadeSecondary)
                    .disabled(model.displaySeed == nil)
            }
        }
        .onAppear { text = model.displaySeed.map(String.init) ?? "" }
    }

    private func commit() {
        if let v = UInt32(text.trimmingCharacters(in: .whitespaces)), v != model.project.pinnedSeed { model.pinSeed(v) }
    }
}

/// Key, strict key, busyness and note length for the next take or rewrite, then the shared
/// tempo / groove / dynamics controls.
struct PhoneSongSettings: View {
    @Bindable var model: ProjectViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
            HStack {
                Text("Key").saudadeFont(.body)
                Spacer()
                Picker("Key", selection: Binding(get: { model.project.key ?? "Auto" },
                                                 set: { model.setKey($0 == "Auto" ? nil : $0) })) {
                    Text(model.project.key == nil && model.displayedKey != nil ? L("Auto (\(MusicKey.display(model.displayedKey!)))") : L("Auto")).tag("Auto")
                    ForEach(MusicKey.names, id: \.self) { Text(verbatim: MusicKey.display($0)).tag($0) }
                }
                .pickerStyle(.menu)
            }
            .frame(minHeight: SaudadeSize.Phone.hit)
            Toggle("In Key Only", isOn: Binding(get: { model.project.isStrictKey }, set: { model.setStrictKey($0) }))
                .saudadeFont(.body)
                .frame(minHeight: SaudadeSize.Phone.hit)
            PhoneValueRow(title: L("Busyness"),
                          value: Binding(get: { model.project.songBusyness }, set: { model.setBusyness($0) }))
                .accessibilityIdentifier("busyness")
            PhoneValueRow(title: L("Note Length"),
                          value: Binding(get: { model.project.songNoteLength }, set: { model.setNoteLength($0) }))
                .accessibilityIdentifier("noteLength")
            Menu {
                ForEach(ScenePreset.all) { preset in
                    Button { model.apply(preset) } label: { Label { Text(preset.name) } icon: { Image(saudade: preset.glyph) } }
                }
            } label: {
                Label("Scene Preset", systemImage: "wand.and.stars").frame(minHeight: SaudadeSize.Phone.hit)
            }
            .accessibilityHint("Sets the style, tempo, key, busyness, note length and effects together")
            .accessibilityIdentifier("scenePresets")
            Toggle("Auto Tempo", isOn: Binding(
                get: { model.project.tempo == nil },
                set: { model.setTempo($0 ? nil : (model.displayedTempo ?? 90)) }))
                .saudadeFont(.body)
                .frame(minHeight: SaudadeSize.Phone.hit)
                .accessibilityIdentifier("tempoAuto")
            if let bpm = model.project.tempo {
                PhoneValueRow(title: L("Tempo"), value: Binding(get: { bpm }, set: { model.setTempo($0) }),
                              range: Project.tempoRange, step: 1, format: { L("\(Int($0)) BPM") })
                    .accessibilityIdentifier("tempo")
            }
            PhoneValueRow(title: L("Groove"),
                          value: Binding(get: { model.project.songGroove }, set: { model.setGroove($0) }))
                .accessibilityHint("Pulls new notes onto the beat")
                .accessibilityIdentifier("groove")
            PhoneValueRow(title: L("Dynamics"),
                          value: Binding(get: { model.project.songDynamics }, set: { model.setDynamics($0) }))
                .accessibilityHint("Adds accents and swells")
                .accessibilityIdentifier("dynamics")
        }
    }
}
#endif
