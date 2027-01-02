import XCTest
@testable import PadKeyboardCore

final class T9EngineTests: XCTestCase {

    /// Weights on the bundled dictionary's 0…100000 scale, so the additive
    /// bonus and the length penalty mean what they mean there.
    private let sample = [
        "64\t你\t90000\tni",
        "64\t泥\t40000\tni",
        "64426\t你好\t70000\tni hao",
        "96\t我\t95000\two",
        "96636\t我们\t80000\two men",
        "9426\t先\t30000\txian",
        "9426\t西安\t25000\txi an",
        "946\t中\t50000\tzhong",
        "94664\t中国\t60000\tzhong guo",
        "9246\t在哦\t20000\tzai o",
        "9246\t外面\t90000\twai mian",
        "546\t进\t60000\tjin",
        "54649443\t经济\t85000\tjing ji",
    ].joined(separator: "\n")

    private var engine: T9Engine { T9Engine(dictionary: sample) }

    /// 补充读音组合选择用例需要的同码单字与多音节词，不改动上面的共享样例。
    private let readingSample = [
        "64\t你\t90000\tni",
        "64426\t你好\t70000\tni hao",
        "9426\t先\t30000\txian",
        "9426\t西安\t25000\txi an",
        "94\t西\t40000\txi",
        "26\t安\t40000\tan",
        "68\t女\t90000\tnv",
        "68\t木\t80000\tmu",
        "68\t母\t70000\tmu",
        "68\t怒\t60000\tnu",
        "68\t欧\t50000\tou",
        "68\t偶\t40000\tou",
    ].joined(separator: "\n")

    private var readingEngine: T9Engine { T9Engine(dictionary: readingSample) }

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

    func testCandidateCarriesItsPinyin() {
        XCTAssertEqual(engine.candidates(for: "64426").first?.pinyin, "ni hao")
        XCTAssertEqual(engine.pinyin(forDigits: "96636"), "wo men")
        XCTAssertNil(engine.pinyin(forDigits: "64x"))
    }

    /// The bug the additive bonus fixes: the whole-word match used to be
    /// buried by a far heavier longer word, because the boost was a multiplier
    /// on weights that differ by orders of magnitude. It now lifts the
    /// whole-word match over the longer words around it.
    func testWholeWordIsNotBuriedByHeavierLongerWords() {
        // 在哦 (20000) is exactly 9246; 外面 (90000) merely starts with it.
        let candidates = engine.candidates(for: "9246")
        let words = candidates.map(\.text)
        XCTAssertTrue(words.contains("在哦"))
        XCTAssertTrue(words.contains("外面"))
        XCTAssertLessThan(words.firstIndex(of: "在哦")!, 4,
                          "the whole-word match must be near the front, not buried")
    }

    func testExactWordBeatsLongerPrefixNeighbour() {
        let words = engine.candidates(for: "64").map(\.text)
        XCTAssertEqual(words.first, "你")
        XCTAssertTrue(words.contains("泥"))
        XCTAssertTrue(words.contains("你好"))
        XCTAssertLessThan(words.firstIndex(of: "你")!, words.firstIndex(of: "你好")!)
    }

    /// Words the user is still typing must not be crowded out by long ones.
    func testLongerWordsAreDampedNotBuried() {
        // 546 is 进 exactly and 经济 only as a prefix, four digits further on.
        let words = engine.candidates(for: "546").map(\.text)
        XCTAssertEqual(words.first, "进")
        XCTAssertTrue(words.contains("经济"))
        XCTAssertLessThan(words.firstIndex(of: "进")!, words.firstIndex(of: "经济")!)
    }

    func testAmbiguousDigitsListEveryReading() {
        let words = engine.candidates(for: "9426").map(\.text)
        XCTAssertEqual(Set(words), ["先", "西安"])
    }

    func testOneWordAppearsOnceAndLimitHolds() {
        let doubled = T9Engine(dictionary: "64\t你\t90000\tni\n64\t你\t80000\tni\n64\t泥\t70000\tni")
        XCTAssertEqual(doubled.candidates(for: "64").map(\.text), ["你", "泥"])
        XCTAssertEqual(doubled.candidates(for: "64", limit: 1).map(\.text), ["你"])
    }

    func testOddInputGivesNothing() {
        XCTAssertEqual(engine.candidates(for: ""), [])
        XCTAssertEqual(engine.candidates(for: "1"), [])
        XCTAssertEqual(engine.candidates(for: "64x"), [])
    }

