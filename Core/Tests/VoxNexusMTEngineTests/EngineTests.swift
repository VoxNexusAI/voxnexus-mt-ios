import Foundation
import XCTest
import VoxNexusMTCore
@testable import VoxNexusMTEngine

/// The engine with a real model: VOXNEXUS_MT_MODEL=<model.gguf>; skipped without it. With
/// VOXNEXUS_MT_RESULTS=<file.jsonl> the results of tools/cases.tsv are written there, one JSON object per case.
final class EngineTests: XCTestCase {
    private static var shared: Translator?

    private func translator() throws -> Translator {
        if let t = Self.shared { return t }
        guard let path = ProcessInfo.processInfo.environment["VOXNEXUS_MT_MODEL"], !path.isEmpty else {
            throw XCTSkip("set VOXNEXUS_MT_MODEL to a model file")
        }
        let backend = try Translator.engine.sync { try NativeEngine().open(modelPath: path) }
        let t = Translator(backend: backend)
        Self.shared = t
        return t
    }

    func testLoadsTheModelAndItsLanguages() throws {
        let tr = try translator()
        XCTAssertTrue(tr.languages.contains("en"))
        XCTAssertTrue(tr.languages.contains("zh-Hans"))
        XCTAssertEqual("0.1.0", NativeEngine().version)
    }

    func testTranslates() async throws {
        let r = try await translator().translate("Good morning, everyone.", source: "en", target: "zh-Hans")
        XCTAssertNil(r.failure)
        XCTAssertFalse(r.text.isEmpty)
        XCTAssertGreaterThan(r.outputTokens, 0)
    }

    func testUnsupportedLanguageFails() async throws {
        let r = try await translator().translate("Hello.", source: "en", target: "xx")
        XCTAssertEqual(Status.language, r.failure?.status)
    }

    func testCancelStopsAndKeepsThePartialText() async throws {
        let tr = try translator()
        let long = String(repeating: "This is a sentence that takes a while to translate. ", count: 6)
        let r = try await tr.translate(long, source: "en", target: "zh-Hans") { partial in
            if partial.count > 3 { tr.cancel() }
        }
        XCTAssertTrue(r.cancelled)
        XCTAssertFalse(r.text.isEmpty)
    }

    func testOpeningAMissingFileFails() throws {
        XCTAssertThrowsError(try NativeEngine().open(modelPath: "/nonexistent/model.gguf")) { error in
            XCTAssertEqual(Status.modelLoad, (error as? VoxNexusMtError)?.status)
        }
    }

    /// The cases of tools/cases.tsv, as the Android app's test hook runs them.
    func testCases() async throws {
        let tr = try translator()
        // Core/Tests/VoxNexusMTEngineTests/EngineTests.swift -> tools/cases.tsv
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let file = root.appendingPathComponent("tools/cases.tsv")
        let cases = TestCases.parse(try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n"))
        XCTAssertEqual(14, cases.count)
        var lines: [String] = []
        for c in cases {
            let canceller = c.cancelAfterMs.map { ms in
                Task {
                    try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
                    if !Task.isCancelled { tr.cancel() }
                }
            }
            let r = try await tr.translate(c.text, source: c.source, target: c.target)
            canceller?.cancel()
            XCTAssertNil(r.failure, c.id)
            if let ms = c.cancelAfterMs {
                // a fast machine may finish before the cancel; testCancelStopsAndKeepsThePartialText covers it
                if r.wallMs > Double(ms + 200) { XCTAssertTrue(r.cancelled, c.id) }
            } else {
                XCTAssertFalse(r.cancelled, c.id)
            }
            var json: [String: Any] = [
                "id": c.id, "source": c.source, "target": c.target, "text": r.text, "cancelled": r.cancelled,
                "truncated": r.truncated, "input_tokens": r.inputTokens, "output_tokens": r.outputTokens,
                "encode_ms": r.encodeMs, "first_token_ms": r.firstTokenMs, "decode_ms": r.decodeMs,
                "wall_ms": r.wallMs, "tok_s": r.tokensPerSecond,
            ]
            if let f = r.failure { json["error"] = f.message }
            let data = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
            lines.append(String(decoding: data, as: UTF8.self))
        }
        if let out = ProcessInfo.processInfo.environment["VOXNEXUS_MT_RESULTS"], !out.isEmpty {
            try (lines.joined(separator: "\n") + "\n").write(toFile: out, atomically: true, encoding: .utf8)
        }
    }
}
