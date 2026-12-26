import AVFoundation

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

/// The app being driven by its tests. The unit tests run inside it; the UI tests start it on its
/// own, with `--mute`.
enum TestRun {
    static let isUnitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    /// Nothing reaches the speakers.
    static let isMuted = isUnitTests || CommandLine.arguments.contains("--mute")
}

extension AVAudioEngine {
    /// Starts an engine that plays through the speakers. Under the tests it plays as usual but the
    /// device's output is at zero: after the mixer, so tests that listen there still hear it.
    /// Call it inside `AudioGraphLock`. (Offline renders use `start()`: they never sound.)
    func startLive() throws {
        if TestRun.isMuted { muteDevice() }
        try start()
        if TestRun.isMuted { muteDevice() }   // starting can set the unit up again
    }

    private func muteDevice() {
        guard let unit = outputNode.audioUnit else { return }
        AudioUnitSetParameter(unit, kHALOutputParam_Volume, kAudioUnitScope_Global, 0, 0, 0)
    }

    /// For tests: the device output's volume, 1 when it isn't muted.
    var deviceVolume: Float? {
        guard let unit = outputNode.audioUnit else { return nil }
        var volume: Float = -1
        guard AudioUnitGetParameter(unit, kHALOutputParam_Volume, kAudioUnitScope_Global, 0, &volume) == noErr else { return nil }
        return volume
    }
}
