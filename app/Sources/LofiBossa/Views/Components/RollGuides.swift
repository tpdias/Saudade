import SwiftUI

/// What both piano rolls draw behind the notes (bar and beat lines, the song's key) and the edit
/// commands they offer by touch.
enum RollGuides {
    /// "Key guide", on until turned off.
    static let keyGuideKey = "lfb.keyGuide"

    /// The snap menus' beat choices; tagged "b:<beats>" (`NoteSnap.init(choice:grid:)`).
    static let beatSnapOptions: [(beats: Double, label: String)] =
        [(0.25, "1/16"), (0.5, "1/8"), (1, L("Beat")), (4, L("Bar"))]

    // MARK: Bar and beat lines

    enum Weight { case bar, beat, fine }
    struct Line: Equatable {
        var time: Double
        var weight: Weight
    }

    /// Lines of one kind are at least this far apart; closer ones are left out.
    static let minSpacing = 14.0

    /// The lines between two times, counted from the song's first beat: bars (every second or
    /// fourth one when far out), beats once there is room, then eighths and sixteenths. nil when
    /// the song has no beat to count from: the roll keeps its time grid.
    static func lines(grid: BeatGrid?, from: Double, to: Double, pointsPerSecond: Double) -> [Line]? {
        guard let grid, grid.isUsable, pointsPerSecond > 0 else { return nil }
        let beatWidth = grid.beat * pointsPerSecond
        let showsBeats = beatWidth >= minSpacing
        let split = beatWidth / 4 >= minSpacing ? 4 : beatWidth / 2 >= minSpacing ? 2 : 1
        var bars = 1
        while Double(bars) * grid.bar * pointsPerSecond < minSpacing, bars < 1024 { bars *= 2 }
        let step = showsBeats ? grid.beat / Double(split) : grid.bar * Double(bars)
        let perBar = split * grid.beatsPerBar

        let start = max(from, 0)
        var out: [Line] = []
        var i = Int(((start - grid.offset) / step - 1e-6).rounded(.up))
        while true {
            let t = grid.offset + Double(i) * step
            guard t <= to else { return out }
            out.append(Line(time: t, weight: !showsBeats || i % perBar == 0 ? .bar : i % split == 0 ? .beat : .fine))
            i += 1
        }
    }

    // MARK: The song's key

    /// The rows of a key. nil for the drums, whose rows are sounds, and without a known key.
    struct KeyRows: Equatable {
        enum Row { case root, inKey }
        let root: Int
        let pitchClasses: Set<Int>

        init?(key: String?, track: TrackID) {
            guard track != .drums, let key, let classes = MusicKey.pitchClasses[key],
                  let tonic = key.split(separator: " ").first,
                  let root = NoteName.letters.firstIndex(of: String(tonic)) else { return nil }
            self.root = root
            pitchClasses = classes
        }

        func row(_ pitch: Int) -> Row? {
            let pc = ((pitch % 12) + 12) % 12
            return pc == root ? .root : pitchClasses.contains(pc) ? .inKey : nil
        }
    }

    /// How strong a row's tint is: faint, so the notes stand out.
    static func opacity(_ row: KeyRows.Row, increasedContrast: Bool) -> Double {
        switch row {
        case .root: increasedContrast ? 0.26 : 0.16
        case .inKey: increasedContrast ? 0.12 : 0.07
        }
    }

    /// What the Key guide control does, with the key it shows.
    static func keyGuideHelp(_ key: String?) -> String {
        key.map { L("Shades the rows of \(MusicKey.display($0)), its root a little stronger") } ?? L("This song has no key to show")
    }
}

#if os(iOS)
// MARK: - Edit commands by touch

/// Select All, Copy, Paste and Duplicate for a roll, in the order they are shown.
struct RollEditCommands {
    struct Command: Identifiable {
        let id: String
        let title: LocalizedStringKey
        let symbol: String
        let isEnabled: Bool
        let action: () -> Void
    }
    let all: [Command]

    init(hasNotes: Bool, hasSelection: Bool, canPaste: Bool, selectAll: @escaping () -> Void,
         copy: @escaping () -> Void, paste: @escaping () -> Void, duplicate: @escaping () -> Void) {
        all = [
            Command(id: "select-all", title: "Select All", symbol: "checkmark.circle", isEnabled: hasNotes, action: selectAll),
            Command(id: "copy", title: "Copy", symbol: "doc.on.doc", isEnabled: hasSelection, action: copy),
            Command(id: "paste", title: "Paste", symbol: "doc.on.clipboard", isEnabled: canPaste, action: paste),
            Command(id: "duplicate", title: "Duplicate", symbol: "plus.square.on.square", isEnabled: hasSelection, action: duplicate),
        ]
    }
}

/// The commands as 44 pt buttons.
struct RollEditButtons: View {
    let commands: RollEditCommands
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        HStack(spacing: 0) {
            ForEach(commands.all) { c in
                Button(action: c.action) {
                    Image(systemName: c.symbol).font(.system(size: 17))
                        .frame(width: SaudadeSize.Touch.hit, height: SaudadeSize.Touch.hit)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(c.isEnabled ? style.accent : Color.ink3)
                .disabled(!c.isEnabled)
                .accessibilityLabel(Text(c.title))
                .accessibilityShowsLargeContentViewer { Label(c.title, systemImage: c.symbol) }
                .accessibilityIdentifier("roll-\(c.id)")
            }
        }
    }
}

/// The commands in one 44 pt menu, with Redo where the screen has no button for it.
struct RollEditMenu: View {
    let commands: RollEditCommands
    var redo: ProjectViewModel?
    @Environment(\.saudadeStyle) private var style

    var body: some View {
        Menu {
            ForEach(commands.all) { c in
                Button(c.title, systemImage: c.symbol, action: c.action).disabled(!c.isEnabled)
            }
            if let model = redo {
                Divider()
                Button(model.noteRedoTitle.map { L("Redo \($0)") } ?? L("Redo"), systemImage: "arrow.uturn.forward",
                       action: model.redoNoteEdit)
                    .disabled(!model.canRedoNoteEdit)
            }
        } label: {
            Image(systemName: "ellipsis.circle").font(.system(size: 19))
                .foregroundStyle(style.accent)
                .frame(width: SaudadeSize.Touch.hit, height: SaudadeSize.Touch.hit)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Edit notes")
        .accessibilityIdentifier("roll-edit-menu")
    }
}
#endif
