import Foundation

/// Remplace, après la transcription, les mots mal reconnus par ceux de la page Mots.
enum Corrector {
    static func apply(_ words: [String], to text: String) -> String {
        words.sorted { $0.count > $1.count }.reduce(text) { replace($1, in: $0) }
    }

    private struct Match {
        let range: Range<String.Index>
        let first: Int, last: Int
        let distance: Int
    }

    private static func replace(_ term: String, in text: String) -> String {
        let target = fold(term)
        guard !target.isEmpty else { return text }
        let targetKey = soundKey(target)
        let allowed = target.count >= 11 ? 2 : target.count >= 7 ? 1 : 0
        let tokens = wordRanges(in: text)
        let maxWindow = max(1, wordRanges(in: term).count) + 2

        var matches: [Match] = []
        for first in tokens.indices {
            for last in first..<min(first + maxWindow, tokens.count) {
                // Ne jamais traverser une ponctuation : « … tage. Mage … » reste intact.
                if last > first {
                    let gap = text[tokens[last - 1].upperBound..<tokens[last].lowerBound]
                    if !gap.allSatisfy({ " -'’\u{00A0}".contains($0) }) { break }
                }
                let range = tokens[first].lowerBound..<tokens[last].upperBound
                let candidate = fold(String(text[range]))
                if candidate == target {
                    matches.append(Match(range: range, first: first, last: last, distance: 0))
                } else if target.count >= 3, soundKey(candidate) == targetKey {
                    matches.append(Match(range: range, first: first, last: last, distance: 1))
                } else if allowed > 0, abs(candidate.count - target.count) <= allowed {
                    let d = distance(Array(candidate), Array(target))
                    if d <= allowed {
                        matches.append(Match(range: range, first: first, last: last, distance: d + 1))
                    }
                }
            }
        }

        // Les correspondances les plus proches d'abord, sans chevauchement.
        var used = Set<Int>()
        var kept: [Match] = []
        for match in matches.sorted(by: { ($0.distance, $0.first) < ($1.distance, $1.first) })
        where used.isDisjoint(with: match.first...match.last) {
            used.formUnion(match.first...match.last)
            kept.append(match)
        }
        var result = text
        for match in kept.sorted(by: { $0.first > $1.first }) {
            result.replaceSubrange(match.range, with: term)
        }
        return result
    }

    private static func wordRanges(in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var start: String.Index?
        for index in text.indices {
            if text[index].isLetter || text[index].isNumber {
                if start == nil { start = index }
            } else if let s = start {
                ranges.append(s..<index)
                start = nil
            }
        }
        if let s = start { ranges.append(s..<text.endIndex) }
        return ranges
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr"))
            .lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Deux écritures qui se prononcent pareil en français donnent la même clé.
    private static func soundKey(_ folded: String) -> String {
        let s = Array(folded)
        var out: [Character] = []
        var i = 0
        while i < s.count {
            let next: Character? = i + 1 < s.count ? s[i + 1] : nil
            let soft = next.map { "eiy".contains($0) } ?? false
            var sound: [Character] = [s[i]]
            switch s[i] {
            case "p" where next == "h": sound = ["f"]; i += 1
            case "c" where next == "h": sound = ["c", "h"]; i += 1
            case "q":
                sound = ["k"]
                if next == "u" { i += 1 }
            case "c": sound = soft ? ["s"] : ["k"]
            case "g" where soft: sound = ["j"]
            case "y": sound = ["i"]
            case "z": sound = ["s"]
            case "h": sound = []
            default: break
            }
            for c in sound where out.last != c { out.append(c) }
            i += 1
        }
        if out.count > 3, out.last == "e" { out.removeLast() }
        return String(out)
    }

    private static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for i in 0..<a.count {
            var previous = row[0]
            row[0] = i + 1
            for j in 0..<b.count {
                let cost = previous + (a[i] == b[j] ? 0 : 1)
                previous = row[j + 1]
                row[j + 1] = min(cost, row[j] + 1, row[j + 1] + 1)
            }
        }
        return row[b.count]
    }
}
