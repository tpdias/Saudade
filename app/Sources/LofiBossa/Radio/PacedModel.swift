import Foundation

/// How much of the time a job may keep the model busy, 0.05...1 (1: no rest at all). The station
/// changes it while the job runs, when the music written ahead gets short.
final class RadioPace: @unchecked Sendable {
    private let lock = NSLock()
    private var _share: Double

    init(share: Double) { _share = Self.clamped(share) }

    private static func clamped(_ share: Double) -> Double { min(max(share, 0.05), 1) }

    var share: Double {
        get { lock.withLock { _share } }
        set { lock.withLock { _share = Self.clamped(newValue) } }
    }
}

/// A `LogitsModel` that keeps the model busy for at most `share` of the time: after each `feed`
/// it rests for `elapsed × (1/share − 1)`, so busy / (busy + rest) ≤ share. The sampler and the
/// model are unchanged; only the pace between calls is.
///
/// One generation job uses it at a time (like the model it wraps); the counters are locked so
/// a test or the station can read them from elsewhere.
final class PacedModel: LogitsModel, @unchecked Sendable {
    private let base: LogitsModel
    private let pace: RadioPace
    private let lock = NSLock()
    private var _busy: Duration = .zero
    private var _rested: Duration = .zero

    /// The share can change between feeds, through `pace`.
    init(_ base: LogitsModel, pace: RadioPace) {
        self.base = base
        self.pace = pace
    }

    convenience init(_ base: LogitsModel, share: Double) { self.init(base, pace: RadioPace(share: share)) }

    /// Time spent inside the wrapped model, and resting after it.
    var busyTime: Duration { lock.withLock { _busy } }
    var restTime: Duration { lock.withLock { _rested } }

    /// busy / (busy + rest) so far; 0 before the first feed.
    var measuredShare: Double {
        lock.withLock {
            let total = (_busy + _rested).seconds
            return total > 0 ? _busy.seconds / total : 0
        }
    }

    func feed(_ tokens: [Int32], at start: Int) async throws -> [Float] {
        let clock = ContinuousClock()
        let began = clock.now
        let logits = try await base.feed(tokens, at: start)
        let elapsed = clock.now - began
        let share = pace.share
        lock.withLock { _busy += elapsed }
        if share < 1 {
            let rest = elapsed * (1 / share - 1)
            let restBegan = clock.now
            try await Task.sleep(for: rest)
            let rested = clock.now - restBegan
            lock.withLock { _rested += rested }
        }
        return logits
    }
}

extension Duration {
    /// In seconds, as a Double.
    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
