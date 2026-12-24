import Foundation

/// When the Radio stops for the night. Kept only while the Radio is on, never saved.
enum RadioSleepTimer: String, CaseIterable, Identifiable {
    case off, minutes15, minutes30, minutes60, endOfSong
    var id: String { rawValue }

    /// How long it runs (nil: off, or until the song ends).
    var duration: Duration? {
        switch self {
        case .off, .endOfSong: nil
        case .minutes15: .seconds(15 * 60)
        case .minutes30: .seconds(30 * 60)
        case .minutes60: .seconds(60 * 60)
        }
    }

    var title: String {
        switch self {
        case .off: L("Off")
        case .minutes15: L("15 Minutes")
        case .minutes30: L("30 Minutes")
        case .minutes60: L("60 Minutes")
        case .endOfSong: L("End of Song")
        }
    }
}
