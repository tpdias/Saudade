import Foundation

/// How hard the Radio may work: how far ahead it writes, how much of the time the model may be
/// busy, and which compute unit it prefers (docs: the Radio plan, R2).
///
/// |            | Eco  | Balanced | Fast    |
/// |------------|------|----------|---------|
/// | ahead      | 75 s | 90 s     | 180 s   |
/// | busy share | 35%  | 60%      | 100%    |
/// | unit       | ANE  | ANE      | fastest |
///
/// The units are the Mac's: iPhone and iPad always use `OnDeviceGeneratorClient.deviceUnit`.
///
/// A stretch is 30 s, so Eco starts the next one with 45 s left: time to write it while resting.
/// If less than `lowWater` is left all the same, the rests are skipped, unless the device is hot.
enum RadioBudget: String, CaseIterable, Codable, Identifiable {
    case eco, balanced, fast
    var id: String { rawValue }

    /// Seconds of music the station keeps written ahead of what is playing.
    var aheadSeconds: Double {
        switch self {
        case .eco: 75
        case .balanced: 90
        case .fast: 180
        }
    }

    /// Seconds of music left under which writing goes at full speed (unless the device is hot).
    static let lowWater = 25.0

    /// The most of the wall-clock time the model may spend computing (see `PacedModel`).
    var busyShare: Double {
        switch self {
        case .eco: 0.35
        case .balanced: 0.6
        case .fast: 1
        }
    }

    var computeUnit: RadioComputeUnit {
        self == .fast ? .fastest : .neuralEngine
    }

    /// One level lower (eco stays eco).
    var lower: RadioBudget {
        switch self {
        case .eco, .balanced: .eco
        case .fast: .balanced
        }
    }

    /// What the station actually runs with under `conditions`: when the device is hot or in Low
    /// Power Mode, one level lower and sparser songs (busyness −0.15).
    func effective(under conditions: RadioConditions) -> RadioPacing {
        let level = conditions.isConstrained ? lower : self
        return RadioPacing(budget: level, busyShare: level.busyShare, computeUnit: level.computeUnit,
                           busynessOffset: conditions.isConstrained ? -0.15 : 0)
    }
}

/// The compute unit the Radio's model prefers. `.fastest` lets Core AI choose (what projects use).
enum RadioComputeUnit: String, Codable {
    case neuralEngine, fastest
}

/// The budget as it applies right now (after `RadioConditions`).
struct RadioPacing: Equatable {
    var budget: RadioBudget
    var busyShare: Double
    var computeUnit: RadioComputeUnit
    /// Added to the mood's busyness for new songs.
    var busynessOffset: Double
}

/// The device conditions the budget adapts to.
struct RadioConditions: Equatable {
    var thermalState: ProcessInfo.ThermalState = .nominal
    var isLowPowerMode = false

    var isHot: Bool { thermalState == .serious || thermalState == .critical }
    var isConstrained: Bool { isLowPowerMode || isHot }

    static var current: RadioConditions {
        RadioConditions(thermalState: ProcessInfo.processInfo.thermalState,
                        isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled)
    }
}
