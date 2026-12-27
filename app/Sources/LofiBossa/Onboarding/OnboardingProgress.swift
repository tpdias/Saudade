import Foundation

/// Where the tutorial was left, kept beside the songs. Leaving is a pause; Skip and the end are
/// what finish it.
struct OnboardingProgress: Codable, Equatable {
    var step: Int
    var feeling: Feeling
    /// The song being written, or the one the steps are about.
    var song: Project.ID?

    /// Steps still to do, for the card.
    var left: Int { max(Onboarding.Step.yours.rawValue - max(step, Onboarding.Step.note.rawValue), 1) }

    static func file(in root: URL) -> URL { root.appendingPathComponent("tutorial.json") }
    static func pictureFile(in root: URL) -> URL { root.appendingPathComponent("tutorial-picture") }

    static func load(from root: URL) -> OnboardingProgress? {
        (try? Data(contentsOf: file(in: root))).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    }
    func save(in root: URL) {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try? JSONEncoder().encode(self).write(to: Self.file(in: root), options: .atomic)
    }
    static func clear(in root: URL) {
        try? FileManager.default.removeItem(at: file(in: root))
        try? FileManager.default.removeItem(at: pictureFile(in: root))
    }
}
