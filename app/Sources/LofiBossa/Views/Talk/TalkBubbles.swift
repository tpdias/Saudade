import SwiftUI

/// The faces beside the bubbles: the clay producer, and one for each instrument.
enum TalkFace {
    static let size: CGFloat = 40
    /// Where a bubble starts, so what belongs to it lines up under its words.
    static let inset: CGFloat = size + SaudadeSpace.s8
}

/// The producer says something: the clay character, their name and plain words.
struct ProducerBubble<Extra: View>: View {
    let text: String
    var isThinking = false
    /// Only the newest one moves: one character at a time.
    var isMoving = false
    @ViewBuilder var extra: Extra

    var body: some View {
        HStack(alignment: .top, spacing: SaudadeSpace.s8) {
            CharacterView(art: isThinking ? .thinking : .vibing, isPlaying: isMoving)
                .frame(width: TalkFace.size, height: TalkFace.size)
            VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                Text("Producer").saudadeFont(.caption).foregroundStyle(.ink2)
                Text(text).saudadeFont(.body).foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                extra
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
    }
}

extension ProducerBubble where Extra == EmptyView {
    init(text: String, isThinking: Bool = false, isMoving: Bool = false) {
        self.init(text: text, isThinking: isThinking, isMoving: isMoving) { EmptyView() }
    }
}

/// An instrument says something, in its colour, with the notes it means under its words.
struct BandBubble: View {
    let model: ProjectViewModel
    let track: TrackID
    let text: String
    var moment: Double?

    private var shape: UnevenRoundedRectangle {
        .rect(topLeadingRadius: 14, bottomLeadingRadius: 4, bottomTrailingRadius: 14, topTrailingRadius: 14, style: .continuous)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: SaudadeSpace.s8) {
            BandFace(track: track).frame(width: TalkFace.size, height: TalkFace.size)
            VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
                HStack(spacing: SaudadeSpace.s4) {
                    TrackShapeCue(track: track, size: 9)
                    Text(track.title).saudadeFont(.label).foregroundStyle(track.inkColor)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: SaudadeSpace.s4)
                    if let moment { MomentButton(model: model, moment: moment) }
                }
                Text(text).saudadeFont(.body).foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let moment, let notes = model.displayedSnapshot?.track(track).notes {
                    NoteStrip(notes: notes, from: moment, track: track)
                }
            }
            .padding(.horizontal, SaudadeSpace.s12)
            .padding(.vertical, SaudadeSpace.s8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(track.stageColor.opacity(0.2), in: shape)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(track.title)
    }
}

/// Plays the song from the moment someone talks about.
struct MomentButton: View {
    let model: ProjectViewModel
    let moment: Double

    var body: some View {
        Button {
            model.seek(to: moment)
            if !model.isPlaying { model.play() }
        } label: {
            HStack(spacing: SaudadeSpace.s4) {
                Image(systemName: "play.fill").font(.system(size: 9))
                Text(formatTimecode(moment)).saudadeFont(.readout).monospacedDigit()
            }
            .foregroundStyle(.ink)
            .padding(.horizontal, SaudadeSpace.s8)
            .frame(minHeight: 26)
            .background(.surface, in: .rect(cornerRadius: SaudadeRadius.control))
            .saudadeHitTarget()
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(L("Play from \(formatTimecode(moment))"))
        .accessibilityIdentifier("talk-moment")
    }
}

/// The notes a remark is about: a few seconds of the part, drawn small.
struct NoteStrip: View {
    let notes: [Note]
    let from: Double
    let track: TrackID
    static let seconds = 8.0

