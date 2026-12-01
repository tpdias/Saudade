import SwiftUI

#if os(iOS)
// The iPhone sheets (components/Sheet): Track, Sound, Versions, Export, Next Take and the
// generator's Details. System sheets with medium and large detents and background interaction up
// to medium, so the song keeps playing and the transport stays usable. Title in `display-s`,
// Done on the right, no subtitle sentence; explanations live in accessibility hints.

/// A tappable row in a sheet: SF Symbol, title, optional detail and chevron. 44 pt, hairline
/// under it.
struct PhoneSheetRow: View {
    let symbol: String
    let title: String
    var detail: String? = nil
    var chevron = false
    var tint: Color = .ink

    var body: some View {
        HStack(spacing: SaudadeSpace.s12) {
            Image(systemName: symbol).foregroundStyle(tint == .ink ? Color.ink2 : tint).frame(width: 24)
            Text(title).saudadeFont(.body).foregroundStyle(tint)
            Spacer(minLength: SaudadeSpace.s8)
            if let detail { Text(detail).saudadeFont(.label).foregroundStyle(.ink3) }
            if chevron {
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.ink3)
            }
        }
        .frame(minHeight: SaudadeSize.Phone.hit)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline) }
        .contentShape(Rectangle())
    }
}

private extension View {
    /// Sheet content margins: 16 pt sides, room at the bottom.
    func phoneSheetPadding() -> some View {
        padding(.horizontal, SaudadeSpace.s16).padding(.bottom, SaudadeSpace.s28)
    }
}

// MARK: - Track

/// Instrument, volume, Mute / Solo / Lock, the track's effects, Edit Notes, Rewrite and Remove.
struct PhoneTrackSheet: View {
    @Bindable var model: ProjectViewModel
    let id: TrackID
    var onEditNotes: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var track: Track { model.displayedSnapshot?.track(id) ?? Track(id: id, instrument: id.defaultInstrument) }
    private var binding: Binding<Track> { phoneTrackBinding(model, id) }
    private var hasSong: Bool { model.displayedSnapshot != nil }
    private var isRewriting: Bool { model.rewritingTrack == id }

    var body: some View {
        PhoneSheetScaffold(title: id.title) {
            Glyph(id.glyph, line: id.inkColor, accent: id.inkColor).font(.system(size: 20))
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    PhoneSectionHead(L("Instrument"))
                    ForEach(id.instruments, id: \.name) { option in
                        Button {
                            binding.wrappedValue.instrument = option.name
                            PhoneHaptics.selection()
                        } label: {
                            HStack {
                                Text(localizedName(option.name)).saudadeFont(.body).foregroundStyle(.ink)
                                Spacer()
                                if option.name == track.instrument {
                                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(id.inkColor)
                                }
                            }
                            .frame(minHeight: SaudadeSize.Phone.hit)
                            .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline) }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(option.name == track.instrument ? .isSelected : [])
                    }

                    PhoneSectionHead(L("Level"))
                    PhoneValueRow(title: L("Volume"), value: binding.volume, tint: id.inkColor)
                    HStack(spacing: SaudadeSpace.s8) {
                        toggle(L("Mute"), "speaker.slash", binding.isMuted)
                        toggle(L("Solo"), "headphones", binding.isSoloed)
                        toggle(L("Lock"), "lock", binding.isLocked)
                            .accessibilityHint("A locked track stays as it is on the next take")
                    }
                    .padding(.top, SaudadeSpace.s8)

                    PhoneSectionHead(L("Notes"))
                    NavigationLink {
                        PhoneTrackEffectsPage(model: model, id: id)
                    } label: {
                        PhoneSheetRow(symbol: "slider.horizontal.3", title: L("Effects"),
                                      detail: track.effects.isNeutral && track.busyness == nil && track.noteLength == nil ? nil : L("Adjusted"),
                                      chevron: true)
                    }
                    .buttonStyle(.plain)
                    Button(action: onEditNotes) { PhoneSheetRow(symbol: "pianokeys", title: L("Edit Notes"), chevron: true) }
                        .buttonStyle(.plain).disabled(!hasSong)
                        .accessibilityIdentifier("edit-notes")
                    Button {
                        if isRewriting { model.cancelRewrite() } else { model.rewrite(id); dismiss() }
                    } label: {
                        PhoneSheetRow(symbol: isRewriting ? "stop" : "arrow.triangle.2.circlepath",
                                      title: isRewriting ? L("Stop Rewriting") : L("Rewrite"))
                    }
                    .buttonStyle(.plain)
                    .disabled(!isRewriting && (model.isGeneratorBusy || !hasSong || model.status != .ready))
                    .accessibilityHint("Writes this part again to fit the others, in about 5 seconds")
                    if !id.isCore && model.canChangeTracks {
                        Button(role: .destructive) { model.removeTrack(id); dismiss() } label: {
                            PhoneSheetRow(symbol: "trash", title: L("Remove \(id.title)"), tint: .statusFailure)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .phoneSheetPadding()
            }
        }
        .saudadeStyle(model.project.style)
    }

