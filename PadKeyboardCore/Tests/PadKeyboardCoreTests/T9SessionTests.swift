import XCTest
@testable import PadKeyboardCore

/// The 九宫格 session, driven the way the layout drives it: keys in, text out.
final class T9SessionTests: XCTestCase {

    /// Keeps what the session typed, as the app being typed into would.
    private final class Sink: KeyEventSink {
        var text = ""
        var backspaces = 0
        func sendBackspace() {
            backspaces += 1
            if !text.isEmpty { text.removeLast() }
        }
        func sendText(_ s: String) { text += s }
    }

    private let sample = [
        "64\t你\t90000\tni",
        "64426\t你好\t70000\tni hao",
        "96\t我\t95000\two",
        "96636\t我们\t80000\two men",
        "9426\t先\t30000\txian",
        "9426\t西安\t25000\txi an",
        "94\t西\t40000\txi",
        "26\t安\t40000\tan",
        "326\t反\t40000\tfan",
        "426\t感\t40000\tgan",
        "326426\t方案\t74533\tfang an",
        "326426\t反感\t63238\tfan gan",
        "9246\t在哦\t20000\tzai o",
        "546\t进\t60000\tjin",
        "54649443\t经济\t85000\tjing ji",
    ].joined(separator: "\n")

    /// 拼音组合选择用例专用的 68 同码字，避免改动共享样例影响既有用例。
    private var readingSample: String {
        [sample, "68\t女\t90000\tnv",
         "68\t木\t80000\tmu",
         "68\t母\t70000\tmu",
         "68\t怒\t60000\tnu",
         "68\t欧\t50000\tou",
         "68\t偶\t40000\tou",
         "426\t好\t85000\thao"].joined(separator: "\n")
    }

    private func makeSession(_ options: T9Session.Options = T9Session.Options(),
                             sink: Sink = Sink()) -> (T9Session, Sink) {
        makeSession(options, sink: sink, dictionary: sample)
    }

    private func makeReadingSession(_ options: T9Session.Options = T9Session.Options(),
                                    sink: Sink = Sink()) -> (T9Session, Sink) {
        makeSession(options, sink: sink, dictionary: readingSample)
    }

    private func makeSession(_ options: T9Session.Options, sink: Sink,
                             dictionary: String) -> (T9Session, Sink) {
        let session = T9Session(sink: sink,
                                engine: T9Engine(dictionary: dictionary),
                                traditional: T9Traditional(mapping: ""))
        session.options = { options }
        return (session, sink)
    }

    // MARK: - Composing

    func testDigitsOfferCandidates() {
        let (session, _) = makeSession()
        XCTAssertFalse(session.isComposing)
        XCTAssertEqual(session.offer(), .none)

        session.handle(.digit("6"))
        session.handle(.digit("4"))
        XCTAssertTrue(session.isComposing)
        let offer = session.offer()
        XCTAssertEqual(offer.digits, "64")
        XCTAssertEqual(offer.candidates.first?.text, "你")
        XCTAssertEqual(offer.pinyin, "ni")
    }

    func testSpaceCommitsTheFirstCandidate() {
        let (session, sink) = makeSession()
        session.handle(.digit("6"))
        session.handle(.digit("4"))
        XCTAssertEqual(session.handle(.space), .handled)
        XCTAssertEqual(sink.text, "你")
        XCTAssertFalse(session.isComposing)
        XCTAssertEqual(session.offer(), .none)
    }

    func testSpaceWithNothingTypedIsLeftToTheKeyboard() {
        let (session, sink) = makeSession()
        XCTAssertEqual(session.handle(.space), .nothingToCommit)
        XCTAssertEqual(sink.text, "")
    }

    func testBackspaceTakesBackOneDigit() {
        let (session, _) = makeSession()
        session.handle(.digit("6"))
        session.handle(.digit("4"))
        XCTAssertEqual(session.handle(.backspace), .handled)
        XCTAssertEqual(session.offer().digits, "6")
        session.handle(.backspace)
        XCTAssertEqual(session.handle(.backspace), .nothingToCommit)
        XCTAssertFalse(session.isComposing)
    }

    func testClearDropsTheCompositionWithoutTyping() {
        let (session, sink) = makeSession()
        session.handle(.digit("6"))
        session.handle(.digit("4"))
        XCTAssertEqual(session.handle(.clear), .handled)
        XCTAssertEqual(sink.text, "")
        XCTAssertFalse(session.isComposing)
    }

