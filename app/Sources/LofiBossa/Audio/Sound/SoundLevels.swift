import Foundation

/// How much to turn each sound up or down, in decibels, so that picking one changes the character
/// and not the loudness. Measured on a phrase in each instrument's own range (`SoundLevelTests`
/// checks them), for every instrument of both sound banks, because the recordings differ a lot.
enum SoundLevels {
    /// For the synth, as loud as the recording it is blended with.
    static func synth(_ id: TrackID, program: UInt8, in bank: URL?) -> Double {
        row(id, program, bank).first ?? 0
    }

    /// For each ready-made sound in the order of `ReadyMadeSound.all`, as loud as Natural.
    static func readyMade(_ id: TrackID, program: UInt8, in bank: URL?) -> [Double] {
        [0] + row(id, program, bank).dropFirst()
    }

    private static func row(_ id: TrackID, _ program: UInt8, _ bank: URL?) -> [Double] {
        (bank?.pathExtension == "sf2" ? generalUser : apple)[id]?[program] ?? []
    }

    /// By General MIDI program: the synth, then the five sounds after Natural.
    private typealias Table = [TrackID: [UInt8: [Double]]]

    /// Apple's bank (Mac).
    private static let apple: Table = [
        .piano: [
            0: [-10.3, 0.5, -1.1, -0.3, -0.5, 1.8],   // Grand Piano
            4: [-4.6, 0, -0.6, 0.5, 0.2, 3.5],   // Electric Piano
            5: [-9.2, 1.4, -0.4, -1.2, -0.2, 2.4],   // Soft Electric Piano
            11: [-6.8, 0.3, -1.6, -0.2, -0.6, 1.9]   // Vibraphone
        ],
        .guitar: [
            24: [-8.6, -0.9, 3, 1, 0.2, 1.5],   // Nylon Guitar
            25: [-7.2, -0.6, -0.4, -2.1, -0.4, 0.2],   // Steel Guitar
            26: [-3.5, -0.7, 0.2, 1, -0.3, 0.5],   // Jazz Guitar
            27: [-11, 1.3, -1.3, -2.1, -0.2, -0]   // Clean Electric
        ],
        .bass: [
            32: [-3.2, -3.1, -2.5, -1.8, -4.3, 1.2],   // Acoustic Bass
            33: [-2.9, -2.9, 0.4, -1.6, -2.8, 3.3],   // Fingered Bass
            35: [-3.3, -2.3, 0.5, -1.2, -2.5, 2.2]   // Fretless Bass
        ],
        .drums: [
            0: [-8.6, 2.3, -2.9, 2.2, -5.5, -1.5],   // Standard Kit
            8: [-8.6, 2.3, -2.9, 2.2, -5.5, -1.5],   // Room Kit
            32: [-8.7, 2.2, -2.9, 2.1, -5.2, -1.4],   // Jazz Kit
            40: [-11.3, 2, -2.9, 2.8, -5.4, -1.3]   // Brush Kit
        ],
        .keys: [
            19: [-7.4, 1.2, -1.1, -0.4, -0, 3.1],   // Church Organ
            48: [-5.3, -0.2, -1.4, -0, -0.4, 5.1],   // String Ensemble
            49: [-5.9, -0.2, -1.5, 0.1, -0.4, 5.1],   // Slow Strings
            52: [-2.6, -0.1, -1.1, -1.3, 0.2, 3.4],   // Choir Aahs
            89: [-5.3, -0.6, -2.2, 0.5, -0.8, 3.7]   // Warm Pad
        ],
        .lead: [
            59: [-7.5, 3.8, -2.8, 3, 0.5, 0.3],   // Muted Trumpet
            65: [-2.7, 1.2, -2.4, -2, 0.5, 0.2],   // Soft Sax
            68: [-1.5, 0.5, -1.7, -5, 0.3, -0.3],   // Oboe
            71: [-0.9, 0.4, -1.3, -3.2, 0.2, -0.8],   // Clarinet
            73: [-1.8, 0.2, -1.4, -4.6, 0.2, -0.4]   // Flute
        ],
        .vibes: [
            9: [-8, 2.9, -1.5, 0.4, -0.5, 2.3],   // Glockenspiel
            10: [-7.2, 0.7, 2.6, -0.8, -0.3, 5.1],   // Music Box
            11: [-5.5, 0.7, -0.6, -0.9, -0.1, 2.4],   // Vibraphone
            12: [-11.5, 0.9, -2.4, -0.5, 0.2, 1.1]   // Marimba
        ]
    ]