    private func toggle(_ title: String, _ symbol: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Label(title, systemImage: symbol).frame(maxWidth: .infinity, minHeight: 36)
        }
        .toggleStyle(.button)
        .buttonBorderShape(.roundedRectangle(radius: SaudadeRadius.tile))
        .onChange(of: isOn.wrappedValue) { PhoneHaptics.light() }
    }
}

/// The track's own effects (warmth, grit, echo, reverb, pan) and its busyness and note length.
struct PhoneTrackEffectsPage: View {
    @Bindable var model: ProjectViewModel
    let id: TrackID
    private var track: Binding<Track> { phoneTrackBinding(model, id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                PhoneSectionHead(title: L("Effects")) {
                    Button("Reset") { model.resetTrackEffects(for: id) }.buttonStyle(.saudadePlain).controlSize(.small)
                }
                PhoneValueRow(title: L("Warmth"), value: track.effects.warmth, tint: id.inkColor)
                PhoneValueRow(title: L("Grit"), value: track.effects.grit, tint: id.inkColor)
                PhoneValueRow(title: L("Echo"), value: track.effects.echo, tint: id.inkColor)
                PhoneValueRow(title: L("Reverb"), value: track.effects.reverb, tint: id.inkColor)
                PhoneValueRow(title: L("Pan"), value: track.effects.pan, range: -1...1, tint: id.inkColor,
                              format: { v in v.magnitude < 0.02 ? "C" : (v < 0 ? "L\(Int(-v * 100))" : "R\(Int(v * 100))") })
                PhoneSectionHead(L("Next Rewrite"))
                override(L("Busyness"), value: track.busyness, song: model.project.songBusyness)
                override(L("Note Length"), value: track.noteLength, song: model.project.songNoteLength)
            }
            .phoneSheetPadding()
        }
        .background(Color.surface)
        .navigationTitle(L("\(id.title) Effects"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func override(_ title: String, value: Binding<Double?>, song: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Toggle(isOn: Binding(get: { value.wrappedValue == nil }, set: { value.wrappedValue = $0 ? nil : song })) {
                Text(L("\(title): Same as Song")).saudadeFont(.body)
            }
            .frame(minHeight: SaudadeSize.Phone.hit)
            if value.wrappedValue != nil {
                PhoneValueRow(title: title, value: Binding(get: { value.wrappedValue ?? song }, set: { value.wrappedValue = $0 }),
                              tint: id.inkColor)
            }
        }
    }
}

// MARK: - Sound

/// The master mix (Warmth, Reverb, Vinyl) as value rows, and the background sound as a grid of
/// SoundTiles with one level slider under it.
struct PhoneSoundSheet: View {
    @Bindable var model: ProjectViewModel
    private var effects: MixEffects { model.currentEffects }

