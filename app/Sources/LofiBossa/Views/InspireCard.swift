import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// "Start from a picture or words" on the New Song page: a description, a picture, the
/// Picture ↔ Words balance when there are both, then the idea the app read from them. Use It
/// fills in the song's settings (still editable on the next page).
struct InspireCard: View {
    @Bindable var model: InspireModel
    /// The song length already chosen (the idea keeps it).
    let length: Double
    /// Song names already in the library, so the idea's title is new.
    let takenTitles: [String]
    /// The idea, and the picture to keep as the song's sleeve and cover (nil = none).
    let onUse: (BlendedIdea, Data?) -> Void
    /// The tutorial: shown, pointed at, but not usable.
    var locked = false

    @State private var keepPicture = true
    @State private var pictureProblem: String?
    @FocusState private var wordsFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s12) {
            HStack(spacing: 6) {
                Text("Start from a picture or words")
                    .saudadeFont(.headline)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                SectionHelp(title: "Start from a picture or words",
                            text: "Describe a moment or add a photo. Apple Intelligence reads them on this device and picks the style, tempo, key, feel and sound. With both, the slider sets which counts more, and anything you ask for outright in words wins. Nothing leaves your device.")
                    .padding(.vertical, -10)
            }

            // Locked in the tutorial; the ? above still opens.
            Group {
            HStack(alignment: .top, spacing: SaudadeSpace.s12) {
                PictureWell(model: model, problem: $pictureProblem)
                VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                    TextField("Describe it: rainy Sunday, a little hopeful…", text: $model.text, axis: .vertical)
                        .lineLimit(2...4)
                        .textFieldStyle(.roundedBorder)
                        .focused($wordsFocused)
                        .onSubmit(read)
                        .accessibilityLabel("Describe the song")
                        .accessibilityIdentifier("inspire-words")
                    if model.hasWords && model.hasPicture { balance }
                    actions
                }
            }

            if model.hasPicture {
                Label("Read on this device. Never uploaded.", systemImage: "lock")
                    .saudadeFont(.caption)
                    .foregroundStyle(Color.ink2)
            }
            if let pictureProblem {
                Text(pictureProblem).saudadeFont(.caption).foregroundStyle(Color.ink2)
            }
            switch model.state {
            case .done(let idea): IdeaResult(idea: idea, notes: model.notes, hasPicture: model.hasPicture,
                                             keepPicture: $keepPicture, retry: read,
                                             use: { onUse(idea, keepPicture ? model.pictureData : nil) })
            case .failed(let message):
                VStack(alignment: .leading, spacing: 4) {
                    Text(message).saudadeFont(.body).foregroundStyle(Color.ink2)
                    notesView
                }
            default: EmptyView()
            }
            }
            .disabled(locked)
        }
        .padding(SaudadeSpace.s16)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous)
                .strokeBorder(Color.hairline, lineWidth: SaudadeStroke.hairline)
        }
        .animation(.snappy, value: model.state)
        .onDisappear { model.cancel() }
    }

    // MARK: Balance and actions

    private var balance: some View {
        HStack(spacing: SaudadeSpace.s8) {
            Label("Words", systemImage: "text.quote").labelStyle(.iconOnly).foregroundStyle(Color.ink2)
            Slider(value: $model.photoShare, in: 0...1)
                .accessibilityLabel("Picture or words")
                .accessibilityValue(balanceDescription)
                .accessibilityIdentifier("inspire-balance")
            Label("Picture", systemImage: "photo").labelStyle(.iconOnly).foregroundStyle(Color.ink2)
        }
        .help("Which counts more: your words or the picture")
    }

    private var balanceDescription: String {
        switch model.photoShare {
        case ..<0.35: L("Mostly the words")
        case 0.65...: L("Mostly the picture")
        default: L("Both the same")
        }
    }

    private var actions: some View {
        HStack(spacing: SaudadeSpace.s8) {
            if model.state == .reading {
                ProgressView().controlSize(.small)
                Text("Reading…").saudadeFont(.label).foregroundStyle(Color.ink2)
                Button("Cancel") { model.cancel() }.buttonStyle(.saudadePlain)
            } else {
                Button(action: read) {
                    Label(model.idea == nil ? "Find the Mood" : "Find Again", systemImage: "sparkles")
                }
                .buttonStyle(.saudadeSecondary)
                .disabled(!model.canRead)
                .help("Reads your words and picture on this device")
                .accessibilityIdentifier("inspire-read")
            }
        }
    }

    private func read() {
        wordsFocused = false
        model.read(length: length, avoidingTitles: takenTitles)
    }

    @ViewBuilder private var notesView: some View {
        ForEach(model.notes, id: \.self) { note in
            Label(note, systemImage: "info.circle").saudadeFont(.caption).foregroundStyle(Color.ink3)
        }
    }
}

