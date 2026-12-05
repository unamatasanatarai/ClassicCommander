import Foundation

/// Fuzzy filtering for lists like Options → Shortcuts. Matches come in tiers, best first:
///   exact     every word of the query is a whole word of the text ("copy", "F5" → "Copy (F5)");
///   substring every word is found inside the text ("cop", "fold");
///   fuzzy     letters in order ("nwfl" → "New folder"), by how close together they are and
///             whether they start words.
/// Within a tier, earlier matches rank higher. "copy f5": every space-separated word must match.
/// Case and accents are ignored.
public enum FuzzyMatch {
    /// How well a query matches: a better tier always wins, then the higher score.
    public struct Rank: Comparable {
        public enum Tier: Int, Comparable {
            case fuzzy, substring, exact
            public static func < (a: Tier, b: Tier) -> Bool { a.rawValue < b.rawValue }
        }
        public let tier: Tier
        public let score: Int
        public static func < (a: Rank, b: Rank) -> Bool { (a.tier, a.score) < (b.tier, b.score) }
    }

    /// A score (higher is better) when `query` matches `text`, or nil.
    public static func score(_ query: String, in text: String) -> Int? {
        rank(query, in: text)?.score
    }

    /// The tier and score when `query` matches `text`, or nil. An empty query matches exactly.
    public static func rank(_ query: String, in text: String) -> Rank? {
        let words = fold(query).split(separator: " ").map(String.init).filter { !$0.isEmpty }
        guard !words.isEmpty else { return Rank(tier: .exact, score: 0) }
        let haystack = fold(text)
        var total = 0
        var tier = Rank.Tier.exact
        for word in words {
            guard let (wordTier, s) = wordRank(word, in: haystack) else { return nil }
            total += s
            tier = min(tier, wordTier)
        }
        return Rank(tier: tier, score: total)
    }

    /// Letters that are not "base letter + accent" in Unicode, so folding leaves them alone.
    private static let extraFolds: [Character: String] = ["ł": "l", "đ": "d", "ø": "o", "æ": "ae", "œ": "oe", "ß": "ss", "ı": "i"]

    static func fold(_ s: String) -> String {
        let folded = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return String(folded.flatMap { extraFolds[$0].map(Array.init) ?? [$0] })
    }

    private static func wordRank(_ word: String, in text: String) -> (Rank.Tier, Int)? {
        if let exact = wholeWordScore(word, in: text) { return (.exact, exact) }
        if let score = substringScore(word, in: text) { return (.substring, score) }
        return subsequenceScore(word, in: text).map { (.fuzzy, $0) }
    }

    /// `word` standing alone: no letter or digit right before or after it.
    private static func wholeWordScore(_ word: String, in text: String) -> Int? {
        var from = text.startIndex
        while let range = text.range(of: word, range: from..<text.endIndex) {
            let before = range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)]
            let after = range.upperBound == text.endIndex ? nil : text[range.upperBound]
            if !isWordCharacter(before) && !isWordCharacter(after) {
                return 1000 - text.distance(from: text.startIndex, to: range.lowerBound)
            }
            from = text.index(after: range.lowerBound)
        }
        return nil
    }

    private static func isWordCharacter(_ c: Character?) -> Bool {
        c.map { $0.isLetter || $0.isNumber } ?? false
    }

    private static func substringScore(_ word: String, in text: String) -> Int? {
        guard let range = text.range(of: word) else { return nil }
        let position = text.distance(from: text.startIndex, to: range.lowerBound)
        let atWordStart = range.lowerBound == text.startIndex || !text[text.index(before: range.lowerBound)].isLetter
        return 1000 - position + (atWordStart ? 200 : 0)
    }

    private static func subsequenceScore(_ word: String, in text: String) -> Int? {
        // Letters in order: reward consecutive letters and letters that start words.
        let chars = Array(text)
        var score = 0, i = 0, lastHit = -2
        for q in word {
            guard let hit = nextMatchIndex(of: q, in: chars, from: i) else { return nil }
            score += hitScore(at: hit, lastHit: lastHit, in: chars)
            lastHit = hit
            i = hit + 1
        }
        return score
    }

    private static func nextMatchIndex(of target: Character, in chars: [Character], from start: Int) -> Int? {
        var i = start
        while i < chars.count && chars[i] != target { i += 1 }
        return i < chars.count ? i : nil
    }

    private static func hitScore(at index: Int, lastHit: Int, in chars: [Character]) -> Int {
        var score = 5
        if index == lastHit + 1 { score += 15 }
        if index == 0 || !chars[index - 1].isLetter { score += 25 }
        return score
    }

    /// The items whose text matches, best first; an empty query keeps everything in order.
    public static func filter<T>(_ items: [T], query: String, text: (T) -> String) -> [T] {
        ranked(items, query: query, text: text).map(\.item)
    }

    /// The items whose text matches with their rank, best first (ties keep the items' order);
    /// an empty query keeps everything in order.
    public static func ranked<T>(_ items: [T], query: String, text: (T) -> String) -> [(item: T, rank: Rank)] {
        typealias Ranked = (offset: Int, item: T, rank: Rank)
        var found: [Ranked] = []
        for (offset, item) in items.enumerated() {
            if let r = rank(query, in: text(item)) { found.append((offset, item, r)) }
        }
        found.sort { (a: Ranked, b: Ranked) -> Bool in a.rank != b.rank ? a.rank > b.rank : a.offset < b.offset }
        return found.map { (item: $0.item, rank: $0.rank) }
    }
}
