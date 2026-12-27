import Foundation

/// A part of the song a message names: "the ending", "the first half", "at 0:20", "this part".
enum ChatPlace: Equatable, Sendable {
    case intro, ending, middle, firstHalf, secondHalf
    /// "The last 10 seconds."
    case last(Double), first(Double)
    /// "At 0:20", "from 0:10 to 0:18", in seconds.
    case at(Double)
    case between(Double, Double)
    /// "This part": the section selected on the timeline.
    case here

    /// Where it is, and the message without it ("mute the guitar in the first half" → "mute the guitar").
    struct Named: Equatable {
        var place: ChatPlace
        var rest: String
    }

    static func named(in message: String) -> Named? {
        let text = OfflineIdeas.fold(message)
        // Clock times first: they are never anything else.
        let times = matches("\\b(\\d{1,2}):([0-5]\\d)\\b", in: text)
        if let first = times.first {
            func seconds(_ m: Match) -> Double { (Double(m.groups[0]) ?? 0) * 60 + (Double(m.groups[1]) ?? 0) }
            if times.count > 1 {
                let (a, b) = (seconds(first), seconds(times[1]))
                guard a != b else { return Named(place: .at(a), rest: without([first.range, times[1].range], in: text)) }
                return Named(place: .between(min(a, b), max(a, b)), rest: without([first.range.lowerBound..<times[1].range.upperBound], in: text))
            }
            return Named(place: .at(seconds(first)), rest: without([first.range], in: text))
        }
        if let span = matches("\\b(\\d{1,3}) ?(?:seconds?|secs?|sekunden|segundos|secondes|secondi)\\b|(\\d{1,3}) ?秒", in: text).first,
           let length = span.groups.compactMap(Double.init).first, length > 0 {
            for (words, place) in [(Words.last, ChatPlace.last(length)), (Words.first, .first(length))] {
                if let word = find(words, in: text) { return Named(place: place, rest: without([span.range, word], in: text)) }
            }
        }
        // "A softer start" is how an instrument's notes begin, not where the song does.
        let isAttack = OfflineChat.has(OfflineChat.Words.softerStart + OfflineChat.Words.sharperStart, in: text)
        for (place, words) in Words.places where !(isAttack && place == .intro) {
            if let range = find(words, in: text) { return Named(place: place, rest: without([range], in: text)) }
        }
        return nil
    }

    /// Whole bars where it can be: a phrase of four around a moment, four at either end.
    /// nil when the song doesn't reach that far, or nothing is selected.
    func range(bars: [ClosedRange<Double>], length: Double, selection: ClosedRange<Double>?) -> ClosedRange<Double>? {
        guard length > 0, !bars.isEmpty else { return nil }
        let phrase = min(4, max(bars.count / 4, 1))
        /// The bar line nearest to a moment; the song's own ends count as lines.
        func line(_ t: Double) -> Double { ([0, length] + bars.map(\.lowerBound)).min { abs($0 - t) < abs($1 - t) } ?? t }
        func checked(_ a: Double, _ b: Double) -> ClosedRange<Double>? { b - a > 0.2 ? a...b : nil }
        switch self {
        case .intro: return checked(0, bars[phrase - 1].upperBound)
        case .ending: return checked(bars[bars.count - phrase].lowerBound, length)
        case .firstHalf: return checked(0, line(length / 2))
        case .secondHalf: return checked(line(length / 2), length)
        case .middle: return checked(line(length / 3), line(length * 2 / 3))
        case .first(let seconds): return checked(0, min(seconds, length))
        case .last(let seconds): return checked(max(length - seconds, 0), length)
        case .at(let time):
            guard time < length else { return nil }
            let bar = bars.lastIndex { $0.lowerBound <= time } ?? 0
            let start = bar / phrase * phrase
            // A pickup before the first bar belongs to it.
            return checked(start == 0 ? 0 : bars[start].lowerBound, bars[min(start + phrase, bars.count) - 1].upperBound)
        case .between(let a, let b):
            guard a < length else { return nil }
            return checked(a, min(b, length))
        case .here: return selection
        }
    }

    // MARK: Finding

    private struct Match { var range: Range<String.Index>; var groups: [String] }