    var body: some View {
        PhoneSheetScaffold(title: L("Sound")) {
            ScrollView {
                VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                    PhoneSectionHead(title: L("Mix")) {
                        Button("Reset", action: model.resetEffectsToStyleDefault)
                            .buttonStyle(.saudadePlain).controlSize(.small)
                            .disabled(model.effectsAreAtStyleDefault)
                            .accessibilityHint("Returns to the \(model.project.style.title) defaults")
                    }
                    Group {
                        row(L("Warmth"), \.warmth)
                        row(L("Reverb"), \.reverb)
                        row(L("Vinyl"), \.vinyl)
                    }
                    .disabled(model.displayedSnapshot == nil)   // the background works before the first take
                    PhoneSectionHead(L("Background"))
                    PhoneSoundTiles(background: Binding(get: { model.currentEffects.background },
                                                        set: { model.setBackground($0) }))
                }
                .phoneSheetPadding()
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .saudadeStyle(model.project.style)
    }

    private func row(_ title: String, _ key: WritableKeyPath<MixEffects, Double>) -> some View {
        PhoneValueRow(title: title, value: Binding(
            get: { effects[keyPath: key] },
            set: { var e = effects; e[keyPath: key] = $0; model.setEffects(e) }))
            .accessibilityIdentifier("effect-\(title)")
    }
}

/// SoundTile (components/SoundTile), touch size: 72 × 60 tiles, `radius-tile`, 1 pt
/// `control-stroke`, the 24 pt glyph; the label in `caption` under the tile, not inside. Selected
/// fills with the style accent (glyph in on-accent) and the label turns `ink` semibold. One level
/// slider under the grid.
struct PhoneSoundTiles: View {
    @Binding var background: BackgroundSound
    @Environment(\.saudadeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: SaudadeSpace.s12)], spacing: SaudadeSpace.s12) {
                ForEach(Ambience.allCases) { tile($0) }
            }
            if background.ambience != .none {
                PhoneValueRow(title: L("Level"), value: $background.level)
                    .accessibilityIdentifier("background-level")
                    .transition(.opacity)
            }
        }
        .animation(SaudadeMotion.animation(SaudadeMotion.easeOut(), reduceMotion: reduceMotion), value: background.ambience)
    }

    private func tile(_ ambience: Ambience) -> some View {
        let isOn = background.ambience == ambience
        let shape = RoundedRectangle(cornerRadius: SaudadeRadius.tile, style: .continuous)
        return Button {
            background.ambience = ambience
            if ambience != .none && background.level <= 0 { background.level = 0.5 }
            PhoneHaptics.selection()
        } label: {
            VStack(spacing: SaudadeSpace.s4) {
                Glyph(ambience.glyph, line: isOn ? style.onAccent : Color.ink2, accent: isOn ? style.onAccent : style.accent)
                    .font(.system(size: 24))
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background(shape.fill(isOn ? style.accent : .clear))
                    .overlay(shape.strokeBorder(isOn ? .clear : Color.controlStroke, lineWidth: SaudadeStroke.control))
                    .contentShape(shape)
                Text(ambience.title)
                    .saudadeFont(.caption)
                    .fontWeight(isOn ? .semibold : .medium)
                    .foregroundStyle(isOn ? Color.ink : Color.ink2)
                    .lineLimit(2).multilineTextAlignment(.center)
            }
        }
        .buttonStyle(PhonePressStyle(scale: 0.97))
        .accessibilityLabel(ambience.title)
        .accessibilityHint(ambience.caption)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("background-\(ambience.rawValue)")
    }
}

// MARK: - Versions

/// The version list: change bars, title, "Version N · time", Kept / Current / Listening tags and
/// a listen button. Swipe a row to Keep it (the hint says so).
struct PhoneVersionsSheet: View {
    @Bindable var model: ProjectViewModel

    private var versions: [Version] { model.project.versions.sorted { $0.number > $1.number } }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .none; f.timeStyle = .short; return f
    }()
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .none; f.doesRelativeDateFormatting = true; return f
    }()

    var body: some View {
        PhoneSheetScaffold(title: L("Versions")) {
            VStack(spacing: 0) {
                PhoneStatusLine(model: model, onDetails: {})
                if versions.isEmpty {
                    ContentUnavailableView {
                        Text("No versions yet").saudadeFont(.displayM)
                    } description: {
                        Text("Generate a take to start the history.")
                    }
                    Spacer()
                } else {
                    List {
                        ForEach(versions) { version in
                            row(version)
                                .listRowBackground(version.id == model.listeningVersionID ? Color.surfaceSunk : Color.clear)
                                .listRowInsets(EdgeInsets(top: 0, leading: SaudadeSpace.s16, bottom: 0, trailing: SaudadeSpace.s8))
                                .listRowSeparatorTint(Color.hairline)
                                .swipeActions(edge: .trailing) {
                                    Button { model.toggleKept(version) } label: {
                                        Label(version.isKept ? L("Unkeep") : L("Keep"), systemImage: version.isKept ? "star.slash" : "star")
                                    }
                                    .tint(Color.trackGuitarInk)
                                }
                        }
                    }
                    .listStyle(.plain)
                }
            }
        }
        .saudadeStyle(model.project.style)
    }

    private func row(_ version: Version) -> some View {
        let isCurrent = version.id == model.project.currentVersionID
        let isListening = version.id == model.listeningVersionID
        return HStack(spacing: SaudadeSpace.s12) {
            HStack(spacing: 2) {
                ForEach(version.snapshot.trackIDs) { id in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(version.changedTracks.contains(id) ? id.inkColor : Color.hairline)
                        .frame(width: 4, height: 22)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(version.kind.title).saudadeFont(.body).foregroundStyle(.ink).lineLimit(2)
                Text(L("Version \(version.number) · \(Self.dayLabel(version.createdAt))"))
                    .saudadeFont(.meta).foregroundStyle(.ink3)
                HStack(spacing: SaudadeSpace.s4) {
                    if version.isKept { tag(L("Kept"), symbol: "star.fill") }
                    if isCurrent { tag(L("Current"), symbol: nil) }
                    if isListening { tag(L("Listening"), symbol: "headphones") }
                }
            }
            Spacer(minLength: SaudadeSpace.s4)
            Button {
                if isListening { model.backToCurrentVersion() } else { model.listen(to: version) }
                PhoneHaptics.light()
            } label: {
                Image(systemName: isListening ? "stop.fill" : "play.fill").font(.system(size: 15))
                    .frame(width: SaudadeSize.Phone.hit, height: SaudadeSize.Phone.hit)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.saudadePlain)
            .accessibilityLabel(isListening ? L("Stop Listening") : L("Listen to version \(version.number)"))
            .accessibilityIdentifier("version-play-\(version.number)")
        }
        .padding(.vertical, SaudadeSpace.s8)
        .accessibilityElement(children: .contain)
        .accessibilityHint("Swipe left to keep this version")
    }

    private static func dayLabel(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? timeFormatter.string(from: date)
            : "\(dayFormatter.string(from: date)) \(timeFormatter.string(from: date))"
    }

    /// A tag (never a capsule): `caption` on `surface-sunk`, `radius-sleeve`.
    private func tag(_ text: String, symbol: String?) -> some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(text)
        }
        .saudadeFont(.caption)
        .foregroundStyle(.ink2)
        .padding(.horizontal, 6).padding(.vertical, 1)
        .background(Color.surfaceSunk, in: RoundedRectangle(cornerRadius: SaudadeRadius.sleeve))
    }
}

