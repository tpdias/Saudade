import Foundation
import Observation

/// One take is written at a time (the model is one piece of hardware); takes asked for while
/// another is being written wait here, in order, and start when their turn comes. A song can have
/// several takes in line.
@MainActor @Observable
final class GenerationQueue {
    struct Entry: Identifiable, Equatable {
        let id = UUID()
        let project: Project.ID
        static func == (a: Entry, b: Entry) -> Bool { a.id == b.id }
    }

    /// The take being written now.
    private(set) var running: Entry?
    /// Takes waiting, in order: the first is next.
    private(set) var waiting: [Entry] = []
    @ObservationIgnored private var starters: [Entry.ID: (Entry) -> Void] = [:]

    /// Starts `start` now if nothing is being written, otherwise lines it up.
    func request(_ project: Project.ID, start: @escaping (Entry) -> Void) {
        let entry = Entry(project: project)
        if running == nil {
            running = entry
            start(entry)
        } else {
            waiting.append(entry)
            starters[entry.id] = start
        }
    }

    /// A take ended (finished, failed or stopped): the next one in line starts.
    func finished(_ entry: Entry) {
        guard running == entry else { return }
        running = nil
        guard !waiting.isEmpty else { return }
        let next = waiting.removeFirst()
        let start = starters.removeValue(forKey: next.id)
        running = next
        start?(next)
    }

    /// Every take this song has waiting leaves the line. Returns whether there were any.
    @discardableResult
    func leave(_ project: Project.ID) -> Bool {
        let leaving = waiting.filter { $0.project == project }
        guard !leaving.isEmpty else { return false }
        waiting.removeAll { $0.project == project }
        for e in leaving { starters[e.id] = nil }
        return true
    }

    /// 1 = next up: the song's first take in line; nil = none waiting.
    func position(of project: Project.ID) -> Int? { waiting.firstIndex { $0.project == project }.map { $0 + 1 } }

    /// How many takes of this song are waiting.
    func count(of project: Project.ID) -> Int { waiting.filter { $0.project == project }.count }
}