    func testBoostLiftsAWordToTheFront() {
        // 经济 is a prefix word of 546, well behind 进; one pick puts it first.
        let words = engine.candidates(for: "546", boost: ["经济": 60000]).map(\.text)
        XCTAssertEqual(words.first, "经济")
    }

    // MARK: - Cost

    /// A short query covers a huge prefix range. Every key in it is measured
    /// by its ceiling, but only the best few are opened — so the answers come
    /// from a bounded number of entries however many keys match.
    func testShortQueryOpensOnlyTheBestKeys() {
        var lines: [String] = []
        for i in 0..<4000 {
            // Long tails under one short prefix: as heavy as they come, but
            // always a digit behind what was typed.
            lines.append("94\(i)\t尾巴\(i)\t90000\ttail")
        }
        lines.append("94\t这\t99000\tzhe")
        let big = T9Engine(dictionary: lines.joined(separator: "\n"))
        let words = big.candidates(for: "94", limit: 5).map(\.text)
        XCTAssertEqual(words.first, "这")
        // 4000 keys match; only `keyExpansionLimit` of them are opened, so at
        // most that many tails can appear.
        XCTAssertLessThanOrEqual(words.filter { $0.hasPrefix("尾巴") }.count,
                                 T9Engine.keyExpansionLimit)
    }

    /// A key far past what was typed is still reachable when it is heavy
    /// enough: 9 followed by a long tail is 有关部门, a word somebody typing 9
    /// may well want. Truncating the range by length would have dropped it.
    func testLongKeysAreNotTruncatedAway() {
        let engine = T9Engine(dictionary: """
        9\t我\t90000\two
        968264636\t有关部门\t92000\tyou guan bu men
        """)
        XCTAssertTrue(engine.candidates(for: "9").map(\.text).contains("有关部门"))
    }

    // MARK: - Fuzzy pinyin

    func testFuzzySpellingCoversBothReadings() {
        // 中 is 946 (zhong); with z/zh confused it may be typed as 96 (zong).
        let plain = engine.candidates(for: "96").map(\.text)
        XCTAssertFalse(plain.contains("中"))
        let fuzzy = engine.candidates(for: "96", fuzzy: .standard).map(\.text)
        XCTAssertTrue(fuzzy.contains("中"))
    }

    func testLiteralReadingOutranksTheFuzzyOne() {
        // 946 is 中 exactly and 我 only as a fuzzy neighbour of 96; 中 must
        // still come first when both are offered.
        let words = engine.candidates(for: "946", fuzzy: .standard).map(\.text)
        XCTAssertEqual(words.first, "中")
    }

    func testNoFuzzyMeansNoExtraReadings() {
        XCTAssertEqual(T9Engine.spellings(of: "96", fuzzy: .none), ["96"])
        XCTAssertEqual(T9Engine.spellings(of: "64426", fuzzy: .none), ["64426"])
    }

    func testFuzzySpellingAddsTheReadingsItsPairsAllow() {
        // 946 (zhong) with z/zh confused is also 96 (zong): the shorter spelling
        // is a reading of the same sound.
        let spellings = T9Engine.spellings(of: "946", fuzzy: .standard)
        XCTAssertEqual(spellings.first, "946", "the literal reading comes first")
        XCTAssertTrue(spellings.contains("96"))
        // 64 (ni) has no pair of the standard set inside it: a single-letter
        // pair would have turned it into 54 (li) and 63, which are different
        // sounds, not a confusion.
        XCTAssertEqual(T9Engine.spellings(of: "64", fuzzy: .standard), ["64"])
        // 64426 (ni hao) does: 426 → 4264 (ian → iang) and 26 → 264 (an → ang)
        // are readings of the same sounds.
        let niHao = T9Engine.spellings(of: "64426", fuzzy: .standard)
        XCTAssertEqual(niHao.first, "64426")
        XCTAssertTrue(niHao.contains("644246"))
    }

    func testSpellingsAreBounded() {
        let long = String(repeating: "9", count: 40)
        XCTAssertLessThanOrEqual(T9Engine.spellings(of: long, fuzzy: .standard).count,
                                 T9Engine.maxSpellings)
    }

    // MARK: - 整句

    func testSentencesCutDigitsIntoWholeWords() {
        // 96636 64426 = 我们 + 你好.
        let sentences = engine.sentences(for: "9663664426")
        XCTAssertEqual(sentences.first?.text, "我们你好")
        XCTAssertEqual(sentences.first?.pinyin, "wo men ni hao")
        XCTAssertEqual(sentences.first?.isComplete, true)
    }

