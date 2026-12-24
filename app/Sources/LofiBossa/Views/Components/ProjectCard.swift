import SwiftUI

/// A project in a library grid (components/ProjectCard): its sleeve, a four-lane thumbnail on the
/// stage of the project's style, then the name and the liner-note line. The card is the sleeve;
/// a `surface` frame appears only on hover, focus or selection.
///
///     LazyVGrid(columns: ProjectCard.columns) {
///         ForEach(projects) { project in
///             ProjectCard(project: project) { open(project) }
///                 .contextMenu { … }          // Open, Rename, Duplicate, Export…, Delete
///         }
///     }
///
/// In Recently Deleted pass `trashDaysLeft` and the meta line shows the days left instead of the
/// date. The action opens the project; the consumer adds the context menu and any extra
/// accessibility actions.
struct ProjectCard: View {
    let project: Project
    var isSelected = false
    /// Days until a deleted project is purged; nil for a live project.
    var trashDaysLeft: Int? = nil
    let action: () -> Void
    /// Optional: the render tests draw cards without a session.
    @Environment(AppSession.self) private var session: AppSession?

    /// Adaptive grid columns: 180–240 pt on Mac and iPad (`space-24` gaps), two on iPhone.
    static var columns: [GridItem] {
        if SaudadePlatform.current == .phone {
            return Array(repeating: GridItem(.flexible(), spacing: SaudadeSpace.s12, alignment: .top), count: 2)
        }
        return [GridItem(.adaptive(minimum: SaudadeSize.projectCardMin, maximum: SaudadeSize.projectCardMax),
                         spacing: SaudadeSpace.s24, alignment: .top)]
    }

    /// Row spacing to pair with `columns`.
    static var rowSpacing: CGFloat { SaudadePlatform.current == .phone ? SaudadeSpace.s16 : SaudadeSpace.s28 }

    var body: some View {
        let writing = trashDaysLeft == nil ? session?.writingState(of: project.id) : nil
        Button(action: action) {
            VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                ProjectSleeve(project: project)
                VStack(alignment: .leading, spacing: SaudadeSpace.s2) {
                    Text(project.name)
                        .saudadeFont(.headline)
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                    if let writing {
                        WritingLabel(state: writing, color: SaudadeStyle(project.style).accent)
                            .cardMeta()
                            .lineLimit(1)
                    } else {
                        Text(meta)
                            .cardMeta()
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, SaudadeSpace.s2)
            }
        }
        .buttonStyle(ProjectCardButtonStyle(isSelected: isSelected))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(project.name)
        .accessibilityValue([writing?.spoken, spokenMeta].compactMap(\.self).joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(project.name)
    }

    /// "LO-FI · 1:15 · 2 DAYS", or "LO-FI · 1:15 · 12 DAYS LEFT" in Recently Deleted.
    var meta: String { Self.meta(for: project, trashDaysLeft: trashDaysLeft) }

    static func meta(for project: Project, trashDaysLeft: Int? = nil, now: Date = .now) -> String {
        let when: String
        if let days = trashDaysLeft {
            when = L("\(days) days left")
        } else {
            when = age(of: project.modifiedAt, now: now)
        }
        // iPhone's two narrow columns: the style is on the sleeve's tag (`ProjectCardExtras`), so
        // the line keeps only the length and the date and is never cut short.
        if SaudadePlatform.current == .phone && trashDaysLeft == nil {
            return [formatTimecode(project.lengthSeconds), when].joined(separator: " · ")
        }
        return [project.style.shortTitle, formatTimecode(project.lengthSeconds), when].joined(separator: " · ")
    }

    /// "Today", "1 day", "12 days", then the date ("Mar 4").
    static func age(of date: Date, now: Date = .now) -> String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: now)).day ?? 0
        switch days {
        case ..<1: return L("Today")
        case 1: return L("1 day")
        case 2..<30: return L("\(days) days")
        default: return date.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    private var spokenMeta: String {
        let when = trashDaysLeft.map { L("\($0) days left") }
            ?? Self.spokenRelative.localizedString(for: project.modifiedAt, relativeTo: .now)
        return [project.style.title, formatTimecode(project.lengthSeconds), when].joined(separator: ", ")
    }

    private static let spokenRelative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        f.dateTimeStyle = .named
        return f
    }()
}

/// "Writing…" with a little moving wave, or "#2 in line", where a song's card or row has its
/// liner-note line. It takes the font and colour of the line it stands in for.
struct WritingLabel: View {
    let state: ProjectViewModel.WritingState
    /// The wave's.
    var color: Color

    var body: some View {
        HStack(spacing: SaudadeSpace.s4) {
            if state == .writing { WritingBars(color: color) }
            Text(verbatim: state.label)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.spoken)
    }
}

