import XCTest
@testable import AllyKeyboardCore

final class T9UserLexiconTests: XCTestCase {

    private let day: TimeInterval = 24 * 60 * 60

    func testOnePickLiftsAWordAboveTheDictionary() {
        var lexicon = T9UserLexicon()
        lexicon.record("经济", digits: "54649443")
        let boosts = lexicon.boosts()
        XCTAssertEqual(boosts["经济"], Int(T9UserLexicon.boostPerPick))
    }

    func testRepeatedPicksRaiseTheBoostUpToTheCeiling() {
        var lexicon = T9UserLexicon()
        for _ in 0..<50 { lexicon.record("经济", digits: "54649443") }
        XCTAssertEqual(lexicon.boosts()["经济"], T9UserLexicon.boostCeiling)
    }

    func testScoreHalvesWithIdleness() {
        var lexicon = T9UserLexicon()
        let now = Date()
        // One pick: well under the ceiling, so the boost tracks the score.
        lexicon.record("经济", digits: "546", at: now)
        let fresh = lexicon.boosts(at: now)["经济"]!
        let later = lexicon.boosts(at: now.addingTimeInterval(T9UserLexicon.halfLife))["经济"]!
        XCTAssertLessThan(later, fresh)
        XCTAssertEqual(Double(later), Double(fresh) / 2, accuracy: 1)
    }

    func testFadedWordsAreForgotten() {
        var lexicon = T9UserLexicon()
        let now = Date()
        lexicon.record("经济", digits: "546", at: now)
        // A single pick, years later.
        let far = now.addingTimeInterval(365 * 10 * day)
        XCTAssertTrue(lexicon.boosts(at: far).isEmpty)
        lexicon.forgetFaded(at: far)
        XCTAssertTrue(lexicon.allWords(at: far).isEmpty)
    }

    func testWordsForDigitsAreTheOnesTypedWithThem() {
        var lexicon = T9UserLexicon()
        lexicon.record("经济", digits: "54649443")
        lexicon.record("进", digits: "546")
        XCTAssertEqual(lexicon.words(forDigits: "546"), ["进"])
        XCTAssertEqual(lexicon.words(forDigits: "54649443"), ["经济"])
    }

    func testEmptyInputIsNotRecorded() {
        var lexicon = T9UserLexicon()
        lexicon.record("", digits: "546")
        lexicon.record("经济", digits: "")
        XCTAssertTrue(lexicon.allWords().isEmpty)
    }

    func testSurvivesAJSONRoundTrip() throws {
        var lexicon = T9UserLexicon()
        lexicon.record("经济", digits: "54649443")
        let data = try JSONEncoder().encode(lexicon)
        XCTAssertEqual(try JSONDecoder().decode(T9UserLexicon.self, from: data), lexicon)
    }

    func testStoreSavesAndLoads() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("t9lexicon-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = T9UserLexiconStore(fileURL: url)
        var lexicon = T9UserLexicon()
        lexicon.record("经济", digits: "54649443")
        store.save(lexicon)
        XCTAssertEqual(store.load(), lexicon)
    }

    func testStoreStartsEmptyWithoutAFile() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("t9lexicon-missing-\(UUID().uuidString).json")
        XCTAssertEqual(T9UserLexiconStore(fileURL: url).load(), T9UserLexicon())
    }

    func testUnreadableFileIsMovedAsideNotOverwritten() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("t9lexicon-bad-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try "{ not json".write(to: url, atomically: true, encoding: .utf8)
        let store = T9UserLexiconStore(fileURL: url)
        XCTAssertEqual(store.load(), T9UserLexicon())
        let aside = url.deletingPathExtension().appendingPathExtension("unreadable.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: aside.path))
        try? FileManager.default.removeItem(at: aside)
    }
}

final class T9TraditionalTests: XCTestCase {

    private let mapping = """
    # 简→繁
    ...
    万\t萬
    与\t與
    们\t們
    经\t經
    济\t濟
    干\t幹
    奇迹\t奇蹟
    """

    private var converter: T9Traditional { T9Traditional(mapping: mapping) }

    func testCharactersAreConvertedOneByOne() {
        XCTAssertEqual(converter.convert("经济"), "經濟")
        XCTAssertEqual(converter.convert("我们"), "我們")
    }

    func testPhraseInTheTableWinsOverTheCharacters() {
        // 奇迹 is 奇 + 迹, but the whole word is 奇蹟.
        XCTAssertEqual(converter.convert("奇迹"), "奇蹟")
    }

    func testUnknownCharactersAreLeftAlone() {
        XCTAssertEqual(converter.convert("你好"), "你好")
        XCTAssertEqual(converter.convert(""), "")
    }

    func testEmptyConverterChangesNothing() {
        let none = T9Traditional(characters: [:], phrases: [:])
        XCTAssertTrue(none.isEmpty)
        XCTAssertEqual(none.convert("经济"), "经济")
    }

    func testBundledMappingConvertsCommonWords() {
        let shared = T9Traditional.shared
        XCTAssertFalse(shared.isEmpty)
        XCTAssertEqual(shared.convert("我们"), "我們")
        XCTAssertEqual(shared.convert("经济"), "經濟")
        XCTAssertEqual(shared.convert("输入法"), "輸入法")
    }
}