// MARK: - Export

/// Format and range, fades, then Export; when it's done, Share… and Save to Files.
struct PhoneExportSheet: View {
    @Bindable var model: ProjectViewModel
    @State private var format: ProjectViewModel.ExportFormat = .m4a
    @State private var range: ProjectViewModel.ExportRange = .whole
    @State private var exportedHere = false
    @State private var savingToFiles = false
    @State private var showVideo = false

    var body: some View {
        PhoneSheetScaffold(title: L("Export")) {
            ScrollView {
                VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                    PhoneSectionHead(L("Format"))
                    Picker("Format", selection: $format) {
                        ForEach([ProjectViewModel.ExportFormat.wav, .m4a, .midi, .stems]) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityHint(format.note)
                    PhoneSectionHead(L("Range"))
                    Picker("Range", selection: $range) {
                        Text(L("Song · \(formatTimecode(model.duration))")).tag(ProjectViewModel.ExportRange.whole)
                        Text(model.loopRange.map { L("Loop · \(formatTimecode($0.upperBound - $0.lowerBound))") } ?? L("Loop"))
                            .tag(ProjectViewModel.ExportRange.loop)
                    }
                    .pickerStyle(.segmented)
                    .disabled(model.loopRange == nil)
                    if format != .midi {
                        PhoneSectionHead(L("Ends"))
                        Toggle("Seamless Loop", isOn: $model.exportOptions.seamlessLoop)
                            .saudadeFont(.body)
                            .frame(minHeight: SaudadeSize.Phone.hit)
                            .accessibilityHint("Folds the ring-out onto the start so the file repeats with no gap. Fades are off.")
                            .accessibilityIdentifier("export-seamless-loop")
                        HStack {
                            fadePicker(L("Fade In"), selection: $model.exportOptions.fadeIn)
                            Spacer()
                            fadePicker(L("Fade Out"), selection: $model.exportOptions.fadeOut)
                        }
                        .disabled(model.exportOptions.seamlessLoop)
                    }
                    Button("Video Soundtrack…") { showVideo = true }
                        .buttonStyle(.saudadePlain)
                        .padding(.top, SaudadeSpace.s8)

                    result.padding(.top, SaudadeSpace.s20)
                }
                .phoneSheetPadding()
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onChange(of: format) { exportedHere = false; PhoneHaptics.selection() }
        .onChange(of: range) { exportedHere = false; PhoneHaptics.selection() }
        .sheet(isPresented: $showVideo) { VideoSoundtrackSheet(model: model) }
        .saudadeStyle(model.project.style)
    }

    @ViewBuilder private var result: some View {
        if model.isExporting {
            HStack(spacing: SaudadeSpace.s8) {
                ProgressView().controlSize(.small)
                Text("Rendering…").saudadeFont(.label).foregroundStyle(.ink2)
            }
            .frame(minHeight: SaudadeSize.Phone.hit)
        } else if exportedHere, let result = model.exportResult {
            VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
                HStack(spacing: SaudadeSpace.s8) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.statusReady)
                    Text("Exported").saudadeFont(.headline).foregroundStyle(.ink)
                    Text(verbatim: "\(result.url.lastPathComponent) · \(ByteCountFormatter.string(fromByteCount: result.bytes, countStyle: .file))")
                        .saudadeFont(.label).foregroundStyle(.ink2).lineLimit(1).truncationMode(.middle)
                }
                ShareLink(item: result.url) { Label("Share…", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
                    .buttonStyle(.saudadePrimary)
                Button { savingToFiles = true } label: { Text("Save to Files").frame(maxWidth: .infinity) }
                    .buttonStyle(.saudadeSecondary)
                    .fileMover(isPresented: $savingToFiles, file: result.url) { _ in }
            }
        } else {
            Button {
                guard let url = model.chooseExportDestination(format: format) else { return }
                exportedHere = true
                Task { await model.export(format: format, range: range, to: url) }
            } label: { Text("Export").frame(maxWidth: .infinity) }
            .buttonStyle(.saudadePrimary)
            .disabled(!model.canExport(range: range) || model.project.currentSnapshot == nil)
            .accessibilityIdentifier("export-go")
        }
    }

    private func fadePicker(_ title: String, selection: Binding<Double>) -> some View {
        HStack(spacing: SaudadeSpace.s4) {
            Text(title).saudadeFont(.body)
            Picker(title, selection: selection) {
                ForEach(ExportOptions.fadeChoices, id: \.self) { s in
                    Text(s == 0 ? L("None") : "\(Int(s)) s").tag(s)
                }
            }
            .labelsHidden()
        }
        .frame(minHeight: SaudadeSize.Phone.hit)
    }
}

// MARK: - Next Take

/// The recipe for the next take: style, length, seed, model, key and the song settings. Opened
/// from the band's liner-note line or More › Next Take.
struct PhoneNextTakeSheet: View {
    @Bindable var model: ProjectViewModel

