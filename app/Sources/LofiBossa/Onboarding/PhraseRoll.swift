import SwiftUI

/// Two bars of the tutorial's phrase, all of it in view, with one note to drag up or down. The
/// app's own piano rolls need a song's window around them; this needs only a width.
struct PhraseRoll: View {
    let model: ProjectViewModel
    let track: TrackID
    let noteID: Note.ID
    let celebration: Celebration?
    /// Where the drag began.
    @State private var from: Int?
    @State private var pitches = 48...84
    @FocusState private var focused: Bool
    @Environment(\.saudadeStyle) private var style

    @Environment(\.stageIsShort) private var isShort

    static let noteHeight: CGFloat = 10

    private var notes: [Note] { model.displayedSnapshot?.track(track).notes ?? [] }
    private var note: Note? { notes.first { $0.id == noteID } }
    private var range: ClosedRange<Double> { model.loopRange ?? 0...max(model.duration, 1) }

    /// Not what only begins the next bar.
    private func shows(_ note: Note) -> Bool { note.start >= range.lowerBound - 0.01 && note.start < range.upperBound - 0.01 }

    var body: some View {
        GeometryReader { geo in
            let plan = Plan(size: geo.size, range: range, pitches: pitches)
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    for beat in model.displayedSnapshot?.beatGrid?.beats(from: range.lowerBound, to: range.upperBound) ?? [] {
                        let x = plan.x(beat.time)
                        context.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(.white.opacity(beat.isBar ? 0.22 : 0.08)))
                    }
                    for n in notes where n.id != noteID && shows(n) {
                        context.fill(Path(roundedRect: plan.rect(n), cornerRadius: 3), with: .color(track.stageColor.opacity(0.5)))
                    }
                }
                Playhead(model: model, plan: plan)
                // In front, so the name on it can always be read.
                if let note { handle(note, plan) }
                if let celebration, let note {
                    let at = plan.rect(note)
                    ConfettiBurst(origin: CGPoint(x: at.midX, y: at.midY), colors: ConfettiBurst.colors(model.project.style), isLarge: false)
                        .id(celebration.id)
                }
            }
        }
        .frame(height: isShort ? 180 : 220)
        .background(Color.white.opacity(0.06), in: .rect(cornerRadius: 16, style: .continuous))
        .onAppear {
            let all = notes.filter(shows).map(\.pitch)
            if let low = all.min(), let high = all.max() { pitches = (low - 2)...(high + 7) }
        }
    }

    private func handle(_ note: Note, _ plan: Plan) -> some View {
        let rect = plan.rect(note), isHeld = from != nil
        return RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(track.stageColor)
            .overlay { RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white, lineWidth: 2) }
            .frame(width: rect.width + 6, height: rect.height + 6)
            .overlay { TutorialNoteMark(model: model, note: note, showsName: false) }
            .scaleEffect(isHeld ? 1.12 : 1)
            // A finger's size to take hold of, and as wide as the note.
            .frame(width: max(rect.width + 24, 64), height: 64)
            .contentShape(Rectangle())
            .saudadeFocusRing(focused, in: RoundedRectangle(cornerRadius: 10), onStage: true)
            .overlay(alignment: .top) {
                // After the ring, which it lies across.
                if model.isInNoteGesture {
                    TutorialNoteName(pitch: note.pitch).offset(y: SaudadePlatform.current.isTouch ? -42 : -15)
                }
            }
            .position(x: rect.midX, y: rect.midY)
            .animation(.spring(duration: 0.18), value: note.pitch)
            .modifier(PadPress { press, at in
                switch press {
                case .began:
                    focused = true
                    from = note.pitch
                    start = at.y
                    model.beginNoteGesture()
                case .moved:
                    guard let from else { return }
                    move(to: from + Int(((start - at.y) / plan.step).rounded()))
                case .ended:
                    from = nil
                    model.endNoteGesture()
                }
            })
            .focusable(interactions: .edit)
            .focused($focused)
            .focusEffectDisabled()
            #if os(macOS)
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                move(to: note.pitch + (press.key == .upArrow ? 1 : -1))
                return .handled
            }
            .pointerStyle(.rowResize)
            #endif
            .accessibilityElement()
            .accessibilityLabel("Note to change")
            .accessibilityValue(NoteDescription.pitchName(note.pitch))
            .accessibilityAdjustableAction { move(to: note.pitch + ($0 == .increment ? 1 : -1)) }
            .accessibilityIdentifier("onboarding-phrase-note")
    }
    @State private var start: CGFloat = 0

    /// To the nearest note of the key on the way there (the model sees to that), heard at once.
    private func move(to pitch: Int) {
        guard let before = note?.pitch else { return }
        let wanted = min(max(pitch, pitches.lowerBound), pitches.upperBound)
        guard wanted != before else { return }
        model.updateEditingNotes(notes.map { n in
            guard n.id == noteID else { return n }
            var n = n
            n.pitch = wanted
            return n
        }, for: track)
        guard let now = note, now.pitch != before else { return }
        StageHaptics.selection()
        model.previewNote(pitch: now.pitch, velocity: 88, track: track, length: 0.5)
    }

    struct Plan: Equatable {
        let size: CGSize
        let range: ClosedRange<Double>
        let pitches: ClosedRange<Int>

        /// The height of a semitone.
        var step: CGFloat { (size.height - PhraseRoll.noteHeight * 2) / CGFloat(max(pitches.count - 1, 1)) }
        func x(_ time: Double) -> CGFloat {
            8 + CGFloat((time - range.lowerBound) / (range.upperBound - range.lowerBound)) * (size.width - 16)
        }
        func rect(_ note: Note) -> CGRect {
            let x = x(note.start), end = self.x(min(note.start + note.duration, range.upperBound))
            let y = PhraseRoll.noteHeight + CGFloat(pitches.upperBound - note.pitch) * step
            return CGRect(x: x, y: y - PhraseRoll.noteHeight / 2, width: max(end - x - 1, 4), height: PhraseRoll.noteHeight)
        }
    }

    /// On its own, so that only it is drawn again as the phrase plays.
    private struct Playhead: View {
        let model: ProjectViewModel
        let plan: Plan

        var body: some View {
            Rectangle().fill(.white.opacity(0.7)).frame(width: 1.5, height: plan.size.height)
                .offset(x: plan.x(min(max(model.position, plan.range.lowerBound), plan.range.upperBound)))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
