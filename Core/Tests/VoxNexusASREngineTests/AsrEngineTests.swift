import Foundation
import XCTest
import VoxNexusASREngine
import VoxNexusMTCore

/// The speech path with the real runtime and models: VNMT_ASR_MODELS is a folder with zh/ and en/ (the files of the
/// model zips), VNMT_ASR_WAVS a folder of 16 kHz mono WAV files named zh-*.wav and en-*.wav. Skipped without them.
final class AsrEngineTests: XCTestCase {
    private func setup() throws -> (URL, [URL]) {
        let env = ProcessInfo.processInfo.environment
        guard let models = env["VNMT_ASR_MODELS"], let wavs = env["VNMT_ASR_WAVS"] else {
            throw XCTSkip("VNMT_ASR_MODELS and VNMT_ASR_WAVS are not set")
        }
        let files = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: wavs),
                                                                 includingPropertiesForKeys: nil)
        return (URL(fileURLWithPath: models), files.filter { $0.pathExtension == "wav" }.sorted { $0.path < $1.path })
    }

    /// Recognizes each WAV file like a hold of its length and prints the text with the real-time factor.
    func testRecognizesTheWavFiles() throws {
        let (models, wavs) = try setup()
        var recognizers: [String: SherpaRecognizer] = [:]
        for wav in wavs {
            let language = wav.lastPathComponent.hasPrefix("zh") ? SpeechLanguages.zh : SpeechLanguages.en
            let dir = models.appendingPathComponent(language)
            guard AsrModelStore.complete(dir) else { throw XCTSkip("no \(language) model in \(models.path)") }
            if recognizers[language] == nil {
                let t0 = Date()
                recognizers[language] = try SherpaRecognizer.open(
                    AsrModel(language: language, dir: dir, name: language, bytes: 0, source: .pushed))
                print("ASR_LOAD \(language) \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
            }
            let source = WavSource(url: wav)
            try source.open()
            let session = SpeechSession(recognizer: recognizers[language]!, language: language)
            var buffer = [Float](repeating: 0, count: SpeechInput.chunk)
            let t0 = Date()
            var segmentsSeen = 0
            while true {
                let n = try source.read(into: &buffer)
                if n < 0 { break }
                let before = session.text()
                session.feed(buffer, count: n)
                if session.text().count < before.count { segmentsSeen += 1 }
            }
            let text = session.finish()
            let seconds = Double(session.samples) / Double(speechSampleRate)
            let rtf = Date().timeIntervalSince(t0) / seconds
            print("ASR_RESULT \(wav.lastPathComponent) \(String(format: "%.1f", seconds)) s rtf \(String(format: "%.3f", rtf)): \(text)")
            XCTAssertFalse(text.isEmpty, wav.lastPathComponent)
        }
    }

    /// A model the runtime cannot load is reported, not a crash.
    func testABrokenModelIsRejected() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vnmt-broken-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        guard ProcessInfo.processInfo.environment["VNMT_ASR_BROKEN"] != nil else {
            throw XCTSkip("set VNMT_ASR_BROKEN=1 to try a broken model (the runtime may abort on some files)")
        }
        for f in AsrModelStore.files { try Data("x".utf8).write(to: dir.appendingPathComponent(f)) }
        XCTAssertThrowsError(try SherpaRecognizer.open(AsrModel(language: "en", dir: dir, name: "x", bytes: 0, source: .pushed)))
    }
}
