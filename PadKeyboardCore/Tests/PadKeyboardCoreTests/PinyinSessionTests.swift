import XCTest
@testable import PadKeyboardCore

/// The 26-key pinyin session: letters in, Chinese candidates out, and the
/// typed letters always kept for the strip's caption.
final class PinyinSessionTests: XCTestCase {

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
        "2\t啊\t50000\ta",
        "64\t你\t90000\tni",
        "64426\t你好\t70000\tni hao",
        "96\t我\t95000\two",
        "96636\t我们\t80000\two men",
        "546\t进\t60000\tjin",
        "54649443\t经济\t85000\tjing ji",
        "6442662\t你好吗\t60000\tni hao ma",
    ].joined(separator: "\n")

    private func makeSession(_ options: T9Session.Options = T9Session.Options(),
                             sink: Sink = Sink()) -> (PinyinSession, Sink) {
        let session = PinyinSession(sink: sink,
                                    engine: T9Engine(dictionary: sample),
                                    traditional: T9Traditional(mapping: ""))
        session.options = { options }
        return (session, sink)
    }

    private func type(_ letters: String, into session: PinyinSession) {
        for ch in letters { session.handle(.letter(ch)) }
    }

    func testLettersOfferCandidatesAndKeepTheTypedPinyin() {
        let (session, _) = makeSession()
        XCTAssertEqual(session.offer(), .none)
        type("nihao", into: session)
        XCTAssertTrue(session.isComposing)
        let offer = session.offer()
        XCTAssertEqual(offer.pinyin, "nihao")
        XCTAssertEqual(offer.letters, "nihao")
        XCTAssertEqual(offer.candidates.first?.text, "你好")
    }

    func testGarbageLettersStillShowTheTypedPinyin() {
        let (session, _) = makeSession()
        type("zzzz", into: session)
        let offer = session.offer()
        XCTAssertEqual(offer.pinyin, "zzzz")
        XCTAssertTrue(offer.candidates.isEmpty)
    }

    func testPrefixMatchesLongerWords() {
        let (session, _) = makeSession()
        type("nih", into: session)
        let texts = session.offer().candidates.map(\.text)
        XCTAssertTrue(texts.contains("你好"))
    }

    func testSpaceCommitsFirstCandidate() {
        let (session, sink) = makeSession()
        type("nihao", into: session)
        XCTAssertEqual(session.handle(.space), .handled)
        XCTAssertEqual(sink.text, "你好")
        XCTAssertFalse(session.isComposing)
    }

    func testBackspaceAndClear() {
        let (session, sink) = makeSession()
        type("nihao", into: session)
        session.handle(.backspace)
        XCTAssertEqual(session.offer().pinyin, "niha")
        session.handle(.clear)
        XCTAssertFalse(session.isComposing)
        XCTAssertEqual(sink.text, "")
    }

    func testPickingCandidateTypesItAndLearns() {
        let (session, sink) = makeSession()
        var learned = 0
        session.onLearned = { learned += 1 }
        type("nihao", into: session)
        guard let candidate = session.offer().candidates.first(where: { $0.text == "你好" }) else {
            return XCTFail("missing 你好")
        }
        session.pick(candidate)
        XCTAssertEqual(sink.text, "你好")
        XCTAssertEqual(learned, 1)
        XCTAssertFalse(session.isComposing)
    }

    func testPunctuationCommitsThenTypesItself() {
        let (session, sink) = makeSession()
        type("nihao", into: session)
        XCTAssertEqual(session.handle(.commitThen("，")), .handled)
        XCTAssertEqual(sink.text, "你好，")
    }

    func testSentenceOfferedForLongRun() {
        let (session, _) = makeSession()
        type("nihaoma", into: session)
        XCTAssertEqual(session.offer().candidates.first?.text, "你好吗")
    }

    func testSpaceWithNothingTypedIsLeftToKeyboard() {
        let (session, sink) = makeSession()
        XCTAssertEqual(session.handle(.space), .nothingToCommit)
        XCTAssertEqual(sink.text, "")
    }

    func testCandidateLimitIsHonoured() {
        let (session, _) = makeSession(T9Session.Options(candidateLimit: 1))
        type("ni", into: session)
        XCTAssertLessThanOrEqual(session.offer().candidates.count, 1)
    }
}
