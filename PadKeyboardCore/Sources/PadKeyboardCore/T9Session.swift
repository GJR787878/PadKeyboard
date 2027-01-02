//
//  T9Session.swift
//  PadKeyboardCore
//
//  The 九宫格 session end to end, without AppKit: what digits are typed, what
//  the candidate strip offers, what a key does, and what is learned from what
//  is picked. The keyboard sends the keys and draws the strip; this decides.
//  Tests drive it with a sink that keeps the text.
//

import Foundation

/// A key the 九宫格 layout sends.
public enum T9Key: Equatable {
    /// A digit 2…9: a pinyin letter group.
    case digit(Character)
    /// Commit the first candidate.
    case space
    /// Take back the last digit.
    case backspace
    /// Drop what is being composed without committing.
    case clear
    /// Put a 分词 divider at the end of what is typed: the next syllable must
    /// start after it (94'26 reads xi'an, not xian).
    case segment
    /// Commit, then let the key through (Return).
    case commitAndPass
    /// Commit, then type a literal — the punctuation keys.
    case commitThen(String)
}

/// What the candidate strip shows, and what a key did.
public struct T9Offer: Equatable {
    /// The candidates, best first.
    public var candidates: [T9Candidate]
    /// The pinyin of what is typed, as far as it can be read — `ni hao` for
    /// 64426. While syllables are being pinned it also shows the progress,
    /// e.g. `mi gan …`. Empty when nothing is typed.
    public var pinyin: String
    /// The digits typed so far.
    public var digits: String
    /// The readings to offer for the next syllable in the 九宫格's left
    /// column, most common first. Empty when there is nothing left to choose:
    /// every syllable is pinned, or the digits have no real syllable reading.
    public var readings: [String]
    /// The syllables picked so far, in order, e.g. `["mi", "gan"]`.
    public var pinnedReadings: [String]

    public static let none = T9Offer(candidates: [], pinyin: "", digits: "",
                                     readings: [], pinnedReadings: [])

    public var isEmpty: Bool { candidates.isEmpty }

    public init(candidates: [T9Candidate], pinyin: String, digits: String,
                readings: [String] = [], pinnedReadings: [String] = []) {
        self.candidates = candidates
        self.pinyin = pinyin
        self.digits = digits
        self.readings = readings
        self.pinnedReadings = pinnedReadings
    }
}

/// What the layout has to do after a key, beyond what the session already did.
public enum T9Outcome: Equatable {
    /// The key was consumed; nothing to send.
    case handled
    /// The key was not for the 九宫格 — send it as usual.
    case passThrough
    /// Text was committed and a key should follow (Return after a commit).
    case committedThenPass
    /// Nothing was being composed; the key should be sent as usual.
    case nothingToCommit
}

/// The 九宫格 session: the digits typed and what they offer.
public final class T9Session {

    /// What to show for the digits typed, when they are not a whole word.
    public struct Options: Equatable {
        /// How many candidates the strip holds.
        public var candidateLimit: Int
        /// Which pinyin pairs the user does not tell apart.
        public var fuzzy: T9FuzzyPinyin
        /// Write candidates in traditional characters.
        public var traditional: Bool
        /// Learn the words that are picked.
        public var learns: Bool

        public init(candidateLimit: Int = 24,
                    fuzzy: T9FuzzyPinyin = .none,
                    traditional: Bool = false,
                    learns: Bool = true) {
            self.candidateLimit = candidateLimit
            self.fuzzy = fuzzy
            self.traditional = traditional
            self.learns = learns
        }
    }

    public private(set) var digits = ""
    /// Digit offsets where the user pressed 分词. Each marks a syllable
    /// boundary that candidate readings must respect.
    public private(set) var breaks: [Int] = []
    /// The syllables picked in the left column so far, in order. Cleared
    /// whenever the digits, breaks or composition change.
    public private(set) var pinnedReadings: [String] = []
    public var lexicon = T9UserLexicon()

    /// Read on every use: the settings as they are now.
    public var options: () -> Options = { Options() }
    /// Told after anything was learned, to save it in time.
    public var onLearned: (() -> Void)?

    private let engine: T9Engine
    private let traditional: T9Traditional
    private let sink: KeyEventSink
    /// What each candidate on the strip is in the dictionary, when traditional
    /// output shows something else: the lexicon is keyed by the dictionary's
    /// simplified spelling.
    private var dictionarySpelling: [String: String] = [:]

    public init(sink: KeyEventSink, engine: T9Engine = .shared,
                traditional: T9Traditional = .shared) {
        self.sink = sink
        self.engine = engine
        self.traditional = traditional
    }

    /// Whether a word is being composed.
    public var isComposing: Bool { !digits.isEmpty }

