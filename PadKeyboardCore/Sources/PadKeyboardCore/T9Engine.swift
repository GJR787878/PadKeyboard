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
    /// Every spelling for each single-syllable digit code, learned from the
    /// one-character entries while loading, heaviest first. `68` carries
    /// `mu`, `nu`, `nv`, `ou` — the readings the 九宫格's left column offers
    /// while composing. `syllableSpelling` keeps just the first of these for
    /// the candidate strip's caption.
    private let syllableSpellings: [String: [(pinyin: String, weight: Int)]]
    /// The most common spelling for each single-syllable digit code, learned
    /// from the one-character entries while loading. It turns any run of
    /// digits — even one that is not a dictionary word — into a readable
    /// pinyin string for the candidate strip's caption.
    private let syllableSpelling: [String: (pinyin: String, weight: Int)]
    /// Longest single-syllable code in `syllableSpelling`.
    private let maxSyllableLength: Int
    /// Maximal dictionary key length, for the sentence segmenter's reach.
    private let maxKeyLength: Int

    /// Loads a dictionary written as `digits<TAB>word<TAB>weight[<TAB>pinyin]`.
    public init(dictionary text: String) {
        var map: [String: [(text: String, weight: Int, pinyin: String)]] = [:]
        var syllables: [String: [String: Int]] = [:]
        var longest = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard parts.count >= 3, let weight = Int(parts[2]) else { continue }
            let key = String(parts[0])
            let word = String(parts[1])
            let pinyin = parts.count >= 4 ? String(parts[3]) : ""
            map[key, default: []].append((text: word, weight: weight, pinyin: pinyin))
            if key.count > longest { longest = key.count }
            if word.count == 1, !pinyin.isEmpty, !pinyin.contains(" "),
               pinyin.allSatisfy({ $0 >= "a" && $0 <= "z" }),
               let digitCode = Self.digits(forPinyin: pinyin) {
                let previous = syllables[digitCode]?[pinyin] ?? Int.min
                if weight > previous {
                    syllables[digitCode, default: [:]][pinyin] = weight
                }
            }
        }
        for key in map.keys {
            map[key]?.sort { $0.weight != $1.weight ? $0.weight > $1.weight : $0.text < $1.text }
        }
        var spellings: [String: [(pinyin: String, weight: Int)]] = [:]
        var top: [String: (pinyin: String, weight: Int)] = [:]
        for (code, options) in syllables {
            let ranked = options.map { (pinyin: $0.key, weight: $0.value) }.sorted {
                $0.weight != $1.weight ? $0.weight > $1.weight : $0.pinyin < $1.pinyin
            }
            spellings[code] = ranked
            if let first = ranked.first { top[code] = first }
        }
        byDigits = map
        keys = map.keys.sorted()
        keyCeilings = keys.map { map[$0]?.first?.weight ?? 0 }
        syllableSpellings = spellings
        syllableSpelling = top
        maxSyllableLength = syllableSpelling.keys.map(\.count).max() ?? 0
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

    /// The pinyin of the best whole-word match for `digits`, or — when the
    /// digits are not a dictionary word — the best reading cut out of the
    /// syllable table. Always non-nil for a non-empty run of 2…9 digits, so
    /// the candidate strip can show what is being typed even for a typo.
    ///
    /// `breaks` are the digit offsets where the user pressed 分词 (the
    /// apostrophe-like divider of 九宫格 pinyin): each one forces a syllable
    /// boundary there, so `94'26` reads `xi'an` rather than `xian`. A break at
    /// the end of the run is kept as a trailing divider, because it still
    /// constrains where the next syllable may begin.
    public func pinyin(forDigits digits: String, breaks: [Int] = []) -> String? {
        guard !digits.isEmpty, digits.allSatisfy({ $0 >= "2" && $0 <= "9" }) else { return nil }
        let cuts = Set(breaks.filter { $0 > 0 && $0 <= digits.count }).sorted()
        guard !cuts.isEmpty else { return pinyinUnbroken(forDigits: digits) }
        let chars = Array(digits)
        var parts: [String] = []
        var start = 0
        for cut in cuts where cut < digits.count {
            let chunk = String(chars[start..<cut])
            if !chunk.isEmpty { parts.append(pinyinUnbroken(forDigits: chunk) ?? chunk) }
            start = cut
        }
        if start < digits.count {
            let chunk = String(chars[start...])
            parts.append(pinyinUnbroken(forDigits: chunk) ?? chunk)
        }
        var text = parts.joined(separator: "'")
        if cuts.last == digits.count { text += "'" }
        return text
    }

    /// Every distinct pinyin reading of `digits` as a combination of real
    /// syllables, best segmentation first and alphabetical within one shape.
    /// `68` reads `mu`, `nu`, `nv`, `ou`; `9426` reads `xian` or `xi'an`.
    /// A divider from 分词 forces a syllable boundary at that digit offset.
    /// Display strings separate syllables with `'`, ready for the left column;
    /// a run that cannot be cut into syllables falls back to the old reading.
    public func pinyinReadings(forDigits digits: String, breaks: [Int] = [],
                               limit: Int = 24) -> [String] {
        guard !digits.isEmpty,
              digits.allSatisfy({ $0 >= "2" && $0 <= "9" }),
              limit > 0 else { return [] }
        let cuts = Set(breaks.filter { $0 > 0 && $0 <= digits.count }).sorted()
        let chars = Array(digits)
        var chunks: [String] = []
        var start = 0
        for cut in cuts where cut < digits.count {
            if cut > start { chunks.append(String(chars[start..<cut])) }
            start = cut
        }
        if start < chars.count { chunks.append(String(chars[start...])) }
        guard !chunks.isEmpty else {
            return [pinyin(forDigits: digits, breaks: breaks) ?? digits]
        }

        var combined = [""]
        for chunk in chunks {
            let pieces = chunkReadings(chunk, limit: limit)
            var next: [String] = []
            for prefix in combined {
                for piece in pieces {
                    next.append(prefix.isEmpty ? piece : prefix + "'" + piece)
                }
            }
            if next.count > limit * 4 {
                next = Array(next.prefix(limit * 4))
            }
            combined = next
        }
        guard !combined.isEmpty else {
            let fallback = pinyin(forDigits: digits, breaks: breaks) ?? digits
            return [fallback.replacingOccurrences(of: " ", with: "'")]
        }
        var seen = Set<String>()
        var out: [String] = []
        for reading in combined where seen.insert(reading).inserted {
            out.append(reading)
            if out.count >= limit { break }
        }
        return out
    }

    /// All full syllable segmentations of `digits` as token lists, best first:
    /// `9426` yields `[["xian"], ["xi", "an"]]`. Empty when the digits cannot
    /// be cut entirely into real syllables, so the caller can tell "no reading"
    /// apart from the raw-letter fallback of `pinyinReadings` (`999` → `www`).
    func readingPaths(forDigits digits: String, breaks: [Int] = [],
                      limit: Int = 24) -> [[String]] {
        guard !digits.isEmpty, digits.allSatisfy({ $0 >= "2" && $0 <= "9" }),
              limit > 0 else { return [] }
        var paths: [[String]] = []
        for reading in pinyinReadings(forDigits: digits, breaks: breaks, limit: limit) {
            let tokens = reading.split(separator: "'").map(String.init)
            guard tokens.allSatisfy({ isRealSyllable($0) }) else { continue }
            paths.append(tokens)
            if paths.count >= limit { break }
        }
        return paths
    }

    /// The readings to offer for the next syllable in the 九宫格's left column,
    /// given the syllables already pinned, most common first. Empty when every
    /// syllable is pinned or the digits have no real reading.
    func readingOptions(forDigits digits: String, breaks: [Int] = [],
                        pinned: [String] = [], limit: Int = 24) -> [String] {
        var options: [String] = []
        var seen = Set<String>()
        for path in readingPaths(forDigits: digits, breaks: breaks, limit: limit)
        where path.count > pinned.count {
            guard Array(path.prefix(pinned.count)) == pinned else { continue }
            let next = path[pinned.count]
            if seen.insert(next).inserted { options.append(next) }
        }
        return options.sorted { syllableWeight($0) > syllableWeight($1) }
    }

    /// Whether `pinyin` is a real syllable spelling in the single-character
    /// table (not a raw-letter fallback like `www`).
    private func isRealSyllable(_ pinyin: String) -> Bool {
        guard let code = Self.digits(forPinyin: pinyin) else { return false }
        return syllableSpellings[code]?.contains(where: { $0.pinyin == pinyin }) ?? false
    }

    /// The dictionary weight of a syllable spelling, for ordering the column.
    private func syllableWeight(_ pinyin: String) -> Int {
        guard let code = Self.digits(forPinyin: pinyin) else { return 0 }
        return syllableSpellings[code]?.first(where: { $0.pinyin == pinyin })?.weight ?? 0
    }

    /// Readings of one uninterrupted run of digits (between two 分词 dividers).
    private func chunkReadings(_ digits: String, limit: Int) -> [String] {
        let chars = Array(digits)
        let n = chars.count
        guard n > 0 else { return [""] }
        let cap = max(limit * 4, 64)
        var best = [[(text: String, score: Int, segmentation: Int)]](repeating: [], count: n + 1)
        best[0] = [("", 0, 0)]
        for start in 0..<n {
            guard !best[start].isEmpty else { continue }
            best[start] = pruneReadings(best[start], cap: cap)
            let reach = min(maxSyllableLength, n - start)
            guard reach >= 1 else { continue }
            for length in 1...reach {
                let key = String(chars[start..<(start + length)])
                guard let options = syllableSpellings[key], !options.isEmpty else { continue }
                let bonus = length * length * 1_000_000
                let end = start + length
                for prefix in best[start] {
                    for option in options {
                        let text = prefix.text.isEmpty
                            ? option.pinyin
                            : prefix.text + " " + option.pinyin
                        best[end].append((text: text,
                                          score: prefix.score + bonus + option.weight,
                                          segmentation: prefix.segmentation + bonus))
                    }
                }
            }
        }
        if best[n].isEmpty {
            let fallback = pinyinUnbroken(forDigits: digits) ?? digits
            return [fallback.replacingOccurrences(of: " ", with: "'")]
        }
        let ordered = pruneReadings(best[n], cap: cap).sorted {
            if $0.segmentation != $1.segmentation { return $0.segmentation > $1.segmentation }
            return $0.text < $1.text
        }
        var seen = Set<String>()
        var out: [String] = []
        for candidate in ordered {
            let display = candidate.text.replacingOccurrences(of: " ", with: "'")
            if seen.insert(display).inserted {
                out.append(display)
                if out.count >= limit { break }
            }
        }
        return out
    }

    private func pruneReadings(_ candidates: [(text: String, score: Int, segmentation: Int)],
                               cap: Int) -> [(text: String, score: Int, segmentation: Int)] {
        let ordered = candidates.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            if $0.segmentation != $1.segmentation { return $0.segmentation > $1.segmentation }
            return $0.text < $1.text
        }
        var seen = Set<String>()
        var out: [(text: String, score: Int, segmentation: Int)] = []
        for candidate in ordered where seen.insert(candidate.text).inserted {
            out.append(candidate)
            if out.count >= cap { break }
        }
        return out
    }

    private static func readingTokens(_ text: String) -> [String] {
        text.lowercased()
            .split(whereSeparator: { $0 == " " || $0 == "'" })
            .map(String.init)
    }

    private static func pinyinTokens(_ pinyin: String) -> [String] {
        pinyin.lowercased()
            .split(whereSeparator: { $0 == " " || $0 == "'" })
            .map(String.init)
    }

    private func pinyinUnbroken(forDigits digits: String) -> String? {
        if let whole = byDigits[digits]?.first?.pinyin, !whole.isEmpty { return whole }
        let chars = Array(digits)
        let n = chars.count
        var best = [Int](repeating: Int.min, count: n + 1)
        var step = [(length: Int, text: String, isSyllable: Bool)?](repeating: nil, count: n + 1)
        best[0] = 0
        for start in 0..<n where best[start] != Int.min {
            // Anything that cannot be read as a syllable still gets a letter,
            // so no run of digits is ever left without a pinyin line.
            let rawScore = best[start] + 1
            if rawScore > best[start + 1] {
                best[start + 1] = rawScore
                step[start + 1] = (1, String(Self.rawLetter(for: chars[start])), false)
            }
            let reach = min(maxSyllableLength, n - start)
            guard reach >= 1 else { continue }
            for length in 1...reach {
                let key = String(chars[start..<(start + length)])
                guard let syllable = syllableSpelling[key] else { continue }
                // Longer syllables win over several short ones (hao over ha+o);
                // weight breaks ties between spellings sharing the same digit code.
                let score = best[start] + length * length * 1_000_000 + syllable.weight
                let end = start + length
                if score > best[end] {
                    best[end] = score
                    step[end] = (length, syllable.pinyin, true)
                }
            }
        }
        guard best[n] != Int.min else { return nil }
        var pieces: [(text: String, isSyllable: Bool)] = []
        var at = n
        while at > 0, let s = step[at] {
            pieces.append((s.text, s.isSyllable))
            at -= s.length
        }
        pieces.reverse()
        if pieces.allSatisfy({ !$0.isSyllable }) { return pieces.map(\.text).joined() }
        return pieces.map(\.text).joined(separator: " ")
    }

    private static func rawLetter(for digit: Character) -> Character {
        switch digit {
        case "2": return "a"
        case "3": return "d"
        case "4": return "g"
        case "5": return "j"
        case "6": return "m"
        case "7": return "p"
        case "8": return "t"
        default: return "w"
        }
    }

    /// Candidates for a run of 26-key pinyin letters. The digits of the
    /// letters narrow the dictionary to the same keypad range the 九宫格 uses,
    /// then each entry's pinyin is checked against the letters actually typed
    /// — exact spelling first, then longer words that start with it.
    public func candidates(forPinyin letters: String, limit: Int = 24,
                           boost: [String: Int] = [:]) -> [T9Candidate] {
        let typed = letters.lowercased()
        guard !typed.isEmpty, typed.allSatisfy({ $0 >= "a" && $0 <= "z" }),
              let digits = Self.digits(forPinyin: typed) else { return [] }
        let broad = ranked(digits, limit: max(limit * 8, 256), penalty: 0, boost: boost,
                           keyExpansion: 128, perKeyEntries: 24)
        var exact: [T9Candidate] = []
        var prefix: [T9Candidate] = []
        for candidate in broad {
            let spelling = candidate.pinyin.replacingOccurrences(of: " ", with: "").lowercased()
            guard !spelling.isEmpty else { continue }
            if spelling == typed { exact.append(candidate) }
            else if spelling.hasPrefix(typed) { prefix.append(candidate) }
        }
        return Self.dedupe(exact + prefix, limit: limit)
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
    /// - Parameters:
    ///   - breaks: digit offsets where the user pressed 分词. Every break must
    ///     fall on a syllable boundary of the candidate's pinyin; a candidate
    ///     whose reading ignores the break is left out. Empty means automatic
    ///     segmentation, as before.
    public func candidates(for digits: String,
                           limit: Int = 12,
                           fuzzy: T9FuzzyPinyin = .none,
                           boost: [String: Int] = [:],
                           breaks: [Int] = [],
                           reading: String? = nil) -> [T9Candidate] {
        guard !digits.isEmpty, digits.allSatisfy({ $0 >= "2" && $0 <= "9" }) else { return [] }
        // A reading picked in the left column is exact: only words whose own
        // pinyin syllables match it are offered. Fuzzy spellings are ignored
        // here because the column lists real readings of the typed digits.
        if let reading = reading {
            let wanted = Self.readingTokens(reading)
            guard !wanted.isEmpty else { return [] }
            let found = rankedReading(digits, limit: limit, boost: boost, wanted: wanted)
            return Self.dedupe(found, limit: limit)
        }
        let wantedBreaks = Set(breaks.filter { $0 > 0 && $0 <= digits.count }).sorted()
        let queries = Self.spellings(of: digits, fuzzy: fuzzy)
        // A fuzzy variant is a guess: it never outranks a real reading.
        var found: [T9Candidate] = []
        for (index, query) in queries.enumerated() {
            // Fuzzy spellings can change the digit count (zh → z); a break
            // position only means something on a query of the typed length.
            if !wantedBreaks.isEmpty, query.count != digits.count { continue }
            let penalty = index == 0 ? 0 : Self.fuzzyPenalty
            found.append(contentsOf: ranked(query, limit: limit, penalty: penalty, boost: boost,
                                            breaks: wantedBreaks))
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
    private func ranked(_ digits: String, limit: Int, penalty: Int, boost: [String: Int],
                        keyExpansion: Int = T9Engine.keyExpansionLimit,
                        perKeyEntries: Int = T9Engine.perKeyLimit,
                        breaks: [Int] = []) -> [T9Candidate] {
        var i = lowerBound(digits)
        guard i < keys.count, keys[i].hasPrefix(digits) else { return [] }
        let typed = digits.count
        let width = breaks.isEmpty ? keyExpansion : max(keyExpansion, 128)
        let entriesPerKey = breaks.isEmpty ? perKeyEntries : max(perKeyEntries, 96)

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
            for entry in (byDigits[key] ?? []).prefix(entriesPerKey) {
                if !breaks.isEmpty, !Self.matchesBreaks(entry.pinyin, breaks: breaks) { continue }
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

    /// Candidates whose pinyin syllables start with a reading chosen in the
    /// 九宫格 left column. The chosen reading may be a full segmentation of
    /// the typed digits or only a prefix of it (a few syllables pinned so
    /// far), so the match is a syllable-prefix match either way. Unlike
    /// `ranked`, this walks the whole prefix range because the best-scoring
    /// words of a key may be homophones of another reading (`68` carries 女,
    /// 木 and 欧 in one key).
    private func rankedReading(_ digits: String, limit: Int, boost: [String: Int],
                               wanted: [String]) -> [T9Candidate] {
        let typed = digits.count
        var i = lowerBound(digits)
        guard i < keys.count, keys[i].hasPrefix(digits) else { return [] }
        var found: [T9Candidate] = []
        while i < keys.count, keys[i].hasPrefix(digits) {
            let key = keys[i]
            i += 1
            for entry in (byDigits[key] ?? []) {
                let tokens = Self.pinyinTokens(entry.pinyin)
                guard !tokens.isEmpty else { continue }
                let matches = tokens.count >= wanted.count
                    && Array(tokens.prefix(wanted.count)) == wanted
                guard matches else { continue }
                found.append(T9Candidate(
                    text: entry.text, digits: key,
                    weight: Self.score(entry.weight, keyLength: key.count, typed: typed)
                        + (boost[entry.text] ?? 0),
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

    /// Whether every break lands on a syllable boundary of `pinyin`.
    /// The dictionary writes syllables space-separated (`xi an`), so the
    /// cumulative letter counts are exactly the allowed divider positions.
    private static func matchesBreaks(_ pinyin: String, breaks: [Int]) -> Bool {
        let syllables = pinyin.lowercased().split(whereSeparator: { $0 == " " || $0 == "\t" })
        guard !syllables.isEmpty else { return false }
        var boundaries = Set<Int>()
        var total = 0
        for syllable in syllables {
            total += syllable.count
            boundaries.insert(total)
        }
        return breaks.allSatisfy { boundaries.contains($0) }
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

    /// The same sentence reading, but only when its pinyin matches the
    /// letters typed on the 26-key layout (exact, or the last word is still
    /// being typed). Digits alone cannot tell 你好 from 米好; the letters can.
    public func sentences(forPinyin letters: String, limit: Int = 3,
                          boost: [String: Int] = [:]) -> [Sentence] {
        let typed = letters.lowercased()
        guard !typed.isEmpty, typed.allSatisfy({ $0 >= "a" && $0 <= "z" }),
              let digits = Self.digits(forPinyin: typed) else { return [] }
        return sentences(for: digits, limit: limit, boost: boost).filter { sentence in
            let spelling = sentence.pinyin.replacingOccurrences(of: " ", with: "").lowercased()
            return spelling == typed || spelling.hasPrefix(typed)
        }
    }

    private func firstKey(withPrefix prefix: String) -> String? {
        let i = lowerBound(prefix)
        guard i < keys.count, keys[i].hasPrefix(prefix) else { return nil }
        return keys[i]
    }
}
