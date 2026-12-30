import XCTest
@testable import AllyKeyboardCore

final class T9EngineTests: XCTestCase {

    private let sample = [
        "64\t你\t100",
        "64\t泥\t20",
        "64426\t你好\t50",
        "96\t我\t200",
        "96636\t我们\t80",
        "9426\t先\t30",
        "9426\t西安\t25",
    ].joined(separator: "\n")

    private var engine: T9Engine { T9Engine(dictionary: sample) }

    func testPinyinFoldsToKeypadDigits() {
        XCTAssertEqual(T9Engine.digits(forPinyin: "nihao"), "64426")
        XCTAssertEqual(T9Engine.digits(forPinyin: "Zhuang"), "948264")
        XCTAssertEqual(T9Engine.digits(forPinyin: "lv"), "58")
        XCTAssertNil(T9Engine.digits(forPinyin: "ni3"))
        XCTAssertNil(T9Engine.digits(forPinyin: ""))
    }

    func testWholeWordCandidates() {
        XCTAssertEqual(engine.candidates(for: "64426").map(\.text), ["你好"])
        XCTAssertEqual(engine.candidates(for: "96636").map(\.text), ["我们"])
    }

    func testExactWordBeatsLongerPrefixNeighbour() {
        // 64 covers 你/泥 exactly and 你好 only as a prefix; the exact words
        // get the boost, and 泥 (20×4) still trails 你 (100×4).
        let words = engine.candidates(for: "64").map(\.text)
        XCTAssertEqual(words.first, "你")
        XCTAssertTrue(words.contains("泥"))
        XCTAssertTrue(words.contains("你好"))
        XCTAssertLessThan(words.firstIndex(of: "你")!, words.firstIndex(of: "你好")!)
    }

    func testAmbiguousDigitsListEveryReading() {
        // 9426 is both xian (先, 西安) and nothing else in the sample.
        let words = engine.candidates(for: "9426").map(\.text)
        XCTAssertEqual(Set(words), ["先", "西安"])
    }

    func testOneWordAppearsOnceAndLimitHolds() {
        let doubled = T9Engine(dictionary: "64\t你\t100\n64\t你\t90\n64\t泥\t80")
        XCTAssertEqual(doubled.candidates(for: "64").map(\.text), ["你", "泥"])
        XCTAssertEqual(doubled.candidates(for: "64", limit: 1).map(\.text), ["你"])
    }

    func testOddInputGivesNothing() {
        XCTAssertEqual(engine.candidates(for: ""), [])
        XCTAssertEqual(engine.candidates(for: "1"), [])
        XCTAssertEqual(engine.candidates(for: "64x"), [])
    }

    func testBundledDictionaryLoadsAndFindsCommonWords() {
        let shared = T9Engine.shared
        XCTAssertFalse(shared.isEmpty)
        XCTAssertGreaterThan(shared.entryCount, 10000)
        XCTAssertEqual(shared.candidates(for: "64426").first?.text, "你好")
        XCTAssertEqual(shared.candidates(for: "96636").first?.text, "我们")
        XCTAssertEqual(shared.candidates(for: "96").first?.text, "我")
    }

    func testNineKeyLayoutIsBuiltInAndUsable() {
        let layout = KeyboardLayout.nineKey
        XCTAssertEqual(layout.id, KeyboardLayout.nineKeyID)
        XCTAssertEqual(layout.name, "九宫格")
        XCTAssertTrue(KeyboardLayout.builtIns.contains(layout))
        XCTAssertEqual(layout.problems, [])
        // 2–9, space, backspace, return, language and page keys are there.
        let ids = Set(layout.rows.joined().map(\.action.legacyID))
        for digit in "23456789" { XCTAssertTrue(ids.contains(String(digit)), "missing \(digit)") }
        for key in ["Space", "Backspace", "Return", "LangSwitch", "SymbolPage", "NumberPage"] {
            XCTAssertTrue(ids.contains(key), "missing \(key)")
        }
        // 重输 sits in the right column, between ⌫ and the tall green 搜索.
        XCTAssertEqual(layout.rows[0][4].action, .key(.backspace))
        XCTAssertEqual(layout.rows[1][4].action, .command(.clearComposing))
        XCTAssertEqual(layout.rows[1][4].label, "重输")
        XCTAssertEqual(layout.rows[2][4].action, .key(.returnKey))
        XCTAssertEqual(layout.rows[2][4].rowSpan, 2)
        XCTAssertTrue(layout.rows[2][4].colored)
    }

    /// The 123 page follows the numeric pad of 墨迹输入法: @ % - + down the left
    /// column, 1–9 across the middle three columns, ⌫ / 空格 / 😊 on the right
    /// with 换行 in the bottom-right corner, and 符号 | 返回 | 0 | . | 换行 along
    /// the bottom. Same four-row width as the rest of the compact keyboard.
    func testNumberPageIsADigitPadAndTheSymbolsLiveOnTheSymbolPage() {
        let number = KeyboardLayout.numberPage
        XCTAssertEqual(number.rows.count, 4)
        XCTAssertFalse(number.rowsAreUneven, "\(number.rowWidths)")
        XCTAssertEqual(number.problems, [])

        let ids = number.rows.map { $0.map(\.action.legacyID) }
        XCTAssertEqual(ids[0], ["@", "%", "1", "2", "3", "Backspace"])
        XCTAssertEqual(ids[1], ["-", "+", "4", "5", "6", "Space"])
        XCTAssertEqual(ids[2], ["__spacer__", "7", "8", "9", "Emoji"])
        XCTAssertEqual(ids[3], ["SymbolPage", "ReturnFromPage", "0", ".", "Return"])

        // The four left-hand symbols stand as two half-height pairs: ↑@ over ↓%
        // and ↑- over ↓+, like the arrows of a Mac keyboard.
        XCTAssertEqual(number.rows[0][0].half, .top); XCTAssertEqual(number.rows[0][1].half, .bottom)
        XCTAssertEqual(number.rows[1][0].half, .top); XCTAssertEqual(number.rows[1][1].half, .bottom)

        // 1–9 fill a 3×3 grid one column right of the symbols; 0 is on the
        // bottom row, between 返回 and the full stop. (The half-height pairs
        // take two slots of the row each, the third row's spacer one.)
        XCTAssertEqual(number.rows[0][2...4].map(\.action.legacyID), ["1", "2", "3"])
        XCTAssertEqual(number.rows[1][2...4].map(\.action.legacyID), ["4", "5", "6"])
        XCTAssertEqual(number.rows[2][1...3].map(\.action.legacyID), ["7", "8", "9"])
        let literals = Set(number.rows.joined().compactMap { key -> String? in
            if case .literal(let s) = key.action { return s }
            return nil
        })
        XCTAssertEqual(literals, Set(["@", "%", "-", "+", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "."]))
        // 中/英 does not live on the 123 page.
        XCTAssertFalse(ids.joined().contains("LangSwitch"))

        // What the 123 page handed over — the symbols it used to carry — is on
        // the 符号 page now.
        let symbols = Set(KeyboardLayout.symbolKey.rows.joined().compactMap { key -> String? in
            if case .literal(let s) = key.action { return s }
            return nil
        })
        for s in ["$", "*", "-", "¥", "£", "€", "：", "；"] {
            XCTAssertTrue(symbols.contains(s), "missing symbol \(s)")
        }
    }
}