    func testReturnCommitsAndPassesThrough() {
        let (session, sink) = makeSession()
        session.handle(.digit("6"))
        session.handle(.digit("4"))
        XCTAssertEqual(session.handle(.commitAndPass), .committedThenPass)
        XCTAssertEqual(sink.text, "你")
        // With nothing composed, Return is simply the keyboard's.
        XCTAssertEqual(session.handle(.commitAndPass), .nothingToCommit)
    }

    func testPunctuationCommitsThenTypesItself() {
        let (session, sink) = makeSession()
        session.handle(.digit("6"))
        session.handle(.digit("4"))
        XCTAssertEqual(session.handle(.commitThen("，")), .handled)
        XCTAssertEqual(sink.text, "你，")
        // With nothing composed, only the punctuation is typed.
        XCTAssertEqual(session.handle(.commitThen("。")), .handled)
        XCTAssertEqual(sink.text, "你，。")
    }

    func testDigitKeysOutsideThePadAreNotForTheSession() {
        let (session, _) = makeSession()
        XCTAssertEqual(session.handle(.digit("1")), .passThrough)
        XCTAssertEqual(session.handle(.digit("0")), .passThrough)
        XCTAssertFalse(session.isComposing)
    }

    func testPickingACandidateTypesItAndStartsOver() {
        let (session, sink) = makeSession()
        session.handle(.digit("6"))
        session.handle(.digit("4"))
        let second = session.offer().candidates[1]
        session.pick(second)
        XCTAssertEqual(sink.text, second.text)
        XCTAssertFalse(session.isComposing)
    }

    func testUnreadableDigitsCommitNothing() {
        let (session, sink) = makeSession()
        session.handle(.digit("2"))
        session.handle(.digit("2"))
        session.handle(.space)
        XCTAssertEqual(sink.text, "")
        XCTAssertFalse(session.isComposing)
    }

    // MARK: - 真实词候选（不再合成整句）

    func testLongRunDoesNotFabricateSentence() {
        // The old 整句 DP built 我们你好 from single-character weights; only
        // real dictionary words are offered now, so no synthetic sentence
        // should appear ahead of (or instead of) dictionary candidates.
        let (session, _) = makeSession()
        for d in "9663664426" { session.handle(.digit(d)) }
        let offer = session.offer()
        XCTAssertFalse(offer.candidates.contains { $0.text == "我们你好" })
    }

    // Bundled dictionary: the first candidate for ni hao / hao de / mei wen ti
    // must be the real word, never a character-by-character guess.
    func testBundledDictionaryFirstCandidatesAreRealWords() {
        let engine = T9Engine.shared
        XCTAssertEqual(engine.candidates(for: "64426").first?.text, "你好")
        XCTAssertEqual(engine.candidates(for: "42633").first?.text, "好的")
        XCTAssertEqual(engine.candidates(for: "63493684").first?.text, "没问题")
    }

    // MARK: - Learning

    func testPickedWordsComeFirstNextTime() {
        let (session, _) = makeSession()
        // 546 offers 进 first; pick 经济 instead.
        for d in "546" { session.handle(.digit(d)) }
        let economy = session.offer().candidates.first { $0.text == "经济" }
        XCTAssertNotNil(economy)
        session.pick(economy!)
        for d in "546" { session.handle(.digit(d)) }
        XCTAssertEqual(session.offer().candidates.first?.text, "经济")
    }

    func testLearningCanBeTurnedOff() {
        var options = T9Session.Options()
        options.learns = false
        let (session, _) = makeSession(options)
        for d in "546" { session.handle(.digit(d)) }
        session.pick(session.offer().candidates.first { $0.text == "经济" }!)
        for d in "546" { session.handle(.digit(d)) }
        XCTAssertEqual(session.offer().candidates.first?.text, "进")
    }

    func testLearnedWordsAreToldToBeSaved() {
        let (session, _) = makeSession()
        var saved = 0
        session.onLearned = { saved += 1 }
        session.handle(.digit("6"))
        session.handle(.digit("4"))
        session.handle(.space)
        XCTAssertEqual(saved, 1)
    }

    // MARK: - Traditional output