    /// GeneralUser GS (iPhone and iPad).
    private static let generalUser: Table = [
        .piano: [
            0: [0.6, 0.5, 1.3, -0.1, -0.2, 3.1],   // Grand Piano
            4: [0.6, 0.1, 1, 0.1, -0.3, 3.4],   // Electric Piano
            5: [-14.4, 7.6, 0.7, -0.1, -0, 2.7],   // Soft Electric Piano
            11: [-2.5, 0.3, -1.5, -0.2, -0.6, 2.4]   // Vibraphone
        ],
        .guitar: [
            24: [-4.4, -0.7, 0.7, 2, 0.1, 1.4],   // Nylon Guitar
            25: [0.4, 0.6, -1.6, -0.5, -0.3, 0.1],   // Steel Guitar
            26: [-4.1, -0.9, 1.7, 3.9, -0, 1.2],   // Jazz Guitar
            27: [-6.5, 0.5, -1.1, -3.3, -0.1, 0.4]   // Clean Electric
        ],
        .bass: [
            32: [-4.4, -3, -0, -1.9, -3.1, 1.9],   // Acoustic Bass
            33: [0.4, -2.2, -1, -1.3, -3.4, 2],   // Fingered Bass
            35: [1.7, -3.1, 1.8, -1.8, -2.5, 3.5]   // Fretless Bass
        ],
        .drums: [
            0: [-7.9, 1.9, -3.5, 1.2, -5.1, -1.6],   // Standard Kit
            8: [-5.6, 1.7, -2.8, 1, -4.9, -1.8],   // Room Kit
            32: [-7.7, 2.1, -3.4, 0.3, -5.3, -1.8],   // Jazz Kit
            40: [-8.9, 2.4, -3.7, 0.8, -5.3, -1.9]   // Brush Kit
        ],
        .keys: [
            19: [-1.8, 0.2, -0.9, 0.1, -0.2, 4.6],   // Church Organ
            48: [-1.1, 0.2, -1.3, -0.6, 0, 3.5],   // String Ensemble
            49: [-1.1, 0.2, -1.4, -0.6, 0, 3.5],   // Slow Strings
            52: [1.6, 0.1, -1, -1.4, 0.1, 3.5],   // Choir Aahs
            89: [1.6, 0.2, -1, -1.7, -0.1, 3.7]   // Warm Pad
        ],
        .lead: [
            59: [-6.3, 3.2, -3.2, 2, 0.6, -0.1],   // Muted Trumpet
            65: [-2.1, 0.6, -1.7, -3.5, 0.4, 0],   // Soft Sax
            68: [-1.9, 0.3, -1.2, -5.9, 0.3, 0.1],   // Oboe
            71: [0, 0.3, -0.8, -2.9, 0.5, -0.1],   // Clarinet
            73: [0.3, 0, -0.7, -3.6, -0.2, 0.2]   // Flute
        ],
        .vibes: [
            9: [-6.1, 2, -1, -0.1, 0.3, 2.4],   // Glockenspiel
            10: [-0.4, 0.3, 0.4, -1.7, 0.4, 3.1],   // Music Box
            11: [-2.3, 0.2, -1.1, -1.1, -0, 2],   // Vibraphone
            12: [4, 0.1, -2.7, -1.3, -1, 0.5]   // Marimba
        ]
    ]
}