/// Four small bars that rise and fall while a song is written; still under Reduce Motion.
struct WritingBars: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { tl in
            let t = reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    Capsule().fill(color)
                        .frame(width: 2.5, height: 4 + 9 * (0.5 + 0.5 * sin(t * 5 - Double(i) * 0.9)))
                }
            }
            .frame(height: 14)
        }
        .accessibilityHidden(true)
    }
}

/// Days until a project in Recently Deleted is purged.
extension Project {
    @MainActor var trashDaysLeft: Int? {
        guard let deletedAt else { return nil }
        let purge = Calendar.current.date(byAdding: .day, value: ProjectStore.trashRetentionDays, to: deletedAt) ?? deletedAt
        return max(Calendar.current.dateComponents([.day], from: .now, to: purge).day ?? 0, 0)
    }
}

/// Hover frame, selection wash and ring, focus ring and press scale for `ProjectCard`.
private struct ProjectCardButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        CardBody(configuration: configuration, isSelected: isSelected)
    }

    private struct CardBody: View {
        let configuration: Configuration
        let isSelected: Bool
        @Environment(\.saudadeStyle) private var style
        @Environment(\.isFocused) private var isFocused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovered = false

        private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: SaudadeRadius.card, style: .continuous) }
        private var framed: Bool { isHovered || isSelected }

        var body: some View {
            configuration.label
                .padding(SaudadeSpace.s8)
                .background {
                    if isSelected {
                        shape.fill(style.wash)
                    } else if isHovered {
                        shape.fill(Color.surface)
                    }
                }
                .overlay {
                    if isSelected { shape.strokeBorder(style.accent, lineWidth: SaudadeStroke.playhead) }
                }
                .modifier(HoverShadow(active: isHovered))
                .contentShape(shape)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .saudadeFocusRing(isFocused, cornerRadius: SaudadeRadius.card)
                .focusEffectDisabled()
                .onHover { isHovered = $0 }
                .animation(SaudadeMotion.easeOut(SaudadeMotion.quick), value: isHovered)
                .animation(SaudadeMotion.press, value: configuration.isPressed)
        }
    }

    private struct HoverShadow: ViewModifier {
        let active: Bool
        func body(content: Content) -> some View {
            if active {
                content.saudadeShadow(.raised, cornerRadius: SaudadeRadius.card)
            } else {
                content
            }
        }
    }
}

/// A project's sleeve: the four lanes drawn small on the stage of its style, square, with
/// `radius-sleeve` corners. A project with no take yet shows the empty stage with its lane lines.
struct ProjectSleeve: View {
    let project: Project
    @Environment(ProjectStore.self) private var store: ProjectStore?

    var body: some View {
        if let image = store?.image(project.pictureFile, of: project.id) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { Image(decorative: image, scale: 1).resizable().scaledToFill() }
                .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.sleeve, style: .continuous))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else {
            lanes
        }
    }

    private var lanes: some View {
        let style = SaudadeStyle(project.style)
        let snapshot = project.current?.snapshot
        let ids = snapshot?.trackIDs ?? TrackID.core
        let duration = max(project.lengthSeconds, 1)
        return VStack(spacing: 0) {
            ForEach(Array(ids.enumerated()), id: \.element) { index, id in
                ZStack {
                    if index > 0 {
                        Rectangle().fill(Color.stageLine).frame(height: 1)
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                    NoteLaneView(notes: snapshot?.track(id).notes ?? [], duration: duration, color: id.stageColor,
                                 isDrums: id == .drums)
                        .padding(.vertical, 3)
                }
            }
        }
        .padding(SaudadeSpace.s8)
        .background(style.stage)
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: SaudadeRadius.sleeve, style: .continuous))
        .overlay {
            // Under Increase Contrast the sleeve keeps an edge on the light canvas.
            RoundedRectangle(cornerRadius: SaudadeRadius.sleeve, style: .continuous)
                .strokeBorder(Color.hairline, lineWidth: SaudadeStroke.hairline)
        }
        .drawingGroup()       // the thumbnail is drawn once, as one layer
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension MusicStyle {
    /// The compact name for meta lines on cards: "Lo-Fi", "Bossa".
    var shortTitle: String { self == .lofi ? "Lo-Fi" : "Bossa" }
}

extension View {
    /// The `meta` style at the cards' 11 pt (13 on iPhone, scaling with Dynamic Type): mono,
    /// uppercase, +0.06 em, tabular. For ProjectCard and MoodCard, whose meta lines are tight.
    func cardMeta() -> some View {
        modifier(CardMetaModifier())
    }
}

private struct CardMetaModifier: ViewModifier {
    @ScaledMetric(relativeTo: .caption) private var size: CGFloat = SaudadePlatform.current == .phone ? 13 : 11
    func body(content: Content) -> some View {
        content
            .font(.system(size: SaudadePlatform.current == .mac ? 11 : size, weight: .medium, design: .monospaced))
            .monospacedDigit()
            .tracking(0.66)
            .textCase(.uppercase)
            .foregroundStyle(Color.ink3)
    }
}
