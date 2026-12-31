//
//  SymbolList.swift
//  PadKeyboardCore
//
//  Parsing and formatting for the user-customisable symbol columns of the
//  九宫格 and the 123 page: one list per column, order preserved.
//

import Foundation

public enum SymbolList {

    /// Trim, drop empties and remove duplicates while keeping first-seen order.
    public static func sanitize(_ symbols: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in symbols {
            let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty, seen.insert(s).inserted else { continue }
            result.append(s)
        }
        return result
    }

    /// Read what was typed in Settings. Whitespace separates entries; a single
    /// pasted string with no spaces is split into characters so "，。？！"
    /// works as well as "， 。 ？ ！".
    public static func parse(_ text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let parts = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let raw = (parts.count == 1 && parts[0].count > 1)
            ? parts[0].map(String.init)
            : parts
        return sanitize(raw)
    }

    /// The text shown in Settings: entries separated by single spaces.
    public static func format(_ symbols: [String]) -> String {
        symbols.joined(separator: " ")
    }
}