    func testTraditionalOutputConvertsCandidates() {
        var options = T9Session.Options()
        options.traditional = true
        let sink = Sink()
        let session = T9Session(sink: sink,
                                engine: T9Engine(dictionary: "96636\t我们\t80000\two men"),
                                traditional: T9Traditional(mapping: "...\n我\t我\n们\t們"))
        session.options = { options }
        for d in "96636" { session.handle(.digit(d)) }
        XCTAssertEqual(session.offer().candidates.first?.text, "我們")
        session.handle(.space)
        XCTAssertEqual(sink.text, "我們")
        // Learned under the dictionary's spelling.
        XCTAssertEqual(session.lexicon.allWords(), ["我们"])
    }

    // MARK: - Fuzzy pinyin

    func testFuzzyPinyinIsAppliedToTheOffer() {
        var options = T9Session.Options()
        options.fuzzy = .standard
        let (session, _) = makeSession(options)
        session.handle(.digit("9"))
        session.handle(.digit("6"))
        // 96 is 我 (wo); with z/zh confused it also reads as 中 (zhong).
        let texts = session.offer().candidates.map(\.text)
        XCTAssertTrue(texts.contains("我"))
    }

    // MARK: - 分词键

    func testSegmentDividerSplitsSyllablesAndFiltersCandidates() {
        let (session, _) = makeSession()
        // Idle 分词 does not belong to the session: the key falls through to its
        // normal 符号页 action.
        XCTAssertEqual(session.handle(.segment), .passThrough)

        for d in "9426" { session.handle(.digit(d)) }
        XCTAssertEqual(session.offer().candidates.first?.text, "先")
        session.handle(.clear)

        for d in "94" { session.handle(.digit(d)) }
        XCTAssertEqual(session.handle(.segment), .handled)
        XCTAssertEqual(session.breaks, [2])
        XCTAssertTrue(session.isComposing)
        XCTAssertEqual(session.offer().pinyin, "xi'")

        for d in "26" { session.handle(.digit(d)) }
        let offer = session.offer()
        XCTAssertEqual(offer.digits, "9426")
        XCTAssertEqual(offer.pinyin, "xi'an")
        XCTAssertEqual(offer.candidates.first?.text, "西安")
        XCTAssertFalse(offer.candidates.map(\.text).contains("先"))
    }

    func testSegmentDividerCanSplitLongerPinyin() {
        let (session, _) = makeSession()
        for d in "326" { session.handle(.digit(d)) }
        session.handle(.segment)
        for d in "426" { session.handle(.digit(d)) }
        let offer = session.offer()
        XCTAssertEqual(offer.pinyin, "fan'gan")
        XCTAssertEqual(offer.candidates.first?.text, "反感")
        XCTAssertFalse(offer.candidates.map(\.text).contains("方案"))
    }

    func testSegmentDividerIsIdempotentAndBackspaceTakesItBack() {
        let (session, _) = makeSession()
        for d in "94" { session.handle(.digit(d)) }
        session.handle(.segment)
        session.handle(.segment)
        XCTAssertEqual(session.breaks, [2])
        XCTAssertEqual(session.offer().pinyin, "xi'")

        // Backspace takes the divider back before taking the digit.
        XCTAssertEqual(session.handle(.backspace), .handled)
        XCTAssertEqual(session.digits, "94")
        XCTAssertTrue(session.breaks.isEmpty)
        XCTAssertEqual(session.offer().pinyin, "xi")

        session.handle(.segment)
        session.handle(.digit("2"))
        XCTAssertEqual(session.digits, "942")
        XCTAssertEqual(session.breaks, [2])
        // Removing the digit leaves the divider at the new end of the run.
        XCTAssertEqual(session.handle(.backspace), .handled)
        XCTAssertEqual(session.digits, "94")
        XCTAssertEqual(session.breaks, [2])
        // The next backspace removes the divider itself.
        XCTAssertEqual(session.handle(.backspace), .handled)
        XCTAssertEqual(session.digits, "94")
        XCTAssertTrue(session.breaks.isEmpty)
    }

    func testCommitClearsSegmentDividers() {
        let (session, sink) = makeSession()
        for d in "94" { session.handle(.digit(d)) }
        session.handle(.segment)
        for d in "26" { session.handle(.digit(d)) }
        XCTAssertEqual(session.handle(.space), .handled)
        XCTAssertEqual(sink.text, "西安")
        XCTAssertFalse(session.isComposing)
        XCTAssertTrue(session.breaks.isEmpty)
        XCTAssertEqual(session.offer(), .none)
    }

    // MARK: - 拼音组合选择

