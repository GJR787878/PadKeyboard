//
//  T9Traditional.swift
//  AllyKeyboardCore
//
//  Simplified → Traditional conversion for the 九宫格's candidates, so the
//  same dictionary serves both. The mapping is a resource built once from
//  OpenCC's s2t (Apache-2.0) — see `tools/build_t9_dictionary.py`.
//

import Foundation

/// Converts simplified Chinese to traditional, character by character, with
/// a phrase table for the words whose whole-word conversion differs.
public struct T9Traditional {

    private let characters: [Character: String]
    private let phrases: [String: String]
    /// The longest phrase in the table, so a lookup never scans further.
    private let longestPhrase: Int

    public init(characters: [Character: String], phrases: [String: String]) {
        self.characters = characters
        self.phrases = phrases
        self.longestPhrase = phrases.keys.map(\.count).max() ?? 0
    }

    public var isEmpty: Bool { characters.isEmpty && phrases.isEmpty }

    /// Loads the bundled mapping (`t9_traditional.txt`).
    public static let shared: T9Traditional = {
        guard let url = Bundle.module.url(forResource: "t9_traditional", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return T9Traditional(characters: [:], phrases: [:])
        }
        return T9Traditional(mapping: text)
    }()

    /// Parses `simplified<TAB>traditional` lines after a `...` header. A
    /// single-character key is a character mapping; a longer one is a phrase.
    public init(mapping text: String) {
        var characters: [Character: String] = [:]
        var phrases: [String: String] = [:]
        var inBody = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            if !inBody {
                if line == "..." { inBody = true }
                continue
            }
            if line.hasPrefix("#") { continue }
            let parts = line.split(separator: "\t")
            guard parts.count >= 2 else { continue }
            let simplified = String(parts[0]), traditional = String(parts[1])
            if simplified.count == 1, let first = simplified.first {
                characters[first] = traditional
            } else {
                phrases[simplified] = traditional
            }
        }
        self.init(characters: characters, phrases: phrases)
    }

    /// `text` in traditional characters. A phrase in the table wins over the
    /// character-by-character result; the longest phrase is tried first.
    public func convert(_ text: String) -> String {
        guard !isEmpty, !text.isEmpty else { return text }
        let chars = Array(text)
        var out = ""
        var i = 0
        while i < chars.count {
            var matched = false
            let reach = min(longestPhrase, chars.count - i)
            if reach >= 2 {
                for length in stride(from: reach, through: 2, by: -1) {
                    let slice = String(chars[i..<(i + length)])
                    if let converted = phrases[slice] {
                        out += converted
                        i += length
                        matched = true
                        break
                    }
                }
            }
            if !matched {
                out += characters[chars[i]] ?? String(chars[i])
                i += 1
            }
        }
        return out
    }
}
