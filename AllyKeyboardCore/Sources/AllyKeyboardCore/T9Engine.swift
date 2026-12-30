import Foundation

/// One suggestion for a run of 9-key digits: the word, the digits it came
/// from, and its score (the word frequency, boosted when the digits cover
/// the whole word exactly).
public struct T9Candidate: Equatable, Hashable {
    public let text: String
    public let digits: String
    public let weight: Int

    public init(text: String, digits: String, weight: Int) {
        self.text = text
        self.digits = digits
        self.weight = weight
    }
}

/// The 九宫格 (T9) pinyin engine: turns a run of phone-keypad digits into
/// Chinese candidates.
///
/// Every word's pinyin is folded to digits (abc → 2 … wxyz → 9, so 你好
/// ni hao → 64426) and kept in a dictionary read from `t9_dictionary.txt`,
/// which `tools/build_t9_dictionary.py` builds from the 雾凇拼音 (rime-ice)
/// word list: its 8105 character table and frequency-weighted base lexicon.
/// A query matches whole words whose digits it covers, and words whose
/// digits start with it, ranked by frequency.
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

    /// Digits seen as a whole word score this much more than a mere prefix,
    /// so typing ni (64) offers 你 before 年 (nian), which also starts 64.
    public static let exactMatchBoost = 4

    private let keys: [String]
    private let byDigits: [String: [(text: String, weight: Int)]]

    /// Loads a dictionary written as `digits<TAB>word<TAB>weight` lines.
    public init(dictionary text: String) {
        var map: [String: [(text: String, weight: Int)]] = [:]
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let parts = line.split(separator: "\t")
            guard parts.count >= 3, let weight = Int(parts[2]) else { continue }
            map[String(parts[0]), default: []].append((text: String(parts[1]), weight: weight))
        }
        for key in Array(map.keys) {
            map[key]?.sort { $0.weight != $1.weight ? $0.weight > $1.weight : $0.text < $1.text }
        }
        byDigits = map
        keys = map.keys.sorted()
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

    /// Candidates for a run of digits, best first, each word once.
    public func candidates(for digits: String, limit: Int = 12) -> [T9Candidate] {
        guard !digits.isEmpty, digits.allSatisfy({ $0 >= "2" && $0 <= "9" }) else { return [] }
        // First key that is not before the input: the start of its prefix range.
        var lo = 0, hi = keys.count
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if keys[mid] < digits { lo = mid + 1 } else { hi = mid }
        }
        guard lo < keys.count, keys[lo].hasPrefix(digits) else { return [] }

        var found: [T9Candidate] = []
        var i = lo
        while i < keys.count, keys[i].hasPrefix(digits) {
            let key = keys[i]
            let boost = key == digits ? Self.exactMatchBoost : 1
            for entry in byDigits[key] ?? [] {
                found.append(T9Candidate(text: entry.text, digits: key, weight: entry.weight * boost))
            }
            i += 1
        }
        found.sort {
            if $0.weight != $1.weight { return $0.weight > $1.weight }
            if $0.digits.count != $1.digits.count { return $0.digits.count < $1.digits.count }
            return $0.text < $1.text
        }
        var out: [T9Candidate] = []
        var seen = Set<String>()
        for candidate in found where seen.insert(candidate.text).inserted {
            out.append(candidate)
            if out.count >= limit { break }
        }
        return out
    }
}
