import Foundation

/// One suggestion for a run of 9-key digits: the word, the digits it came
/// from, its blended score, and the pinyin to show for it.
public struct T9Candidate: Equatable, Hashable {
    public let text: String
    public let digits: String
    public let weight: Int
    /// Space-separated toneless pinyin, e.g. `ni hao`. Empty when the
    /// dictionary line carried none.
    public let pinyin: String

    public init(text: String, digits: String, weight: Int, pinyin: String = "") {
        self.text = text
        self.digits = digits
        self.weight = weight
        self.pinyin = pinyin
    }
}

/// Which pinyin pairs the user cannot tell apart, for the 九宫格 engine.
///
/// A pair is two pinyin fragments that fold to different digit runs; a query
/// is answered for both spellings. Only pairs of two or more letters are
/// offered: on a keypad the difference between zh (94) and z (9) is two
/// digits, and a wrong guess costs one reading — while a single-letter pair
/// like n/l (6/5) matches at any position of any query, so 打 64 would also
/// offer 来 (54) and 老 (63), which are not what the user cannot tell apart.
/// The sound pairs that matter — 平翘舌 and 前后鼻音 — are all multi-letter.
public struct T9FuzzyPinyin: Equatable, Codable {

    /// The pairs, as pinyin fragment pairs: `["zh", "z"]` means zh and z are
    /// one sound to this user.
    public let pairs: [[String]]

    public init(pairs: [[String]]) {
        self.pairs = pairs
    }

    /// The standard southern-Chinese confusions: 平翘舌 and 前后鼻音.
    public static let standard = T9FuzzyPinyin(pairs: [
        ["zh", "z"], ["ch", "c"], ["sh", "s"],
        ["ang", "an"], ["eng", "en"], ["ing", "in"],
        ["iang", "ian"], ["uang", "uan"],
    ])

    public static let none = T9FuzzyPinyin(pairs: [])

    /// Nothing on.
    public var isEmpty: Bool { pairs.isEmpty }
}

/// The 九宫格 (T9) pinyin engine: turns a run of phone-keypad digits into
/// Chinese candidates.
///
/// Every word's pinyin is folded to digits (abc → 2 … wxyz → 9, so 你好
/// ni hao → 64426) and kept in a dictionary read from `t9_dictionary.txt`,
/// which `tools/build_t9_dictionary.py` builds from 雾凇拼音 (rime-ice) and
/// SUBTLEX-CH. A query matches whole words whose digits it covers and words
/// whose digits start with it.
///
/// ## Ranking
///
/// Scores in the dictionary are blended corpus frequencies on a 0…100000
/// scale, so they can be compared across sources and shifted additively —
/// which is what makes a whole-word match beat a longer word that merely
/// starts the same way (`exactMatchBonus`), and what keeps a long word from
/// crowding out the short ones the user is still typing (`lengthPenalty`).
///
/// ## Cost
///
/// A short query covers a huge prefix range — `9` matches 435k dictionary
/// keys. Instead of sorting every entry in it, each key contributes only its
/// own top `perKeyLimit` entries (the keys are sorted by score when loaded)
/// and the best are taken from that.
public final class T9Engine {

    /// The phone keypad: which digit each pinyin letter sits on.
    public static let digitOfLetter: [Character: Character] = {
        var map: [Character: Character] = [:]
        for (letters, digit) in [("abc", "2"), ("def", "3"), ("ghi", "4"), ("jkl", "5"),
                                 ("mno", "6"), ("pqrs", "7"), ("tuv", "8"), ("wxyz", "9")] {
            for ch in letters { map[ch] = Character(digit) }
        }
        return map
    }()

    /// The digits of a pinyin string, or nil if it has anything but a-z.
    public static func digits(forPinyin pinyin: String) -> String? {
        var out = ""
        for ch in pinyin.lowercased() {
            guard let d = digitOfLetter[ch] else { return nil }
            out.append(d)
        }
        return out.isEmpty ? nil : out
    }

    /// Added to a whole-word match, so typing ni (64) offers 你 before the
    /// words that merely start with ni. Additive: the scores are on one scale,
    /// so it means the same for every word — which a multiplier on weights
    /// spanning orders of magnitude did not.
    ///
    /// It lifts a whole-word match over the longer words around it; it does not
    /// force it to the top. `9246` is 在哦 (zai o) as a whole word and 在你 as a
    /// longer one, and 在你 is what somebody typing 9246 wants.
    public static let exactMatchBonus = 20_000