/// The picture for a song: add one (after the consent question the first time), or see it and
/// take it away. On the Mac and iPad one can also be dropped on it.
struct PictureWell: View {
    @Bindable var model: InspireModel
    /// Why the last picture couldn't be used.
    @Binding var problem: String?

    static let size: CGFloat = 96

    @State private var choosingFile = false
    @State private var choosingPhoto = false
    @State private var photoItem: PhotosPickerItem?
    /// "Use a picture for this song?" is showing (the first picture only).
    @State private var askingConsent = false
    /// A picture dropped before consent: used if they agree.
    @State private var droppedPicture: Data?
    /// Open the picker once the consent sheet or popover has gone.
    @State private var pickAfterConsent = false

    var body: some View {
        Group {
            if let picture = model.picture {
                Color.clear
                    .overlay { Image(decorative: picture, scale: 1).resizable().scaledToFill() }
                    .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.sleeve, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        Button { model.removePicture() } label: {
                            Image(systemName: "xmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .black.opacity(0.55))
                                .font(.system(size: 18))
                        }
                        .buttonStyle(.plain)
                        .padding(4)
                        .help("Remove the picture")
                        .accessibilityLabel("Remove the picture")
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("The picture for the song")
            } else {
                choosePictureButton
            }
        }
        .frame(width: Self.size, height: Self.size)
        #if os(macOS)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, let data = try? Data(contentsOf: url) else { return false }
            return receive(data)
        }
        .popover(isPresented: $askingConsent, arrowEdge: .trailing) { consent }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.image]) { result in
            guard let url = try? result.get() else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) { usePicture(data) } else { problem = ProjectStore.ImageError().errorDescription }
        }
        #else
        .dropDestination(for: Data.self) { items, _ in items.first.map(receive) ?? false }
        .photosPicker(isPresented: $choosingPhoto, selection: $photoItem, matching: .images, preferredItemEncoding: .compatible)
        .sheet(isPresented: $askingConsent) {
            ScrollView { consent }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .onChange(of: photoItem) { _, picked in
            guard let picked else { return }
            photoItem = nil
            Task {
                if let data = try? await picked.loadTransferable(type: Data.self) { usePicture(data) }
                else { problem = ProjectStore.ImageError().errorDescription }
            }
        }
        #endif
        .onChange(of: askingConsent) { _, showing in
            // The picker opens only after the consent sheet or popover has gone (two
            // presentations at once would drop the second).
            guard !showing, pickAfterConsent else { return }
            pickAfterConsent = false
            openPicker()
        }
    }

    private var consent: some View {
        PictureConsentView(dropped: droppedPicture != nil, agree: agreeToPictures, decline: {
            droppedPicture = nil
            askingConsent = false
        })
    }

    /// Add a Picture: the picker, or the consent question the first time.
    private func addPicture() {
        if PictureConsent.isGiven { openPicker() } else { droppedPicture = nil; askingConsent = true }
    }

    private func openPicker() {
        #if os(macOS)
        choosingFile = true
        #else
        choosingPhoto = true
        #endif
    }

    /// A dropped picture: used at once, or after the consent question the first time.
    private func receive(_ data: Data) -> Bool {
        if PictureConsent.isGiven { return usePicture(data) }
        droppedPicture = data
        askingConsent = true
        return true
    }

    private func agreeToPictures() {
        PictureConsent.isGiven = true
        if let dropped = droppedPicture {
            droppedPicture = nil
            usePicture(dropped)
        } else {
            pickAfterConsent = true
        }
        askingConsent = false
    }

    @ViewBuilder private var choosePictureButton: some View {
        let label = VStack(spacing: 6) {
            Image(systemName: "photo.badge.plus").font(.system(size: 22))
            Text("Add a picture").saudadeFont(.caption).multilineTextAlignment(.center)
        }
        .foregroundStyle(Color.ink2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.surfaceSunk, in: RoundedRectangle(cornerRadius: SaudadeRadius.sleeve, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SaudadeRadius.sleeve, style: .continuous)
                .strokeBorder(Color.controlStroke, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
        .contentShape(Rectangle())
        Button(action: addPicture) { label }
            .buttonStyle(.plain)
            #if os(macOS)
            .help("Choose a picture, or drop one here")
            #endif
            .accessibilityIdentifier("inspire-picture")
    }

    @discardableResult
    private func usePicture(_ data: Data) -> Bool {
        let ok = model.setPicture(data)
        problem = ok ? nil : ProjectStore.ImageError().errorDescription
        return ok
    }
}

/// The idea read from the picture and words: a title, why, the settings as chips (each marked
/// with the input that decided it), and Use It.
private struct IdeaResult: View {
    let idea: BlendedIdea
    let notes: [String]
    let hasPicture: Bool
    @Binding var keepPicture: Bool
    let retry: () -> Void
    let use: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
            Rectangle().fill(Color.hairline).frame(height: SaudadeStroke.hairline)
            Text(idea.title)
                .saudadeFont(.displayS)
                .foregroundStyle(Color.ink)
                .accessibilityIdentifier("inspire-title")
            if !idea.why.isEmpty {
                Text(idea.why).saudadeFont(.body).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
            }
            FlowChips(chips: chips)
            if !idea.overridden.isEmpty {
                Text("Your words decided: \(idea.overridden.map(Self.name).joined(separator: ", ")).")
                    .saudadeFont(.caption).foregroundStyle(Color.ink3)
            }
            ForEach(notes, id: \.self) { note in
                Label(note, systemImage: "info.circle").saudadeFont(.caption).foregroundStyle(Color.ink3)
            }
            HStack(spacing: SaudadeSpace.s12) {
                if hasPicture {
                    Toggle("Use the picture as the cover", isOn: $keepPicture)
                        .checkboxToggleStyle()
                        .saudadeFont(.label)
                }
                Spacer(minLength: 0)
                Button("Try Again", action: retry).buttonStyle(.saudadePlain)
                    .help("Reads them again for a different idea")
                Button("Use It", action: use)
                    .buttonStyle(.saudadePrimary)
                    .accessibilityHint("Fills in the song's settings from this idea")
                    .accessibilityIdentifier("inspire-use")
            }
        }
        .accessibilityElement(children: .contain)
    }

    struct Chip: Identifiable {
        let id: String
        let text: String
        let source: IdeaSource?
    }

    private var chips: [Chip] {
        let d = idea.draft
        var chips = [Chip(id: "style", text: d.style.title, source: idea.decided[.style])]
        if let tempo = d.tempo { chips.append(Chip(id: "tempo", text: L("\(Int(tempo)) BPM"), source: idea.decided[.energy])) }
        if let key = d.key { chips.append(Chip(id: "key", text: MusicKey.display(key), source: idea.decided[.brightness])) }
        chips.append(Chip(id: "feel", text: Self.feel(d.busyness), source: idea.decided[.density] ?? idea.decided[.energy]))
        chips.append(Chip(id: "sound", text: d.background.isOn ? d.background.ambience.title : L("No background"),
                          source: idea.decided[.place]))
        return chips
    }

    static func feel(_ busyness: Double) -> String {
        busyness < 0.3 ? L("Sparse") : busyness > 0.5 ? L("Busy") : L("Easy")
    }

    static func name(_ field: IdeaField) -> String {
        switch field {
        case .style: L("the style")
        case .energy: L("the energy")
        case .brightness: L("the mood")
        case .density: L("how busy")
        case .noteFeel: L("the note length")
        case .texture: L("the texture")
        case .place: L("the background sound")
        }
    }
}

