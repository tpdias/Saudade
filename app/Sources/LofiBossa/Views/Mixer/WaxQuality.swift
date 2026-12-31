import Metal

/// How much work the clay may be. A device starts with what its graphics chip is good for, and goes
/// down a step while it is hot, saving power or writing a song, or when its frames take too long.
enum WaxQuality: Int, CaseIterable, Comparable {
    /// Old devices: it moves only while something plays, and slowly.
    case least
    /// The slope of the surface is worked out per corner instead of per pixel.
    case light
    case full

    static func < (a: WaxQuality, b: WaxQuality) -> Bool { a.rawValue < b.rawValue }

    /// Smoothing of the edges. Every device can do 4; not all can do 2.
    func samples(on device: MTLDevice) -> Int { self != .full && device.supportsTextureSampleCount(2) ? 2 : 4 }
    var framesPerSecond: Int { self == .full ? 60 : self == .light ? 30 : 20 }
    /// Most pixels per point.
    var scale: Double { self == .least ? 1.5 : 2 }
    var shadesEveryPixel: Bool { self == .full }
    /// The points of the big body and of the small ones: around, and from top to bottom.
    var fine: (Int, Int) { self == .full ? (200, 130) : self == .light ? (150, 100) : (96, 64) }
    var coarse: (Int, Int) { self == .full ? (84, 56) : self == .light ? (60, 40) : (44, 30) }
    /// Whether it lives while nothing plays.
    var movesAtRest: Bool { self != .least }
    /// Milliseconds a frame may take of the graphics chip.
    var budget: Double { self == .full ? 7 : 12 }
    var next: WaxQuality { WaxQuality(rawValue: rawValue - 1) ?? .least }

    /// The best for a chip: `family` is Apple's number for its generation (7: A14 and M1).
    static func best(isMac: Bool, family: Int) -> WaxQuality {
        if isMac { return family >= 7 ? .full : .light }   // an Intel Mac has none
        return family >= 9 ? .full : family >= 7 ? .light : .least
    }

    static let forThisDevice: WaxQuality = {
        guard let device = MTLCreateSystemDefaultDevice() else { return .least }
        let families: [(MTLGPUFamily, Int)] = [(.apple9, 9), (.apple8, 8), (.apple7, 7)]
        let family = families.first { device.supportsFamily($0.0) }?.1 ?? 0
        #if targetEnvironment(simulator)
        return .light   // it has no family
        #elseif os(macOS)
        return best(isMac: true, family: family)
        #else
        return best(isMac: false, family: family)
        #endif
    }()

    /// What it may be now, given the best for the device and what the user set for effects.
    static func now(best: WaxQuality, effects: NoteEffectsMode = .full, isHot: Bool, savesPower: Bool, isWriting: Bool) -> WaxQuality {
        if isHot || effects == .off { return .least }
        let allowed = effects == .subtle ? min(best, .light) : best
        return savesPower || isWriting ? allowed.next : allowed
    }
}

extension NoteEffectsMode {
    /// The part of the clay's pixels, along each side, that is drawn.
    var resolution: Double {
        switch self { case .full: 1; case .subtle: 0.75; case .off: 2.0 / 3 }
    }
}

/// Notices frames that take too long: not one slow one, but most of two seconds of them.
struct WaxPace {
    private var slow = 0, seen = 0
    /// The time a frame took; true when the clay should become simpler.
    mutating func isTooSlow(_ milliseconds: Double, for quality: WaxQuality) -> Bool {
        seen += 1
        if milliseconds > quality.budget { slow += 1 }
        guard seen >= quality.framesPerSecond * 2 else { return false }
        defer { (slow, seen) = (0, 0) }
        return quality != .least && slow * 3 > seen * 2
    }
}
