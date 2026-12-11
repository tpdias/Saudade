import Foundation
import Observation

/// One song is written at a time (the model is one piece of hardware); a take asked for while
/// another is being written waits here and starts when its turn comes.
@MainActor @Observable
final class GenerationQueue {
    /// The song being written now.
    private(set) var running: Project.ID?
    /// Songs waiting, in order: the first is next.
    private(set) var waiting: [Project.ID] = []
    @ObservationIgnored private var starters: [Project.ID: () -> Void] = [:]

    /// Starts `start` now if nothing is being written, otherwise lines it up. Asking again for a
    /// song that is already running or waiting does nothing.
    func request(_ id: Project.ID, start: @escaping () -> Void) {
        guard running != id, !waiting.contains(id) else { return }
        if running == nil {
            running = id
            start()
        } else {
            waiting.append(id)
            starters[id] = start
        }
    }

    /// The song's write ended (finished, failed or stopped): the next one in line starts.
    func finished(_ id: Project.ID) {
        guard running == id else { return }
        running = nil
        guard !waiting.isEmpty else { return }
        let next = waiting.removeFirst()
        let start = starters.removeValue(forKey: next)
        running = next
        start?()
    }

    /// A waiting song leaves the line (it was stopped). Returns whether it was waiting.
    @discardableResult
    func leave(_ id: Project.ID) -> Bool {
        guard let i = waiting.firstIndex(of: id) else { return false }
        waiting.remove(at: i)
        starters[id] = nil
        return true
    }

    /// 1 = next up; nil = not waiting.
    func position(of id: Project.ID) -> Int? { waiting.firstIndex(of: id).map { $0 + 1 } }
}