    var body: some View {
        PhoneSheetScaffold(title: L("Next Take")) {
            ScrollView {
                VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                    PhoneSectionHead(L("Style"))
                    Picker("Style", selection: Binding(get: { model.project.style }, set: { model.setStyle($0) })) {
                        ForEach(MusicStyle.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: model.project.style) { PhoneHaptics.selection() }
                    PhoneLengthControl(model: model)
                    PhoneSectionHead(L("Seed"))
                    PhoneSeedControls(model: model)
                    PhoneSectionHead(L("Model"))
                    Picker("Model", selection: Binding(get: { model.project.model }, set: { model.setModel($0) })) {
                        ForEach(NoteModel.allCases) { choice in
                            Text(choice.title).tag(choice)
                                .disabled(choice == .fineTuned && !model.hasFinetunedForStyle)
                        }
                    }
                    .pickerStyle(.segmented)
                    PhoneSectionHead(L("Song"))
                    PhoneSongSettings(model: model)
                }
                .phoneSheetPadding()
            }
        }
        .saudadeStyle(model.project.style)
    }
}

// MARK: - Generator log ("Details")

struct PhoneLogSheet: View {
    @Bindable var model: ProjectViewModel

    private var text: String {
        var parts: [String] = []
        if case .failed(let message, let detail, _) = model.phase {
            parts.append(message)
            if let detail { parts.append(detail) }
        }
        if case .offline(let reason?) = model.status { parts.append(reason) }
        let log = model.generator.fullLog
        if !log.isEmpty { parts.append(log) }
        return parts.isEmpty ? L("No output yet.") : parts.joined(separator: "\n\n")
    }

    var body: some View {
        PhoneSheetScaffold(title: L("Details")) {
            Button("Copy") { Pasteboard.copy(text) }
        } content: {
            VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
                ScrollView {
                    Text(text).font(.system(.footnote, design: .monospaced)).foregroundStyle(.ink2)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, SaudadeSpace.s12)
                }
                if case .offline = model.status {
                    Button { Task { try? await model.generator.restart() } } label: {
                        Text("Restart").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.saudadePrimary)
                }
            }
            .phoneSheetPadding()
        }
        .saudadeStyle(model.project.style)
    }
}
#endif
