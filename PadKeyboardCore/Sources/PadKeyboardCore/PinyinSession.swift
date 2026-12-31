//
//  PinyinSession.swift
//  PadKeyboardCore
//
//  The 26-key pinyin session: letters typed as pinyin, candidates from the
//  same dictionary the 九宫格 uses, and the typed letters always shown above
//  the candidate strip — even when the letters are not a valid pinyin word.
//

import Foundation

/// A key the 26-key pinyin layout sends.
public enum PinyinKey: Equatable {
    /// A letter a…z: part of the pinyin being composed.
    case letter(Character)
    /// Commit the first candidate.
    case space
    /// Take back the last letter.
    case backspace
    /// Drop what is being composed without committing.
    case clear
    /// Commit, then let the key through (Return).
    case commitAndPass
    /// Commit, then type a literal — punctuation.
    case commitThen(String)
}

/// What the 26-key pinyin candidate strip shows.
public struct PinyinOffer: Equatable {
    public var candidates: [T9Candidate]
    /// The letters typed so far, shown in the strip's caption unchanged.
    public var pinyin: String
    public var letters: String

    public static let none = PinyinOffer(candidates: [], pinyin: "", letters: "")

    public var isEmpty: Bool { candidates.isEmpty }

    public init(candidates: [T9Candidate], pinyin: String, letters: String) {
        self.candidates = candidates
        self.pinyin = pinyin
        self.letters = letters
    }
}

/// What the layout has to do after a key besides what the session did.
public enum PinyinOutcome: Equatable {
    case handled
    case passThrough
    case committedThenPass
    case nothingToCommit
}

/// The 26-key pinyin session: what letters are typed, what they offer, what a
/// key does, and what is learned from the picked candidate.
public final class PinyinSession {

    public private(set) var letters = ""
    public var lexicon = T9UserLexicon()

    /// Read on every use: the settings as they are now.
    public var options: () -> T9Session.Options = { T9Session.Options() }
    /// Told after anything was learned, to save it in time.
    public var onLearned: (() -> Void)?

    private let engine: T9Engine
    private let traditional: T9Traditional
    private let sink: KeyEventSink
    private var dictionarySpelling: [String: String] = [:]

    public init(sink: KeyEventSink, engine: T9Engine = .shared,
                traditional: T9Traditional = .shared) {
        self.sink = sink
        self.engine = engine
        self.traditional = traditional
    }

    public var isComposing: Bool { !letters.isEmpty }

    /// What the strip shows now. The pinyin is the raw typed letters, even
    /// when no candidate matches, so a typo is always visible.
    public func offer() -> PinyinOffer {
        guard !letters.isEmpty else { return .none }
        let o = options()
        let boost = lexicon.boosts()
        var out: [T9Candidate] = []

        if o.offersSentences, letters.count >= 3 {
            let sentenceDigits = T9Engine.digits(forPinyin: letters) ?? ""
            for sentence in engine.sentences(forPinyin: letters, boost: boost) {
                out.append(T9Candidate(
                    text: sentence.text,
                    digits: sentenceDigits,
                    weight: sentence.words.reduce(0) { $0 + $1.weight },
                    pinyin: sentence.pinyin))
            }
        }
        out.append(contentsOf: engine.candidates(forPinyin: letters, limit: o.candidateLimit, boost: boost))

        dictionarySpelling = [:]
        if o.traditional {
            out = out.map { candidate in
                let converted = traditional.convert(candidate.text)
                if converted != candidate.text { dictionarySpelling[converted] = candidate.text }
                return T9Candidate(text: converted, digits: candidate.digits,
                                   weight: candidate.weight, pinyin: candidate.pinyin)
            }
        }

        var seen = Set<String>()
        let unique = out.filter { seen.insert($0.text).inserted }
        return PinyinOffer(candidates: Array(unique.prefix(o.candidateLimit)),
                           pinyin: letters, letters: letters)
    }

    @discardableResult
    public func handle(_ key: PinyinKey) -> PinyinOutcome {
        switch key {
        case .letter(let c):
            guard let lower = c.lowercased().first, lower >= "a", lower <= "z" else { return .passThrough }
            letters.append(lower)
            return .handled
        case .space:
            guard !letters.isEmpty else { return .nothingToCommit }
            commitFirst()
            return .handled
        case .backspace:
            guard !letters.isEmpty else { return .nothingToCommit }
            letters.removeLast()
            return .handled
        case .clear:
            letters = ""
            return .handled
        case .commitAndPass:
            guard !letters.isEmpty else { return .nothingToCommit }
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
        let spelling = dictionarySpelling[candidate.text] ?? candidate.text
        lexicon.record(spelling, digits: candidate.digits)
        onLearned?()
    }

    private func commitFirst() {
        guard let first = offer().candidates.first else {
            letters = ""
            return
        }
        pick(first)
    }

    private func insert(_ text: String) {
        sink.sendText(text)
        letters = ""
    }
}
