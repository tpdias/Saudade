import Foundation

/// The library's search, on every layout: a song's name (any part of it), or the start of a word
/// in its style, key or mood as the app shows them in the reader's language.
enum SongSearch {
    static func matches(_ project: Project, _ query: String, locale: Locale = .current) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty || project.name.localizedStandardContains(query) { return true }
        let wanted = compact(query, locale)
        guard !wanted.isEmpty else { return false }
        return facts(of: project, locale: locale).contains { fact in
            // Chinese has no spaces between words: any part counts.
            if wanted.unicodeScalars.contains(where: \.properties.isIdeographic) { return compact(fact, locale).contains(wanted) }
            return wordStarts(in: fact).contains { compact(fact[$0...], locale).hasPrefix(wanted) }
        }
    }

    private static func facts(of project: Project, locale: Locale) -> [String] {
        [project.style.title,
         (project.key ?? project.currentSnapshot?.detectedKey).map { MusicKey.display($0, locale: locale) },
         project.songMood.map { localizedName($0.name) }].compactMap(\.self)
    }

    /// "Lo-Fi", "lo fi" and "LOFI" are the same, and so are "C♯" and "C#", "ré" and "re".
    private static func compact(_ text: some StringProtocol, _ locale: Locale) -> String {
        text.replacingOccurrences(of: "♯", with: "#")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
            .filter { $0.isLetter || $0.isNumber || $0 == "#" }
    }

    private static func wordStarts(in text: String) -> [String.Index] {
        text.indices.filter { i in
            text[i].isLetter && (i == text.startIndex || !(text[text.index(before: i)].isLetter))
        }
    }
}

extension Project {
    /// The mood it was started from. Songs made before that was kept: the mood whose settings it
    /// still has.
    var songMood: ScenePreset? {
        if let mood { return ScenePreset.all.first { $0.name == mood } }
        return ScenePreset.all.first {
            $0.style == style && $0.tempo == tempo && $0.key == key && $0.busyness == busyness && $0.noteLength == noteLength
        }
    }
}
