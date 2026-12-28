import Foundation
import Observation

/// What the tutorial has no time for, as six short missions on a card in the Library. Each opens the
/// real control and ticks itself once the thing is done, however the person got there. No streaks
/// and no badges; Hide is always there, and the card goes when all six are done.
@MainActor @Observable
final class Explore {
    enum Mission: String, CaseIterable, Identifiable {
        case take, rewrite, mixer, ask, radio, share
        var id: String { rawValue }

        var title: String {
            switch self {
            case .take: L("Another take")
            case .rewrite: L("Rewrite one part")
            case .mixer: L("Give the band a new sound")
            case .ask: L("Ask the band")
            case .radio: L("Radio")
            case .share: L("Share it")
            }
        }
        var line: String {
            switch self {
            case .take: L("The first one stays in Versions.")
            case .rewrite: L("A new bass line; the rest stays.")
            case .mixer: L("One press in the Mixer changes them all.")
            case .ask: L("“What key is this in?”")
            case .radio: L("Music without end, written as you listen.")
            case .share: L("Audio, MIDI, or under a video.")
            }
        }
        var symbol: String {
            switch self {
            case .take: "sparkles"
            case .rewrite: "arrow.triangle.2.circlepath"
            case .mixer: "slider.vertical.3"
            case .ask: "bubble.left.and.text.bubble.right"
            case .radio: "radio"
            case .share: "square.and.arrow.up"
            }
        }
        /// The music model has to be there for it.
        var writes: Bool { self == .take || self == .rewrite || self == .radio }
    }

    /// Unit tests run inside the Mac app: they must not tick anything in the player's own settings.
    static let shared = Explore(defaults: TestRun.isUnitTests ? UserDefaults(suiteName: "unit-tests") ?? .standard : .standard)
    static let key = "lfb.explore"

    private(set) var done: Set<Mission> = []
    /// The card is there: from the end of the tutorial until it is hidden or all done.
    private(set) var isOffered = false
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        guard let saved = defaults.stringArray(forKey: Self.key) else { return }
        isOffered = !saved.contains("hidden")
        done = Set(saved.compactMap(Mission.init))
    }

    var isShown: Bool { isOffered && done.count < Mission.allCases.count }

    /// The tutorial is over. A replay doesn't bring a hidden card back.
    func offer() {
        guard defaults.stringArray(forKey: Self.key) == nil else { return }
        isOffered = true
        save()
    }
    func hide() { isOffered = false; save() }
    func tick(_ mission: Mission) {
        guard isOffered, !done.contains(mission) else { return }
        done.insert(mission)
        save()
    }

    private func save() { defaults.set(done.map(\.rawValue).sorted() + (isOffered ? [] : ["hidden"]), forKey: Self.key) }
}

extension AppSession {
    /// The song the missions are done on: the open one, else the newest that has music.
    var exploreSong: Project? {
        if let open = activeModel?.project, open.hasGenerated { return open }
        return store.active.filter(\.hasGenerated).max { $0.modifiedAt < $1.modifiedAt }
    }

    /// Opens a mission's own control, or starts it where that is all there is to do.
    func start(_ mission: Explore.Mission) {
        if mission == .radio { startRadio(); return }
        guard let project = exploreSong else { return }
        open(project)
        syncActiveModel()
        guard let model = activeModel else { return }
        switch mission {
        case .take:
            model.inspectorTab = .versions
            model.generate()
        case .rewrite:
            let track = model.project.currentSnapshot?.hasTrack(.bass) == true ? TrackID.bass : model.project.currentSnapshot?.trackIDs.first
            if let track { model.selectedTrack = track; model.rewrite(track) }
        case .mixer: model.openMixer()
        case .ask:
            model.inspectorTab = .talk
            model.opensTalk = true
            NotificationCenter.default.post(name: .lfbShowInspector, object: nil)
        case .share: model.opensExport = true
        case .radio: break
        }
    }
}