    var body: some View {
        let shown = notes.filter { $0.start + $0.duration > from && $0.start < from + Self.seconds }
        if shown.count > 1 {
            Canvas { context, size in
                let low = shown.map(\.pitch).min()!, high = shown.map(\.pitch).max()!
                let bar: CGFloat = 3, room = size.height - bar
                for note in shown {
                    let x = max((note.start - from) / Self.seconds, 0) * size.width
                    let end = min((note.start + note.duration - from) / Self.seconds, 1) * size.width
                    let y = high == low ? room / 2 : room * (1 - CGFloat(note.pitch - low) / CGFloat(high - low))
                    context.fill(Path(roundedRect: CGRect(x: x, y: y, width: max(end - x, 2.5), height: bar), cornerRadius: 1.5),
                                 with: .color(track.inkColor))
                }
            }
            .frame(height: 22)
            .padding(.top, 2)
            .accessibilityHidden(true)
        }
    }
}

/// An instrument's face: its clay portrait (`band-bass` in the asset catalog) once there is one,
/// until then its cue shape with a simple face drawn on it.
struct BandFace: View {
    let track: TrackID

    var body: some View {
        #if os(macOS)
        let portrait = NSImage(named: "band-\(track.rawValue)").map(Image.init(nsImage:))
        #else
        let portrait = UIImage(named: "band-\(track.rawValue)").map(Image.init(uiImage:))
        #endif
        Group {
            if let portrait {
                portrait.resizable().interpolation(.high).scaledToFit()
            } else {
                ZStack {
                    InstrumentShape(track.shapeCue == .ring || track.shapeCue == .bar || track.shapeCue == .chevron ? .bass : track)
                        .fill(track.stageColor)
                    face.foregroundStyle(Color.black.opacity(0.72))
                        .offset(y: track.shapeCue == .triangle ? 6 : 0)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var face: some View {
        VStack(spacing: 2.5) {
            HStack(spacing: 7) { eye; eye }
            Capsule().frame(width: 7, height: 1.6)
        }
    }

    /// The bass has half-closed eyes, the drums wide ones.
    private var eye: some View {
        switch track {
        case .bass: Capsule().frame(width: 5, height: 1.8)
        case .drums: Capsule().frame(width: 4.5, height: 4.5)
        default: Capsule().frame(width: 3, height: 3.5)
        }
    }
}

// MARK: - Chords

/// Chord tiles: the one sounding now is lit, and a tap plays it.
struct ChordTiles: View {
    let model: ProjectViewModel
    let chords: [SongEars.Chord]
    /// Every chord of the song as it is now, read again only when another version is up.
    @State private var ears: SongEars?

    var body: some View {
        WrapLayout(spacing: SaudadeSpace.s8) {
            ForEach(chords, id: \.name) { chord in
                Lit(model: model, chord: chord, ears: ears) { sound(chord) }
            }
        }
        .task(id: model.listeningVersionID ?? model.project.currentVersionID) {
            ears = model.displayedSnapshot.map { SongEars($0, key: model.displayedKey, tempo: model.displayedTempo) }
        }
    }

    /// Follows the playhead by itself, so the rest of Talk isn't drawn again with every tick.
    private struct Lit: View {
        let model: ProjectViewModel
        let chord: SongEars.Chord
        let ears: SongEars?
        let action: () -> Void

        var body: some View {
            Tile(title: chord.title(), isLit: model.isPlaying && ears?.chord(at: model.position)?.name == chord.name, action: action)
        }
    }

    private func sound(_ chord: SongEars.Chord) {
        guard let track = [TrackID.piano, .keys, .guitar].first(where: { model.displayedSnapshot?.hasTrack($0) == true }) else { return }
        for pitch in chord.pitches { model.previewNote(pitch: pitch, velocity: 80, track: track, length: 1.4) }
    }

    private struct Tile: View {
        let title: String
        let isLit: Bool
        let action: () -> Void
        @Environment(\.saudadeStyle) private var style

        var body: some View {
            Button(action: action) {
                Text(title).saudadeFont(.label)
                    .foregroundStyle(isLit ? AnyShapeStyle(style.onAccent) : AnyShapeStyle(.ink))
                    .padding(.horizontal, SaudadeSpace.s12)
                    .frame(minWidth: 44, minHeight: 36)
                    .background(isLit ? AnyShapeStyle(style.accent) : AnyShapeStyle(.surface), in: .rect(cornerRadius: SaudadeRadius.tile))
                    .overlay(RoundedRectangle(cornerRadius: SaudadeRadius.tile).strokeBorder(.hairline))
                    .saudadeHitTarget()
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isLit ? .isSelected : [])
        }
    }
}

// MARK: - Lesson

/// The song with and without one effect, to hear what the word means. Nothing is saved.
struct LessonCard: View {
    let model: ProjectViewModel
    let term: GlossaryTerm
    /// What a lesson uses when the song has none of it.
    private static let shown = 0.6

    var body: some View {
        if let knob = term.knob, let song = model.displayedSnapshot {
            let mix = MixState(song), own = song.effects[keyPath: knob]
            let without = mix.setting(knob, to: 0), with = mix.setting(knob, to: own > 0.05 ? own : Self.shown)
            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                Text(term.title).saudadeFont(.headline).foregroundStyle(.ink)
                TalkSwitch(options: [(L("Without"), without), (L("With"), with)],
                           selected: model.talkMix ?? (own > 0.05 ? with : without)) { model.listen(toMix: $0, own: mix) }
            }
            .padding(SaudadeSpace.s12)
            .saudadeGlass(in: .rect(cornerRadius: SaudadeRadius.card))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("talk-lesson")
        }
    }
}

/// Two ways to hear the song; picking one plays it, and holding one plays it for as long as it is
/// held. Stacked when the words don't fit side by side.
struct TalkSwitch: View {
    let options: [(title: String, mix: MixState)]
    let selected: MixState
    /// Off where picking changes the layout: the button would slide from under the pointer while it
    /// is pressed, and the click would be lost.
    var playsWhileHeld = true
    let pick: (MixState) -> Void
    @Environment(\.saudadeStyle) private var style
    /// When a press began, and what was playing until then.
    @State private var pressed: (at: Date, mix: MixState)?
    @State private var acted = false
    /// Just let go after a hold: the button's own action, if it comes now, doesn't count.
    @State private var wasLong = false
    private var isLong: Bool { pressed.map { Date.now.timeIntervalSince($0.at) > 0.4 } ?? false }

    /// Says when it is pressed and let go.
    private struct HoldStyle: ButtonStyle {
        let changed: (Bool) -> Void
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.onChange(of: configuration.isPressed) { changed($1) }
        }
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: SaudadeSpace.s4) { buttons }
            // Four that don't fit in a row are two and two.
            if options.count == 4 {
                LazyVGrid(columns: [GridItem(spacing: SaudadeSpace.s4), GridItem()], spacing: SaudadeSpace.s4) { buttons }
            } else {
                VStack(spacing: SaudadeSpace.s4) { buttons }
            }
        }
    }