    private static func matches(_ pattern: String, in text: String) -> [Match] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { m in
            guard let range = Range(m.range, in: text) else { return nil }
            return Match(range: range, groups: (1..<m.numberOfRanges).map { Range(m.range(at: $0), in: text).map { String(text[$0]) } ?? "" })
        }
    }

    /// The longest phrase that is there as whole words.
    private static func find(_ phrases: [String], in text: String) -> Range<String.Index>? {
        for phrase in phrases.map(OfflineIdeas.fold).sorted(by: { $0.count > $1.count }) {
            let isHan = ChatFollowUp.Text.isHan(phrase)
            let pattern = NSRegularExpression.escapedPattern(for: phrase)
            if let range = text.range(of: isHan ? pattern : "\\b\(pattern)\\b", options: .regularExpression) { return range }
        }
        return nil
    }

    private static func without(_ ranges: [Range<String.Index>], in text: String) -> String {
        var out = text
        for range in ranges.sorted(by: { $0.lowerBound > $1.lowerBound }) { out.replaceSubrange(range, with: " ") }
        // "The part at", "around": what led to it goes too.
        for lead in Words.leads { out = out.replacingOccurrences(of: ChatFollowUp.Text.isHan(lead) ? lead : "\\b\(lead)\\b", with: " ", options: .regularExpression) }
        return out.split(separator: " ").joined(separator: " ")
    }

    // Folded: lower case, no accents.
    private enum Words {
        static let first = ["first", "erste", "ersten", "primeros", "premieres", "primi", "primeiros", "前"]
        static let last = ["last", "final", "letzte", "letzten", "ultimos", "dernieres", "ultimi", "最后"]
        static let leads = ["the part", "that part", "the bit", "around", "der teil", "die stelle", "la parte", "le passage", "la partie", "a parte", "o trecho", "那部分", "部分", "那段"]
        static let places: [(ChatPlace, [String])] = [
            (.firstHalf, ["in the first half", "the first half", "first half", "in der ersten halfte", "erste halfte", "ersten halfte", "en la primera mitad", "primera mitad", "dans la premiere moitie", "premiere moitie",
                          "nella prima meta", "prima meta", "na primeira metade", "primeira metade", "前半段", "前半部分", "前半"]),
            (.secondHalf, ["in the second half", "the second half", "second half", "in der zweiten halfte", "zweite halfte", "zweiten halfte", "en la segunda mitad", "segunda mitad", "dans la deuxieme moitie", "deuxieme moitie",
                           "seconde moitie", "nella seconda meta", "seconda meta", "na segunda metade", "segunda metade", "后半段", "后半部分", "后半"]),
            (.intro, ["in the intro", "the intro", "intro", "at the beginning", "in the beginning", "the beginning", "beginning", "at the start", "the start", "the opening", "im intro", "am anfang", "den anfang", "der anfang",
                      "al principio", "al comienzo", "el principio", "el comienzo", "la introduccion", "au debut", "le debut", "lintro", "l'intro", "all'inizio", "l'inizio", "no comeco", "o comeco", "no inicio", "o inicio", "a introducao",
                      "开头", "前奏", "开始部分"]),
            (.ending, ["at the end", "in the end", "the ending", "the end", "ending", "the outro", "outro", "am ende", "am schluss", "das ende", "den schluss", "der schluss", "al final", "el final", "a la fin", "la fin",
                       "alla fine", "la fine", "il finale", "no final", "o final", "no fim", "o fim", "结尾", "尾奏", "最后部分"]),
            (.middle, ["in the middle", "the middle", "in der mitte", "die mitte", "en el medio", "au milieu", "le milieu", "nel mezzo", "a meta", "no meio", "o meio", "中间"]),
            (.here, ["in this part", "this part", "this section", "this bit", "right here", "here", "in diesem teil", "diesen teil", "dieser teil", "hier", "en esta parte", "esta parte", "aqui", "dans cette partie", "cette partie",
                     "ici", "in questa parte", "questa parte", "qui", "nesta parte", "neste trecho", "este trecho", "这部分", "这一段", "这段", "这里"]),
        ]
    }
}

extension ChatChange {
    /// These can be done to a part of the song: they change its notes. The rest only works on all of it.
    var worksInAPart: Bool { [.volume, .mute, .rewrite].contains(action) }
    /// A place means nothing to these, so it doesn't stand in their way.
    var hasNoPlace: Bool { [.undo, .extend, .newTake, .rename].contains(action) }
}