    func testSentenceTailMayBeAWordStillBeingTyped() {
        // 96636 946 = 我们 + 中 (946 is 中 exactly, so it is complete).
        XCTAssertEqual(engine.sentences(for: "96636946").first?.text, "我们中")
        // 96636 94 is 我们 + a word starting with 94 (先/西安).
        let partial = engine.sentences(for: "9663694")
        XCTAssertEqual(partial.first?.words.first?.text, "我们")
        XCTAssertEqual(partial.first?.isComplete, false)
    }

    func testSingleDigitRunHasNoSentence() {
        XCTAssertEqual(engine.sentences(for: "9"), [])
        XCTAssertEqual(engine.sentences(for: ""), [])
    }

    func testUnreadableDigitsHaveNoSentence() {
        // 3 alone is not a whole word in the sample.
        XCTAssertEqual(engine.sentences(for: "33"), [])
    }

    // MARK: - Bundled dictionary

    func testBundledDictionaryLoadsAndFindsCommonWords() {
        let shared = T9Engine.shared
        XCTAssertFalse(shared.isEmpty)
        XCTAssertGreaterThan(shared.entryCount, 10000)
        XCTAssertEqual(shared.candidates(for: "64426").first?.text, "你好")
        XCTAssertEqual(shared.candidates(for: "96636").first?.text, "我们")
        XCTAssertEqual(shared.candidates(for: "96").first?.text, "我")
        XCTAssertEqual(shared.candidates(for: "64").first?.text, "你")
    }

    /// The bundled dictionary carries the pinyin the strip shows.
    func testBundledDictionaryCarriesPinyin() {
        XCTAssertEqual(T9Engine.shared.candidates(for: "64426").first?.pinyin, "ni hao")
    }

    /// The old dictionary held two-character words only; 成语 and longer
    /// words come from 雾凇's ext lexicon.
    func testBundledDictionaryHasLongerWords() {
        let shared = T9Engine.shared
        XCTAssertTrue(shared.hasWholeWord("54649443"), "经济")
        XCTAssertTrue(shared.hasWholeWord("4269426432"), "好高骛远")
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
        // The left column's punctuation is provided by the scrollable strip
        // (布局里留空位，由 App 覆盖滚动符号列).
        for row in 0..<3 { XCTAssertEqual(layout.rows[row][0].action, .spacer) }
        XCTAssertGreaterThanOrEqual(KeyboardLayout.nineKeySymbols.count, 10)
        XCTAssertEqual(Array(KeyboardLayout.nineKeySymbols.prefix(3)), ["，", "。", "？"])
        // 重输 sits in the right column, between ⌫ and the tall green 搜索.
        XCTAssertEqual(layout.rows[0][4].action, .key(.backspace))
        XCTAssertEqual(layout.rows[1][4].action, .command(.clearComposing))
        XCTAssertEqual(layout.rows[1][4].label, "重输")
        XCTAssertEqual(layout.rows[2][4].action, .key(.returnKey))
        XCTAssertEqual(layout.rows[2][4].rowSpan, 2)
        XCTAssertTrue(layout.rows[2][4].colored)
    }

