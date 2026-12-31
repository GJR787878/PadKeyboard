//
//  T9UserLexicon.swift
//  AllyKeyboardCore
//
//  The words the user picks on the 九宫格, remembered so their own names,
//  terms and phrases come first next time — the way `UserVocabulary` does it
//  for English. Separate from it: a Chinese word is keyed by the digits it
//  was typed with, not by letters, and the two must not be mixed.
//

import Foundation

/// Every word picked on the 九宫格, with a score of how much it is used lately.
///
/// Each pick adds 1, and the total halves for every `halfLife` without use, so
/// a word used every day stays at the top and one from a project long finished
/// sinks away on its own. A picked word outranks the dictionary whatever its
/// score: the dictionary knows nothing about it.
public struct T9UserLexicon: Codable, Equatable {

    public struct Entry: Codable, Equatable {
        public var word: String
        /// The digits the word was picked for — its reading, so to speak.
        public var digits: String
        /// Picks, decayed to `lastUsed`.
        public var score: Double
        public var lastUsed: Date

        public init(word: String, digits: String, score: Double, lastUsed: Date) {
            self.word = word
            self.digits = digits
            self.score = score
            self.lastUsed = lastUsed
        }

        public func score(at now: Date) -> Double {
            let idle = max(0, now.timeIntervalSince(lastUsed))
            return score * pow(0.5, idle / T9UserLexicon.halfLife)
        }
    }

    /// Unused this long, a word's score halves.
    public static let halfLife: TimeInterval = 30 * 24 * 60 * 60
    /// Below this a word is as good as forgotten and is dropped.
    static let forgetBelow = 0.1
    /// How much a word with a full score is lifted above the dictionary, on the
    /// dictionary's 0…100000 scale. Large enough that one pick puts a word
    /// first — the user picked it, that is the whole point — and it decays.
    public static let boostPerPick = 60_000.0
    /// The most a word can be lifted, however often it is picked.
    public static let boostCeiling = 90_000

    /// Keyed by the word itself: the same word may be typed several ways.
    public private(set) var entries: [String: Entry] = [:]

    public init() {}

    /// Count one pick of `word` for `digits`.
    public mutating func record(_ word: String, digits: String, at now: Date = Date()) {
        guard !word.isEmpty, !digits.isEmpty else { return }
        if var entry = entries[word] {
            entry.score = entry.score(at: now) + 1
            entry.lastUsed = now
            entry.digits = digits
            entries[word] = entry
        } else {
            entries[word] = Entry(word: word, digits: digits, score: 1, lastUsed: now)
        }
    }

    /// What to add to a dictionary candidate's score, by word. Words that
    /// have faded out get nothing.
    public func boosts(at now: Date = Date()) -> [String: Int] {
        var out: [String: Int] = [:]
        for (word, entry) in entries {
            let score = entry.score(at: now)
            guard score >= Self.forgetBelow else { continue }
            out[word] = min(Self.boostCeiling, Int((Self.boostPerPick * score).rounded()))
        }
        return out
    }

    /// Drop words whose score has all but run out.
    public mutating func forgetFaded(at now: Date = Date()) {
        entries = entries.filter { $0.value.score(at: now) >= Self.forgetBelow }
    }

    /// Words the user picked for these digits, most used lately first.
    public func words(forDigits digits: String, at now: Date = Date()) -> [String] {
        entries.values
            .filter { $0.digits == digits && $0.score(at: now) >= Self.forgetBelow }
            .sorted { $0.score(at: now) != $1.score(at: now)
                ? $0.score(at: now) > $1.score(at: now) : $0.word < $1.word }
            .map(\.word)
    }

    /// Every word, most used lately first — for the settings list.
    public func allWords(at now: Date = Date()) -> [String] {
        entries.values
            .sorted { $0.score(at: now) != $1.score(at: now)
                ? $0.score(at: now) > $1.score(at: now) : $0.word < $1.word }
            .map(\.word)
    }

    /// What is written to disk: only the words still worth offering.
    public func persisted(at now: Date = Date()) -> T9UserLexicon {
        var copy = self
        copy.entries = entries.filter { $0.value.score(at: now) >= Self.forgetBelow }
        return copy
    }
}

/// Keeps the lexicon in a JSON file.
public final class T9UserLexiconStore {

    private let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// The saved lexicon, or an empty one if there is none. A file that cannot
    /// be read is moved aside, not left to be overwritten by the next save.
    public func load() -> T9UserLexicon {
        guard let data = try? Data(contentsOf: fileURL) else { return T9UserLexicon() }
        if let lexicon = try? JSONDecoder().decode(T9UserLexicon.self, from: data) {
            return lexicon
        }
        let aside = fileURL.deletingPathExtension().appendingPathExtension("unreadable.json")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: fileURL, to: aside)
        return T9UserLexicon()
    }

    public func save(_ lexicon: T9UserLexicon) {
        guard let data = try? JSONEncoder().encode(lexicon) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