    func testReadingsOfferNextSyllableAndPinningFilters() {
        let (session, sink) = makeReadingSession()
        session.handle(.digit("6"))
        session.handle(.digit("8"))
        let mixed = session.offer()
        XCTAssertEqual(mixed.readings, ["nv", "mu", "nu", "ou"])
        XCTAssertEqual(mixed.pinnedReadings, [])
        XCTAssertTrue(mixed.candidates.map(\.text).contains("女"))
        XCTAssertTrue(mixed.candidates.map(\.text).contains("欧"))

        XCTAssertTrue(session.selectReading("ou"))
        let chosen = session.offer()
        XCTAssertEqual(chosen.pinnedReadings, ["ou"])
        XCTAssertEqual(chosen.pinyin, "ou")
        XCTAssertEqual(chosen.readings, [])
        XCTAssertEqual(chosen.candidates.map(\.text), ["欧", "偶"])
        XCTAssertTrue(chosen.candidates.allSatisfy { $0.pinyin == "ou" })

        // Space commits the first word of the chosen reading.
        XCTAssertEqual(session.handle(.space), .handled)
        XCTAssertEqual(sink.text, "欧")
        XCTAssertEqual(session.pinnedReadings, [])
        XCTAssertFalse(session.isComposing)
    }

    func testEditingDigitsClearsPinnedReadings() {
        let (session, _) = makeReadingSession()
        session.handle(.digit("6"))
        session.handle(.digit("8"))
        XCTAssertTrue(session.selectReading("ou"))
        XCTAssertEqual(session.pinnedReadings, ["ou"])

        // Typing another digit, backspace, 分词 and 重输 all drop the pin.
        session.handle(.digit("4"))
        XCTAssertEqual(session.pinnedReadings, [])

        session.handle(.backspace)
        XCTAssertTrue(session.selectReading("ou"))
        XCTAssertEqual(session.pinnedReadings, ["ou"])
        session.handle(.backspace)
        XCTAssertEqual(session.pinnedReadings, [])

        session.handle(.segment)
        XCTAssertEqual(session.pinnedReadings, [])

        session.handle(.clear)
        XCTAssertEqual(session.pinnedReadings, [])
        XCTAssertFalse(session.isComposing)
    }

    func testMultiSyllableReadingsArePinnedStepByStep() {
        let (session, sink) = makeReadingSession()
        for d in "64426" { session.handle(.digit(d)) }
        // Nothing is pinned until the user picks: the column offers the first
        // syllable and normal candidates still include 你好.
        let first = session.offer()
        XCTAssertEqual(first.pinnedReadings, [])
        XCTAssertEqual(first.readings, ["ni"])
        XCTAssertEqual(first.pinyin, "ni hao")
        XCTAssertEqual(first.candidates.map(\.text), ["你好"])

        // Picking the first syllable moves the column to the second.
        XCTAssertTrue(session.selectReading("ni"))
        let second = session.offer()
        XCTAssertEqual(second.pinnedReadings, ["ni"])
        XCTAssertEqual(second.readings, ["hao", "gan"])
        XCTAssertEqual(second.pinyin, "ni …")
        XCTAssertEqual(second.candidates.map(\.text), ["你好"])

        // Picking the last syllable completes the reading.
        XCTAssertTrue(session.selectReading("hao"))
        let third = session.offer()
        XCTAssertEqual(third.pinnedReadings, ["ni", "hao"])
        XCTAssertEqual(third.readings, [])
        XCTAssertEqual(third.pinyin, "ni hao")
        XCTAssertEqual(third.candidates.map(\.text), ["你好"])

        XCTAssertEqual(session.handle(.space), .handled)
        XCTAssertEqual(sink.text, "你好")
    }

    func testSelectingANonOfferedReadingIsIgnored() {
        let (session, _) = makeReadingSession()
        session.handle(.digit("6"))
        session.handle(.digit("8"))
        XCTAssertFalse(session.selectReading("hao"))
        XCTAssertEqual(session.pinnedReadings, [])
        XCTAssertEqual(session.offer().readings, ["nv", "mu", "nu", "ou"])
    }

    // MARK: - Candidate count

    func testCandidateLimitIsHonoured() {
        var options = T9Session.Options()
        options.candidateLimit = 2
        let (session, _) = makeSession(options)
        session.handle(.digit("6"))
        XCTAssertLessThanOrEqual(session.offer().candidates.count, 2)
    }
}