    /// The 123 page follows the numeric pad of 墨迹输入法: a scrollable symbol
    /// column on the left, 1–9 across the middle three columns, ⌫ / 空格 on the
    /// right and one tall 换行 filling the last two right-hand rows, with
    /// 符号 | 返回 | 0 | . along the bottom. Same four-row width as the rest
    /// of the compact keyboard.
    func testNumberPageIsADigitPadAndTheSymbolsLiveOnTheSymbolPage() {
        let number = KeyboardLayout.numberPage
        XCTAssertEqual(number.rows.count, 4)
        XCTAssertFalse(number.rowsAreUneven, "\(number.rowWidths)")
        XCTAssertEqual(number.problems, [])

        let ids = number.rows.map { $0.map(\.action.legacyID) }
        XCTAssertEqual(ids[0], ["__spacer__", "1", "2", "3", "Backspace"])
        XCTAssertEqual(ids[1], ["__spacer__", "4", "5", "6", "Space"])
        XCTAssertEqual(ids[2], ["__spacer__", "7", "8", "9", "Return"])
        XCTAssertEqual(ids[3], ["SymbolPage", "ReturnFromPage", "0", ".", "__spacer__"])
        // The single 换行 spans the two right-hand cells the old 😊 and its
        // bottom-row 换行 occupied.
        XCTAssertEqual(number.rows[2][4].rowSpan, 2)
        XCTAssertEqual(number.rows[2][4].label, "换行")
        XCTAssertEqual(number.rows[2][4].action, .key(.returnKey))

        // The left column is left empty for the app's scrollable symbol
        // strip, which carries ten-plus symbols.
        for row in 0..<3 { XCTAssertEqual(number.rows[row][0].action, .spacer) }
        XCTAssertGreaterThanOrEqual(KeyboardLayout.numberPageSymbols.count, 10)
        XCTAssertEqual(Array(KeyboardLayout.numberPageSymbols.prefix(4)), ["@", "%", "-", "+"])

        // 1–9 fill a 3×3 grid one column right of the symbols; 0 is on the
        // bottom row, between 返回 and the full stop.
        XCTAssertEqual(number.rows[0][1...3].map(\.action.legacyID), ["1", "2", "3"])
        XCTAssertEqual(number.rows[1][1...3].map(\.action.legacyID), ["4", "5", "6"])
        XCTAssertEqual(number.rows[2][1...3].map(\.action.legacyID), ["7", "8", "9"])
        let literals = Set(number.rows.joined().compactMap { key -> String? in
            if case .literal(let s) = key.action { return s }
            return nil
        })
        XCTAssertEqual(literals, Set(["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "."]))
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

    func testPinyinCaptionIsAvailableForAnyDigitRun() {
        let e = T9Engine(dictionary: sample)
        XCTAssertEqual(e.pinyin(forDigits: "64426"), "ni hao")
        XCTAssertEqual(e.pinyin(forDigits: "644"), "ni g")
        XCTAssertEqual(e.pinyin(forDigits: "6464"), "ni ni")
        XCTAssertEqual(e.pinyin(forDigits: "999"), "www")
        XCTAssertNil(e.pinyin(forDigits: "64x"))
        XCTAssertNil(e.pinyin(forDigits: ""))
    }

    func testPinyin26LetterQueriesUseTheLettersNotOnlyDigits() {
        let e = T9Engine(dictionary: sample)
        XCTAssertEqual(e.candidates(forPinyin: "nihao").first?.text, "你好")
        XCTAssertTrue(e.candidates(forPinyin: "nih").map(\.text).contains("你好"))
        XCTAssertTrue(e.candidates(forPinyin: "zzzz").isEmpty)
        XCTAssertTrue(e.candidates(forPinyin: "ni3").isEmpty)
        XCTAssertEqual(e.sentences(forPinyin: "nihao").first?.text, "你好")
    }

    // MARK: - 拼音组合选择（九宫格左侧栏）

    func testReadingsListEverySpellingOfOneSyllable() {
        let e = readingEngine
        XCTAssertEqual(e.pinyinReadings(forDigits: "68"), ["mu", "nu", "nv", "ou"])
        // A run without a valid syllable still has the old fallback reading.
        XCTAssertEqual(e.pinyinReadings(forDigits: "999"), ["www"])
        XCTAssertTrue(e.pinyinReadings(forDigits: "1").isEmpty)
    }

    func testReadingsSplitMultiSyllableRunsAndHonourBreaks() {
        let e = readingEngine
        XCTAssertTrue(e.pinyinReadings(forDigits: "64426").contains("ni'hao"))
        let readings = e.pinyinReadings(forDigits: "9426")
        XCTAssertEqual(readings, ["xian", "xi'an"])
        XCTAssertEqual(e.pinyinReadings(forDigits: "9426", breaks: [2]), ["xi'an"])
    }

    func testReadingPathsListTokenSegmentations() {
        let e = readingEngine
        XCTAssertEqual(e.readingPaths(forDigits: "68"), [["mu"], ["nu"], ["nv"], ["ou"]])
        XCTAssertEqual(e.readingPaths(forDigits: "9426"), [["xian"], ["xi", "an"]])
        XCTAssertEqual(e.readingPaths(forDigits: "9426", breaks: [2]), [["xi", "an"]])
        // A run with no full syllable segmentation has no paths: the
        // raw-letter fallback (999 → www) is filtered out.
        XCTAssertEqual(e.readingPaths(forDigits: "999"), [])
        XCTAssertTrue(e.readingPaths(forDigits: "1").isEmpty)
    }

    func testReadingOptionsOfferNextSyllableByFrequency() {
        let e = readingEngine
        XCTAssertEqual(e.readingOptions(forDigits: "68"), ["nv", "mu", "nu", "ou"])
        XCTAssertEqual(e.readingOptions(forDigits: "68", pinned: ["nv"]), [])
        XCTAssertEqual(e.readingOptions(forDigits: "9426"), ["xi", "xian"])
        XCTAssertEqual(e.readingOptions(forDigits: "9426", pinned: ["xi"]), ["an"])
        XCTAssertEqual(e.readingOptions(forDigits: "9426", pinned: ["xi", "an"]), [])
        XCTAssertEqual(e.readingOptions(forDigits: "999"), [])
    }

    func testReadingFilterKeepsOnlyThatPinyinsWords() {
        let e = readingEngine
        XCTAssertEqual(e.candidates(for: "68", reading: "ou").map(\.text), ["欧", "偶"])
        XCTAssertEqual(e.candidates(for: "68", reading: "mu").map(\.text), ["木", "母"])
        XCTAssertEqual(e.candidates(for: "68", reading: "nv").map(\.text), ["女"])
        XCTAssertTrue(e.candidates(for: "68", reading: "nv").allSatisfy { $0.pinyin == "nv" })
        // Mixed candidates before a reading is picked still carry every reading.
        let mixed = Set(e.candidates(for: "68", limit: 24).map(\.text))
        XCTAssertTrue(mixed.isSuperset(of: ["女", "木", "欧"]))
        XCTAssertEqual(e.candidates(for: "9426", reading: "xi'an").map(\.text), ["西安"])
        XCTAssertEqual(e.candidates(for: "9426", reading: "xian").map(\.text), ["先"])
    }

    // MARK: - 显式分词（分词键）

    func testExplicitBreaksForceSyllableBoundaries() {
        let e = T9Engine(dictionary: [
            "94\t西\t40000\txi",
            "26\t安\t40000\tan",
            "9426\t先\t30000\txian",
            "9426\t西安\t25000\txi an",
            "326\t反\t40000\tfan",
            "426\t感\t40000\tgan",
            "326426\t方案\t74533\tfang an",
            "326426\t反感\t63238\tfan gan",
        ].joined(separator: "\n"))

        // No divider: the whole-word reading wins and 先 is first.
        XCTAssertEqual(e.pinyin(forDigits: "9426"), "xian")
        XCTAssertEqual(e.candidates(for: "9426").first?.text, "先")

        // Divider after 94: only readings whose syllables break there remain.
        XCTAssertEqual(e.pinyin(forDigits: "9426", breaks: [2]), "xi'an")
        XCTAssertEqual(e.candidates(for: "9426", breaks: [2]).map(\.text), ["西安"])
        XCTAssertEqual(e.pinyin(forDigits: "94", breaks: [2]), "xi'")
        XCTAssertTrue(e.candidates(for: "94", breaks: [2]).map(\.text).contains("西安"))
        XCTAssertFalse(e.candidates(for: "94", breaks: [2]).map(\.text).contains("先"))
        XCTAssertTrue(e.candidates(for: "9426", breaks: [3]).isEmpty)

        // 326'426: fan + gan (反感) instead of fang + an (方案).
        XCTAssertEqual(e.pinyin(forDigits: "326426", breaks: [3]), "fan'gan")
        XCTAssertEqual(e.candidates(for: "326426", breaks: [3]).map(\.text), ["反感"])
        XCTAssertEqual(e.candidates(for: "326426").first?.text, "方案")
    }

    func testPinyin26LayoutIsBuiltInAndUsable() {
        let layout = KeyboardLayout.pinyin26
        XCTAssertEqual(layout.id, KeyboardLayout.pinyin26ID)
        XCTAssertEqual(layout.name, "26键拼音")
        XCTAssertTrue(KeyboardLayout.builtIns.contains(layout))
        XCTAssertEqual(layout.problems, [])
        let ids = Set(layout.rows.joined().map(\.action.legacyID))
        for letter in "ABCDEFGHIJKLMNOPQRSTUVWXYZ" {
            XCTAssertTrue(ids.contains(String(letter)), "missing \(letter)")
        }
        for key in ["Space", "Backspace", "Return", "LangSwitch", "NumberPage"] {
            XCTAssertTrue(ids.contains(key), "missing \(key)")
        }
    }
}
