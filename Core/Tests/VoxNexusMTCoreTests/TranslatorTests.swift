import Foundation
import XCTest
@testable import VoxNexusMTCore

/// A backend that "translates" by upper-casing and streams the result one character at a time.
final class FakeBackend: TranslationBackend, @unchecked Sendable {
    private let maxChars: Int
    private let failOn: String?
    var calls: [String] = []
    var onCall: (String) -> Void = { _ in }
    let languages = ["en", "zh-Hans", "ja"]

    init(maxChars: Int = .max, failOn: String? = nil) {
        self.maxChars = maxChars
        self.failOn = failOn
    }

    func translate(_ text: String, source: String, target: String, onPartial: ((String) -> Bool)?) throws -> NativeResult {
        calls.append(text)
        onCall(text)
        if text == failOn { throw VoxNexusMtError(status: Status.inference, message: "boom") }
        if text.count > maxChars { throw VoxNexusMtError(status: Status.inputTooLong, message: "too long") }
        let out = text.uppercased()
        for i in 1...max(out.count, 1) where !out.isEmpty {
            let partial = String(out.prefix(i))
            if onPartial?(partial) == false {
                return NativeResult(text: partial, nInputTokens: text.count, nOutputTokens: i, truncated: false,
                                    cancelled: true, encodeMs: 1, firstTokenMs: 2, decodeMs: 3, totalMs: 4)
            }
        }
        return NativeResult(text: out, nInputTokens: text.count, nOutputTokens: out.count, truncated: false,
                            cancelled: false, encodeMs: 1, firstTokenMs: 2, decodeMs: 10, totalMs: 12)
    }

    func cancel() {}
    func close() {}
}

final class TranslatorTests: XCTestCase {
    private func translator(_ backend: TranslationBackend, maxChars: Int = 200) -> Translator {
        Translator(backend: backend, queue: DispatchQueue(label: "test"), clock: { 0 }, maxChars: maxChars)
    }

    func testKeepsLineBreaksAndBlankLines() async throws {
        let backend = FakeBackend()
        let r = try await translator(backend).translate("ab\r\n\ncd\n", source: "en", target: "ja")
        XCTAssertEqual("AB\n\nCD\n", r.text)
        XCTAssertEqual(["ab", "cd"], backend.calls)
        XCTAssertFalse(r.cancelled)
        XCTAssertNil(r.failure)
    }

    func testPartialsCarryThePreviousLines() async throws {
        let partials = Partials()
        _ = try await translator(FakeBackend()).translate("ab\ncd", source: "en", target: "ja") { partials.add($0) }
        XCTAssertTrue(partials.all.contains("AB\nC"))
        XCTAssertEqual("AB\nCD", partials.all.last)
    }

    func testSumsTheStatsOfAllLines() async throws {
        let r = try await translator(FakeBackend()).translate("ab\ncde", source: "en", target: "ja")
        XCTAssertEqual(5, r.inputTokens)
        XCTAssertEqual(5, r.outputTokens)
        XCTAssertEqual(2.0, r.encodeMs)
        XCTAssertEqual(20.0, r.decodeMs)
        XCTAssertEqual(2.0, r.firstTokenMs)
        XCTAssertEqual(250.0, r.tokensPerSecond, accuracy: 1e-9)
    }

    func testSplitsALineThatIsTooLongIntoSentences() async throws {
        let backend = FakeBackend(maxChars: 12)
        let r = try await translator(backend).translate("One two. Three four.", source: "en", target: "en")
        XCTAssertEqual("ONE TWO. THREE FOUR.", r.text)
        XCTAssertEqual(["One two. Three four.", "One two.", "Three four."], backend.calls)
    }

    func testJoinsSentencesWithoutSpacesForChinese() async throws {
        let r = try await translator(FakeBackend(maxChars: 12)).translate("One two. Three four.", source: "en",
                                                                          target: "zh-Hans")
        XCTAssertEqual("ONE TWO.THREE FOUR.", r.text)
    }

    func testCutsASentenceThatIsStillTooLong() async throws {
        let backend = FakeBackend(maxChars: 10)
        let r = try await translator(backend, maxChars: 10).translate("aaaa bbbb cccc dddd", source: "en", target: "en")
        XCTAssertEqual("AAAA BBBB CCCC DDDD", r.text)
        XCTAssertEqual(["aaaa bbbb cccc dddd", "aaaa bbbb", "cccc dddd"], backend.calls)
    }

    func testKeepsWhatWasTranslatedBeforeAFailure() async throws {
        let r = try await translator(FakeBackend(failOn: "cd")).translate("ab\ncd\nef", source: "en", target: "ja")
        XCTAssertEqual("AB\n", r.text)
        XCTAssertEqual(Status.inference, r.failure?.status)
    }

    func testCancelStopsTheCurrentLineAndSkipsTheRest() async throws {
        let backend = FakeBackend()
        let tr = translator(backend)
        backend.onCall = { if $0 == "abc" { tr.cancel() } }
        let r = try await tr.translate("abc\ndef", source: "en", target: "ja")
        XCTAssertTrue(r.cancelled)
        XCTAssertEqual(["abc"], backend.calls)
        XCTAssertEqual("A", r.text)
    }
}

final class Partials: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []

    func add(_ s: String) {
        lock.lock()
        items.append(s)
        lock.unlock()
    }

    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}
