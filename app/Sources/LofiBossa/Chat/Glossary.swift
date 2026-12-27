import Foundation

/// The words of the app and of music, each with one plain, checked sentence. Talk explains a word
/// with these and never from the language model's memory, which makes meanings up.
enum GlossaryTerm: String, CaseIterable, Sendable {
    case warmth, reverb, echo, grit, vinyl, wobble, pump, tape, busyness, noteLength, groove, dynamics, tempo, key, minor, major, chord, take

    var title: String {
        switch self {
        case .warmth: L("Warmth")
        case .reverb: L("Reverb")
        case .echo: L("Echo")
        case .grit: L("Grit")
        case .vinyl: L("Vinyl")
        case .wobble: L("Wobble")
        case .pump: L("Pump")
        case .tape: L("Tape")
        case .busyness: L("Busyness")
        case .noteLength: L("Note length")
        case .groove: L("Groove")
        case .dynamics: L("Dynamics")
        case .tempo: L("Tempo")
        case .key: L("Key")
        case .minor: L("Minor")
        case .major: L("Major")
        case .chord: L("Chord")
        case .take: L("Take")
        }
    }

    var meaning: String {
        switch self {
        case .warmth: L("Warmth softens the high notes, as if the song played in the next room.")
        case .reverb: L("Reverb is the sound of a room. More of it makes the music feel farther away.")
        case .echo: L("Echo repeats each note, a little quieter each time.")
        case .grit: L("Grit roughens an instrument, like an old sampler with worn chips.")
        case .vinyl: L("Vinyl adds the hiss and crackle of an old record.")
        case .wobble: L("Wobble bends the pitch slowly up and down, like a worn cassette.")
        case .pump: L("Pump makes the band dip at every kick drum and swell back after it.")
        case .tape: L("Tape gives the whole song the rounded, slightly crushed sound of a cassette.")
        case .busyness: L("Busyness is how many notes the instruments play. New notes follow it.")
        case .noteLength: L("Note length decides whether new notes are short and separate or long and flowing.")
        case .groove: L("Groove is how tightly new notes sit on the beat. Loose feels human, tight feels steady.")
        case .dynamics: L("Dynamics is the difference between soft and loud notes. More of it sounds more expressive.")
        case .tempo: L("Tempo is the speed of the beat, counted in beats per minute.")
        case .key: L("The key is the family of notes the song is built from, and the note that feels like home.")
        case .minor: L("Minor keys usually sound darker or more wistful than major ones.")
        case .major: L("Major keys usually sound brighter or more settled than minor ones.")
        case .chord: L("A chord is three or more notes played together. It gives each moment its colour.")
        case .take: L("A take is one complete version of the song, with its own notes. Older takes stay in Versions.")
        }
    }

    /// The knob of the whole song it names, so a lesson can be heard with and without it; nil when
    /// there is none that is heard at once.
    var knob: WritableKeyPath<MixEffects, Double>? {
        switch self {
        case .warmth: \.warmth
        case .reverb: \.reverb
        case .vinyl: \.vinyl
        case .wobble: \.wobble
        case .pump: \.pump
        case .tape: \.tape
        default: nil
        }
    }
    var isHeardAtOnce: Bool { knob != nil }

    /// The terms a message names, in the order of this list. Whole words only: "keys" is an
    /// instrument, not a key.
    static func named(in text: String) -> [GlossaryTerm] {
        let folded = OfflineIdeas.fold(text)
        return allCases.filter { $0.words.contains { OfflineChat.isWhole(OfflineIdeas.fold($0), in: folded) } }
    }

    private var words: [String] {
        switch self {
        case .warmth: ["warmth", "warm", "wärme", "calidez", "chaleur", "calore", "calor", "温暖度", "温暖"]
        case .reverb: ["reverb", "hall", "reverberación", "réverbération", "riverbero", "混响"]
        case .echo: ["echo", "eco", "écho", "回声"]
        case .grit: ["grit", "rauheit", "aspereza", "grain", "grana", "颗粒感"]
        case .vinyl: ["vinyl", "crackle", "vinilo", "vinyle", "vinile", "vinil", "黑胶"]
        case .wobble: ["wobble", "leiern", "ondulación", "pleurage", "oscillazione", "oscilação", "抖动"]
        case .pump: ["pump", "pumping", "pumpen", "bombeo", "pompage", "pompaggio", "pulsação", "泵感"]
        case .tape: ["tape", "cassette", "kassette", "cinta", "casete", "bande", "nastro", "cassetta", "fita", "磁带"]
        case .busyness: ["busyness", "density", "dichte", "densidad", "densité", "densità", "densidade", "密度"]
        case .noteLength: ["note length", "notenlänge", "duración de las notas", "durée des notes", "durata delle note", "duração das notas", "音符长度"]
        case .groove: ["groove", "律动"]
        case .dynamics: ["dynamics", "dynamik", "dinámica", "dynamique", "dinamica", "dinâmica", "力度变化", "力度"]
        case .tempo: ["tempo", "bpm", "andamento", "velocidad", "vitesse", "velocità", "velocidade", "速度"]
        case .key: ["key", "tonart", "tonalidad", "tonalité", "tonalità", "tom", "调"]
        case .minor: ["minor", "moll", "menor", "mineur", "minore", "小调"]
        case .major: ["major", "dur", "mayor", "majeur", "maggiore", "maior", "大调"]
        case .chord: ["chord", "chords", "akkord", "akkorde", "acorde", "acordes", "accord", "accords", "accordo", "accordi", "和弦"]
        case .take: ["take", "takes", "toma", "prise", "版本"]
        }
    }
}
