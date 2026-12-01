import Foundation
import XCTest
@testable import VoxNexusMTCore

final class SegmenterTests: XCTestCase {
    func testSplitsSentences() {
        XCTAssertEqual(["Hello there.", "How are you?"], Segmenter.sentences("Hello there. How are you?", language: "en"))
    }

    func testSplitsChineseSentences() {
        XCTAssertEqual(["\u{4f60}\u{597d}\u{3002}", "\u{518d}\u{89c1}\u{3002}"],
                       Segmenter.sentences("\u{4f60}\u{597d}\u{3002}\u{518d}\u{89c1}\u{3002}", language: "zh-Hans"))
    }

    func testKeepsTextWithoutSentenceEnd() {
        XCTAssertEqual(["no full stop"], Segmenter.sentences("no full stop", language: "en"))
    }

    func testChunksAtSpaces() {
        XCTAssertEqual(["aaaa bbbb", "cccc dddd"], Segmenter.chunks("aaaa bbbb cccc dddd", maxChars: 10))
    }

    func testChunksTextWithoutSpacesAtTheLimit() {
        let chunks = Segmenter.chunks(String(repeating: "a", count: 25), maxChars: 10)
        XCTAssertEqual([10, 10, 5], chunks.map(\.count))
    }

    func testJoinsWithoutSpacesOnlyForScriptsWithoutThem() {
        XCTAssertEqual("", Segmenter.joiner("zh-Hant"))
        XCTAssertEqual("", Segmenter.joiner("ja"))
        XCTAssertEqual(" ", Segmenter.joiner("ko"))
        XCTAssertEqual(" ", Segmenter.joiner("en"))
    }

    func testSplitsLinesLikeTheAndroidApp() {
        XCTAssertEqual(["ab", "", "cd", ""], Translator.lines("ab\r\n\ncd\n"))
        XCTAssertEqual(["a", "b"], Translator.lines("a\rb"))
        XCTAssertEqual([""], Translator.lines(""))
    }
}

final class LanguagePairTests: XCTestCase {
    private let pair = LanguagePair("zh-Hans", "en")

    func testPicksASide() {
        XCTAssertEqual(LanguagePair("ja", "en"), pair.pick(.source, "ja"))
        XCTAssertEqual(LanguagePair("zh-Hans", "ja"), pair.pick(.target, "ja"))
    }

    func testPickingTheOtherSidesLanguageSwaps() {
        XCTAssertEqual(LanguagePair("en", "zh-Hans"), pair.pick(.source, "en"))
        XCTAssertEqual(LanguagePair("en", "zh-Hans"), pair.pick(.target, "zh-Hans"))
    }

    func testFallsBackToASupportedPair() {
        XCTAssertEqual(pair, pair.supported(by: ["en", "zh-Hans", "ja"]))
        XCTAssertEqual(LanguagePair.default, LanguagePair("xx", "en").supported(by: ["en", "zh-Hans"]))
        XCTAssertEqual(LanguagePair("de", "fr"), LanguagePair("xx", "yy").supported(by: ["de", "fr"]))
        XCTAssertEqual(LanguagePair("xx", "yy"), LanguagePair("xx", "yy").supported(by: []))
    }
}

final class TestCasesTests: XCTestCase {
    func testParsesCases() {
        let cases = TestCases.parse([
            "# id\tsource\ttarget\ttext",
            "",
            "a\ten\tzh-Hans\tHello",
            "b\ten\tja\tOne\\nTwo\t300",
            "broken\ten",
        ])
        XCTAssertEqual(2, cases.count)
        XCTAssertEqual(TestCase(id: "a", source: "en", target: "zh-Hans", text: "Hello"), cases[0])
        XCTAssertEqual("One\nTwo", cases[1].text)
        XCTAssertEqual(300, cases[1].cancelAfterMs)
        XCTAssertNil(cases[0].cancelAfterMs)
    }
}

final class StatsTests: XCTestCase {
    private let strings = StatsStrings(stopped: "Stopped", truncated: "Limit", encode: "encode %lld ms",
                                       firstToken: "first %lld ms", speed: "%@ tok/s", total: "%@ s", separator: " | ")
    private let r = Translation(text: "x", cancelled: false, truncated: false, inputTokens: 10, outputTokens: 20,
                                encodeMs: 26.4, firstTokenMs: 32.9, decodeMs: 100, wallMs: 123)