    /// What the strip shows now.
    public func offer() -> T9Offer {
        guard !digits.isEmpty else { return .none }
        let o = options()
        let boost = lexicon.boosts()
        let next = engine.readingOptions(forDigits: digits, breaks: breaks,
                                         pinned: pinnedReadings)
        var out: [T9Candidate]

        // Only dictionary words and phrases. The old 整句 DP stitched single
        // characters together with their raw frequencies and put nonsense
        // ahead of real words (ni hao → 你哈哦, hao de → 哈哦呃呃). Dropping
        // that synthetic sentence keeps 你好 / 好的 / 没问题 first. Once some
        // syllables are pinned, only words matching that reading prefix stay.
        if pinnedReadings.isEmpty {
            out = engine.candidates(for: digits, limit: o.candidateLimit,
                                    fuzzy: o.fuzzy, boost: boost, breaks: breaks)
        } else {
            out = engine.candidates(for: digits, limit: o.candidateLimit,
                                    fuzzy: o.fuzzy, boost: boost, breaks: breaks,
                                    reading: pinnedReadings.joined(separator: "'"))
        }

        dictionarySpelling = [:]
        if o.traditional {
            out = out.map { candidate in
                let converted = traditional.convert(candidate.text)
                if converted != candidate.text { dictionarySpelling[converted] = candidate.text }
                return T9Candidate(text: converted, digits: candidate.digits,
                                   weight: candidate.weight, pinyin: candidate.pinyin)
            }
        }

        // The same word may come from several readings (a polyphone, or the
        // sentence and a word); keep the first, which is the best.
        var seen = Set<String>()
        let unique = out.filter { seen.insert($0.text).inserted }
        let caption: String
        if pinnedReadings.isEmpty {
            caption = engine.pinyin(forDigits: digits, breaks: breaks) ?? ""
        } else {
            caption = pinnedReadings.joined(separator: " ") + (next.isEmpty ? "" : " …")
        }
        return T9Offer(candidates: Array(unique.prefix(o.candidateLimit)),
                       pinyin: caption,
                       digits: digits,
                       readings: next,
                       pinnedReadings: pinnedReadings)
    }

    /// Pick one of the readings offered by `offer().readings` for the next
    /// syllable. Returns false when the reading is not on offer (the column is
    /// showing symbols, or the item is stale). Nothing is pinned until the user
    /// picks, so a word still being typed (e.g. `546` for 经济) keeps its
    /// longer candidates until then.
    @discardableResult
    public func selectReading(_ reading: String) -> Bool {
        guard isComposing else { return false }
        let next = engine.readingOptions(forDigits: digits, breaks: breaks,
                                         pinned: pinnedReadings)
        guard next.contains(reading) else { return false }
        pinnedReadings.append(reading)
        return true
    }

    /// What a key does. Returns what the layout still has to send.
    @discardableResult
    public func handle(_ key: T9Key) -> T9Outcome {
        switch key {
        case .digit(let d):
            guard d >= "2", d <= "9" else { return .passThrough }
            digits.append(d)
            pinnedReadings = []
            return .handled
        case .space:
            guard !digits.isEmpty else { return .nothingToCommit }
            commitFirst()
            return .handled
        case .segment:
            guard !digits.isEmpty else { return .passThrough }
            if breaks.last != digits.count { breaks.append(digits.count) }
            pinnedReadings = []
            return .handled
        case .backspace:
            guard !digits.isEmpty else { return .nothingToCommit }
            // A divider sitting right behind the last digit is taken back
            // first; only the next backspace takes the digit itself.
            if breaks.last == digits.count {
                breaks.removeLast()
            } else {
                digits.removeLast()
                breaks.removeAll { $0 > digits.count }
            }
            pinnedReadings = []
            return .handled
        case .clear:
            resetComposition()
            return .handled
        case .commitAndPass:
            guard !digits.isEmpty else { return .nothingToCommit }
            commitFirst()
            return .committedThenPass
        case .commitThen(let text):
            commitFirst()
            sink.sendText(text)
            return .handled
        }
    }

    /// Put in a candidate the user picked, and learn it.
    public func pick(_ candidate: T9Candidate) {
        insert(candidate.text)
        guard options().learns else { return }
        // Learned under the dictionary's spelling: the lexicon is a count of
        // picks of a dictionary word, and a traditional user's picks of 們
        // are picks of 们.
        let spelling = dictionarySpelling[candidate.text] ?? candidate.text
        lexicon.record(spelling, digits: candidate.digits)
        onLearned?()
    }

    /// Commit the first candidate, if there is one.
    private func commitFirst() {
        guard let first = offer().candidates.first else {
            resetComposition()
            return
        }
        pick(first)
    }

    /// Send `text` and start over.
    private func insert(_ text: String) {
        sink.sendText(text)
        resetComposition()
    }

    private func resetComposition() {
        digits = ""
        breaks = []
        pinnedReadings = []
    }
}