    private var buttons: some View {
        ForEach(options.indices, id: \.self) { i in
            let isOn = options[i].mix == selected
            Button {
                guard !isLong, !wasLong else { return }
                acted = true
                pick(options[i].mix)
            } label: {
                Text(options[i].title).saudadeFont(.label)
                    .foregroundStyle(isOn ? AnyShapeStyle(style.onAccent) : AnyShapeStyle(.ink))
                    .lineLimit(1).fixedSize()
                    .padding(.horizontal, SaudadeSpace.s8)
                    .frame(maxWidth: .infinity, minHeight: SaudadePlatform.current.isTouch ? 44 : 30)
                    .background(isOn ? AnyShapeStyle(style.accent) : AnyShapeStyle(.surfaceSunk), in: .rect(cornerRadius: SaudadeRadius.tile))
                    .contentShape(Rectangle())
            }
            .buttonStyle(HoldStyle { isPressed in
                guard playsWhileHeld else { return }
                if isPressed {
                    acted = false
                    pressed = (.now, selected)
                    pick(options[i].mix)
                } else if let before = pressed {
                    if isLong || !acted { pick(before.mix) }
                    if isLong {
                        wasLong = true
                        Task { try? await Task.sleep(for: .milliseconds(150)); wasLong = false }
                    }
                    pressed = nil
                }
            })
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
    }
}

extension ProjectViewModel {
    /// Plays the song with this mix (its own needs no override).
    func listen(toMix mix: MixState, own: MixState) {
        hearInTalk(mix == own ? nil : mix)
        if !isPlaying { play() }
    }
}