    func testFormatsTheStatsLine() {
        XCTAssertEqual("encode 26 ms | first 32 ms | 200 tok/s | 0.12 s", Stats.format(r, strings))
    }

    func testAStoppedTranslationOnlyShowsItsTime() {
        var stopped = r
        stopped.cancelled = true
        XCTAssertEqual("Stopped | 0.12 s", Stats.format(stopped, strings))
    }

    func testMarksTruncation() {
        var truncated = r
        truncated.truncated = true
        XCTAssertTrue(Stats.format(truncated, strings).hasPrefix("Limit | "))
    }

    func testFillsTemplates() {
        XCTAssertEqual("Text \u{b7} English", Template.fill("Text \u{b7} %1$@", ["English"]))
        XCTAssertEqual("Preparing 5%", Template.fill("Preparing %1$lld%%", ["5"]))
        XCTAssertEqual("b a", Template.fill("%2$@ %1$@", ["a", "b"]))
        XCTAssertEqual("12 characters", Template.fill("%lld characters", ["12"]))
    }
}

final class LanguagesTests: XCTestCase {
    private let english = Locale(identifier: "en")

    func testShortChineseNamesInEnglishAndChinese() {
        XCTAssertEqual("Chinese (Simplified)", Languages.localName("zh-Hans", ui: english))
        XCTAssertEqual("\u{7e41}\u{4f53}\u{4e2d}\u{6587}", Languages.localName("zh-Hant", ui: Locale(identifier: "zh_CN")))
        XCTAssertEqual("\u{7b80}\u{4f53}\u{4e2d}\u{6587}", Languages.nativeName("zh-Hans"))
        XCTAssertEqual("\u{7e41}\u{9ad4}\u{4e2d}\u{6587}", Languages.nativeName("zh-Hant"))
    }

    func testTraditionalChineseUi() {
        for id in ["zh_TW", "zh-HK", "zh-Hant-CN", "zh-Hant"] {
            let ui = Locale(identifier: id)
            XCTAssertTrue(Languages.isTraditional(ui), id)
            XCTAssertEqual("\u{7c21}\u{9ad4}\u{4e2d}\u{6587}", Languages.localName("zh-Hans", ui: ui))
            XCTAssertEqual("\u{7e41}\u{9ad4}\u{4e2d}\u{6587}", Languages.localName("zh-Hant", ui: ui))
        }
        XCTAssertFalse(Languages.isTraditional(Locale(identifier: "zh_CN")))
        XCTAssertFalse(Languages.isTraditional(Locale(identifier: "zh-Hans-TW")))
        XCTAssertFalse(Languages.isTraditional(Locale(identifier: "zh")))
    }

    func testSystemNamesForOtherUiLanguages() {
        XCTAssertNotEqual("Chinese (Simplified)", Languages.localName("zh-Hans", ui: Locale(identifier: "fr")))
        XCTAssertEqual("Japanese", Languages.localName("ja", ui: english))
    }

    func testSearchMatchesCodesAndNames() {
        XCTAssertTrue(Languages.matches("ja", query: "japan", ui: english))
        XCTAssertTrue(Languages.matches("ja", query: "ja", ui: english))
        XCTAssertFalse(Languages.matches("ja", query: "korean", ui: english))
    }

    func testSortsByLocalName() {
        XCTAssertEqual(["en", "de", "ja"], Languages.sorted(["ja", "de", "en"], ui: english))  // English, German, Japanese
    }
}

final class MessagesTests: XCTestCase {
    func testMapsModelErrors() {
        XCTAssertEqual(UiText("error_space", ["65"]), Messages.model(ModelError(.notEnoughSpace, bytes: 64 << 20 | 1)))
        XCTAssertEqual(UiText("error_not_gguf"), Messages.model(ModelError(.notGGUF)))
        XCTAssertEqual("error_unsupported",
                       Messages.model(VoxNexusMtError(status: Status.modelUnsupported, message: "arch")).key)
        XCTAssertEqual("error_load", Messages.model(VoxNexusMtError(status: Status.modelLoad, message: "x")).key)
    }

    func testMapsTranslationErrors() {
        XCTAssertEqual(UiText("error_language"), Messages.translation(VoxNexusMtError(status: Status.language, message: "")))
        XCTAssertEqual(UiText("error_too_long"),
                       Messages.translation(VoxNexusMtError(status: Status.inputTooLong, message: "")))
        XCTAssertEqual(UiText("error_inference", ["boom"]),
                       Messages.translation(VoxNexusMtError(status: Status.inference, message: "boom")))
    }
}
