import SwiftUI

/// On the tutorial's note: its name while it is moved, and a jump each time the loop plays it, so
/// it is clear which one is heard. The size of the note; draws nothing else.
struct TutorialNoteMark: View {
    let model: ProjectViewModel
    let note: Note
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isHeard: Bool {
        model.isPlaying && !model.isInNoteGesture && model.position >= note.start && model.position < note.start + max(note.duration, 0.15)
    }

    var body: some View {
        let isHeard = isHeard
        RoundedRectangle(cornerRadius: SaudadeRadius.note, style: .continuous)
            .fill(.white.opacity(isHeard ? 0.5 : 0))
            .scaleEffect(isHeard && !reduceMotion ? 1.2 : 1)
            .offset(y: isHeard && !reduceMotion ? -4 : 0)
            .animation(isHeard ? .spring(duration: 0.18, bounce: 0.5) : .easeOut(duration: 0.3), value: isHeard)
            .overlay(alignment: .top) {
                if model.isInNoteGesture {
                    Text(verbatim: Self.name(note.pitch))
                        .saudadeFont(.headline)
                        .foregroundStyle(.black)
                        .contentTransition(.identity)
                        .padding(.horizontal, SaudadeSpace.s8).padding(.vertical, 2)
                        .background(.white, in: .capsule)
                        .fixedSize()
                        // Clear of the finger.
                        .offset(y: SaudadePlatform.current.isTouch ? -58 : -34)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// "G", without the octave.
    static func name(_ pitch: Int) -> String { NoteDescription.pitchName(pitch).prefix { $0 != " " }.description }
}

/// A lane that lights up for a moment: Talk has just changed it.
struct LaneFlash: View {
    let isOn: Bool

    var body: some View {
        Color.white.opacity(isOn ? 0.28 : 0)
            .animation(isOn ? nil : .easeOut(duration: 0.7), value: isOn)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