    /// A candidate whose digits run `extra` past what was typed has its score
    /// divided by `1 + lengthPenalty × extra`: the further ahead of the typing
    /// a word is, the less likely it is the one wanted yet. At 0.1 a word two
    /// digits longer scores 0.83× — enough to let the words being typed win,
    /// not enough to bury the longer ones.
    public static let lengthPenalty = 0.1

    /// How many entries of one dictionary key may reach the ranking. A key
    /// holds every word sharing those digits; the top few carry its weight.
    public static let perKeyLimit = 8

    /// How many keys' entries are read for one query. Every key in the prefix
    /// range is measured, but only this many — the best ones — are opened.
    /// Bounds the work for a one-digit query, whose range holds 190k keys.
    public static let keyExpansionLimit = 32

    private let keys: [String]
    /// The best score in `keys[i]`, so a key's ceiling is known without
    /// opening it. Parallel to `keys`.
    private let keyCeilings: [Int]
    private let byDigits: [String: [(text: String, weight: Int, pinyin: String)]]
    /// Maximal dictionary key length, for the sentence segmenter's reach.
    private let maxKeyLength: Int

    /// Loads a dictionary written as `digits<TAB>word<TAB>weight[<TAB>pinyin]`.
    public init(dictionary text: String) {
        var map: [String: [(text: String, weight: Int, pinyin: String)]] = [:]
        var longest = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard parts.count >= 3, let weight = Int(parts[2]) else { continue }
            let key = String(parts[0])
            let pinyin = parts.count >= 4 ? String(parts[3]) : ""
            map[key, default: []].append((text: String(parts[1]), weight: weight, pinyin: pinyin))
            if key.count > longest { longest = key.count }
        }
        for key in map.keys {
            map[key]?.sort { $0.weight != $1.weight ? $0.weight > $1.weight : $0.text < $1.text }
        }
        byDigits = map
        keys = map.keys.sorted()
        keyCeilings = keys.map { map[$0]?.first?.weight ?? 0 }
        maxKeyLength = longest
    }

    /// The dictionary shipped in the package's resources. Loaded once, on the
    /// first key the 九宫格 layout asks it about.
    public static let shared: T9Engine = {
        if let url = Bundle.module.url(forResource: "t9_dictionary", withExtension: "txt"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            return T9Engine(dictionary: text)
        }
        return T9Engine(dictionary: "")
    }()

    public var isEmpty: Bool { keys.isEmpty }
    public var entryCount: Int { byDigits.values.reduce(0) { $0 + $1.count } }

    /// Whether `digits` is a whole word in the dictionary.
    public func hasWholeWord(_ digits: String) -> Bool { byDigits[digits] != nil }

    /// The pinyin of the best whole-word match for `digits`, or nil.
    public func pinyin(forDigits digits: String) -> String? {
        byDigits[digits]?.first?.pinyin
    }

    /// Index of the first key that is not before `digits` — the start of its
    /// prefix range.
    private func lowerBound(_ digits: String) -> Int {
        var lo = 0, hi = keys.count
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if keys[mid] < digits { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    /// The score an entry gets for a query of `typed` digits.
    private static func score(_ weight: Int, keyLength: Int, typed: Int) -> Int {
        let extra = keyLength - typed
        let scaled = extra <= 0
            ? Double(weight)
            : Double(weight) / (1.0 + lengthPenalty * Double(extra))
        return Int(scaled) + (extra == 0 ? exactMatchBonus : 0)
    }

    /// Candidates for a run of digits, best first, each word once.
    ///
    /// - Parameters:
    ///   - fuzzy: sound pairs the user does not distinguish; a query is
    ///     answered for each spelling it could stand for.
    ///   - boost: extra score for words the user has picked before
    ///     (`T9UserLexicon`); keyed by word.
    public func candidates(for digits: String,
                           limit: Int = 12,
                           fuzzy: T9FuzzyPinyin = .none,
                           boost: [String: Int] = [:]) -> [T9Candidate] {
        guard !digits.isEmpty, digits.allSatisfy({ $0 >= "2" && $0 <= "9" }) else { return [] }
        let queries = Self.spellings(of: digits, fuzzy: fuzzy)
        // A fuzzy variant is a guess: it never outranks a real reading.
        var found: [T9Candidate] = []
        for (index, query) in queries.enumerated() {
            let penalty = index == 0 ? 0 : Self.fuzzyPenalty
            found.append(contentsOf: ranked(query, limit: limit, penalty: penalty, boost: boost))
        }
        return Self.dedupe(found, limit: limit)
    }

    /// A fuzzy reading scores this much less than the literal one.
    static let fuzzyPenalty = 1500

    /// The best entries of the keys under the prefix `digits`.
    ///
    /// Two passes, because a short prefix covers a huge range — `9` matches
    /// 190k keys — and opening all of them to rank their words is what made
    /// every keystroke slow. The first pass only reads each key's ceiling (kept
    /// alongside the sorted keys, so it costs one array lookup per key) and
    /// keeps the best few; the second opens those and nothing else.
    private func ranked(_ digits: String, limit: Int, penalty: Int, boost: [String: Int]) -> [T9Candidate] {
        var i = lowerBound(digits)
        guard i < keys.count, keys[i].hasPrefix(digits) else { return [] }
        let typed = digits.count
        let width = Self.keyExpansionLimit

        // The best keys seen so far, worst first, so the worst is the one to
        // replace. Most keys never reach it: their ceiling is below the worst.
        var best: [(score: Int, key: String)] = []
        var floor = Int.min
        while i < keys.count, keys[i].hasPrefix(digits) {
            let key = keys[i]
            let ceiling = Self.score(keyCeilings[i], keyLength: key.count, typed: typed)
            if best.count < width {
                best.append((ceiling, key))
                if best.count == width { best.sort { $0.score < $1.score }; floor = best[0].score }
            } else if ceiling > floor {
                best[0] = (ceiling, key)
                best.sort { $0.score < $1.score }
                floor = best[0].score
            }
            i += 1
        }
        guard !best.isEmpty else { return [] }

        var found: [T9Candidate] = []
        for (_, key) in best {
            let keyLength = key.count
            for entry in (byDigits[key] ?? []).prefix(Self.perKeyLimit) {
                found.append(T9Candidate(
                    text: entry.text, digits: key,
                    weight: Self.score(entry.weight, keyLength: keyLength, typed: typed)
                        - penalty + (boost[entry.text] ?? 0),
                    pinyin: entry.pinyin))
            }
        }
        found.sort {
            if $0.weight != $1.weight { return $0.weight > $1.weight }
            if $0.digits.count != $1.digits.count { return $0.digits.count < $1.digits.count }
            return $0.text < $1.text
        }
        return Array(found.prefix(limit))
    }

    private static func dedupe(_ candidates: [T9Candidate], limit: Int) -> [T9Candidate] {
        var out: [T9Candidate] = []
        var seen = Set<String>()
        for candidate in candidates where seen.insert(candidate.text).inserted {
            out.append(candidate)
            if out.count >= limit { break }
        }
        return out
    }

    // MARK: - Fuzzy spellings

    /// Every digit string `digits` could stand for under `fuzzy`, the literal
    /// one first. Bounded: at most `maxSpellings` variants are produced.
    static let maxSpellings = 12

    /// The digit strings a query may mean.
    static func spellings(of digits: String, fuzzy: T9FuzzyPinyin) -> [String] {
        guard !fuzzy.isEmpty else { return [digits] }
        // The fragment pairs, folded to digits once: ["zh","z"] → ["94","9"].
        let pairs: [(String, String)] = fuzzy.pairs.flatMap { pair -> [(String, String)] in
            let folded = pair.compactMap { T9Engine.digits(forPinyin: $0) }
            guard folded.count == pair.count else { return [] }
            return folded.count == 2 ? [(folded[0], folded[1])] : []
        }
        guard !pairs.isEmpty else { return [digits] }

        var results: [String] = [digits]
        let chars = Array(digits)
        for (long, short) in pairs {
            for (from, to) in [(long, short), (short, long)] {
                let needle = Array(from)
                guard needle.count <= chars.count else { continue }
                var start = 0
                while start + needle.count <= chars.count {
                    if Array(chars[start..<(start + needle.count)]) == needle {
                        var variant = chars
                        variant.replaceSubrange(start..<(start + needle.count), with: Array(to))
                        let text = String(variant)
                        if !results.contains(text) { results.append(text) }
                        if results.count >= maxSpellings { return results }
                        start += needle.count
                    } else {
                        start += 1
                    }
                }
            }
        }
        return results
    }

    // MARK: - Sentence segmentation

    /// One way to read a run of digits as a sequence of whole words.
    public struct Sentence: Equatable {
        public let text: String
        public let pinyin: String
        public let words: [T9Candidate]
        /// False when the last word only starts with the tail of the digits —
        /// the user is still typing it.
        public let isComplete: Bool

        public init(text: String, pinyin: String, words: [T9Candidate], isComplete: Bool) {
            self.text = text
            self.pinyin = pinyin
            self.words = words
            self.isComplete = isComplete
        }
    }

    /// How many words a sentence may be cut into.
    public static let maxSentenceWords = 8

    /// The best readings of `digits` as a run of whole words — 整句连打.
    ///
    /// Every word must be a whole dictionary word, except the last one, which
    /// may merely start with what is left (the word still being typed). Among
    /// all the ways to cut the digits, the one whose words score most wins.
    public func sentences(for digits: String,
                          limit: Int = 3,
                          boost: [String: Int] = [:]) -> [Sentence] {
        guard !digits.isEmpty, digits.allSatisfy({ $0 >= "2" && $0 <= "9" }) else { return [] }
        let chars = Array(digits)
        let n = chars.count
        guard n > 1 else { return [] }

        // best[i] = the best reading of the first i digits as whole words;
        // step[i] = the word that ended it and where it started. A word used
        // inside a sentence scores its own dictionary weight, so the cut with
        // the heaviest words wins — and longer words naturally win, as one
        // long word outweighs the two short ones that could replace it.
        var best = [Int](repeating: Int.min, count: n + 1)
        var step = [(start: Int, word: T9Candidate)?](repeating: nil, count: n + 1)
        best[0] = 0

        for start in 0..<n where best[start] != Int.min {
            let reach = min(maxKeyLength, n - start)
            guard reach >= 1 else { continue }
            for length in 1...reach {
                let key = String(chars[start..<(start + length)])
                guard let entry = byDigits[key]?.first else { continue }
                let end = start + length
                let score = best[start] + entry.weight + (boost[entry.text] ?? 0)
                if score > best[end] {
                    best[end] = score
                    step[end] = (start, T9Candidate(text: entry.text, digits: key,
                                                    weight: entry.weight, pinyin: entry.pinyin))
                }
            }
        }

        // The tail may still be being typed: from any position that is
        // reachable by whole words, the rest may be one word's prefix.
        var tailStart = -1
        for start in 0..<n where best[start] != Int.min {
            let rest = String(chars[start..<n])
            guard let key = firstKey(withPrefix: rest),
                  let entry = byDigits[key]?.first else { continue }
            let score = best[start] + Self.score(entry.weight, keyLength: key.count, typed: rest.count)
                + (boost[entry.text] ?? 0)
            if score > best[n] || tailStart < 0 {
                best[n] = score
                step[n] = (start, T9Candidate(text: entry.text, digits: key,
                                              weight: entry.weight, pinyin: entry.pinyin))
                tailStart = start
            }
        }

        guard best[n] != Int.min else { return [] }
        var words: [T9Candidate] = []
        var at = n
        while at > 0, let s = step[at] {
            words.append(s.word)
            at = s.start
        }
        guard at == 0 else { return [] }
        words.reverse()
        // The last word is whole when the digits end exactly at its key.
        let complete = words.last.map { $0.digits.count == n - (words.count > 1
            ? words.dropLast().reduce(0) { $0 + $1.digits.count } : 0) } ?? false
        return [Sentence(text: words.map(\.text).joined(),
                         pinyin: words.map(\.pinyin).joined(separator: " "),
                         words: words,
                         isComplete: complete)]
    }

    private func firstKey(withPrefix prefix: String) -> String? {
        let i = lowerBound(prefix)
        guard i < keys.count, keys[i].hasPrefix(prefix) else { return nil }
        return keys[i]
    }
}
