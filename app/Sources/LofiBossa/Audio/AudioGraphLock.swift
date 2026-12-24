import Foundation

/// One lock for every AVAudioEngine graph change in the app: start, stop, entering and leaving
/// manual rendering mode, loading a sampler's instrument, and tearing an engine down. CoreAudio
/// aborts (SIGTRAP in CAVerboseAbort) when two of these overlap on different threads, as when the
/// Radio's offline renderer starts its engine on its own queue while the main thread releases a
/// closed project's engine. Each hold is one short graph call, never a whole render, so the main
/// thread waits at most for one start, stop or song's worth of instruments. Recursive, so a
/// locked call may make another.
enum AudioGraphLock {
    private static let lock = NSRecursiveLock()

    static func run<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }
}