/// Chips that wrap onto more lines when they don't fit.
private struct FlowChips: View {
    let chips: [IdeaResult.Chip]

    var body: some View {
        WrapLayout(spacing: 6) {
            ForEach(chips) { chip in
                HStack(spacing: 4) {
                    if let source = chip.source {
                        Image(systemName: source == .photo ? "photo" : "text.quote")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.ink3)
                            .accessibilityHidden(true)
                    }
                    Text(chip.text).saudadeFont(.label).foregroundStyle(Color.ink)
                }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color.surfaceSunk, in: Capsule())
                .accessibilityElement(children: .combine)
                .accessibilityLabel(chip.source.map { source in
                    source == .photo ? L("\(chip.text), from the picture") : L("\(chip.text), from your words")
                } ?? chip.text)
            }
        }
    }
}

/// Lays its views out in rows, wrapping to the next row when one is full.
struct WrapLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(subviews, width: proposal.width ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = size(of: subviews[index], width: bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    /// A view's own size, or (wider than a row, as a chip at a very large text size) the size
    /// it takes in the row's width: its words wrap instead of running out of the row.
    private func size(of view: LayoutSubview, width: CGFloat) -> CGSize {
        let ideal = view.sizeThatFits(.unspecified)
        guard width.isFinite, ideal.width > width else { return ideal }
        return view.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func rows(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            let size = size(of: subviews[index], width: width)
            if !rows[rows.count - 1].indices.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}
