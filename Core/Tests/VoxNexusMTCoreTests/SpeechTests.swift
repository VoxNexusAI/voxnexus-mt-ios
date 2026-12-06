import Foundation
import XCTest
@testable import VoxNexusMTCore

/// A recognizer that "hears" one word per `samplesPerWord` samples of non-silent audio, from `words` in order, and
/// reports an endpoint after `endpointAfter` words of a segment.
final class FakeRecognizer: SpeechRecognizer {
    private let words: [String]
    private let samplesPerWord: Int
    private let endpointAfter: Int
    private var voiced = 0
    private var next = 0
    private var segment: [String] = []
    var calls: [String] = []
    var tailSamples = 0

    init(_ words: [String], samplesPerWord: Int = speechSampleRate / 2, endpointAfter: Int = .max) {
        self.words = words
        self.samplesPerWord = samplesPerWord
        self.endpointAfter = endpointAfter
    }

    func begin() {
        calls.append("begin")
        segment = []
    }

    func accept(_ samples: [Float], count: Int) {
        if samples.prefix(count).allSatisfy({ $0 == 0 }) {
            tailSamples += count
            return
        }
        voiced += count
        while voiced >= samplesPerWord && next < words.count {
            voiced -= samplesPerWord
            segment.append(words[next])
            next += 1
        }
    }

    func text() -> String { segment.joined(separator: " ") }
    func isEndpoint() -> Bool { segment.count >= endpointAfter }

    func reset() {
        calls.append("reset")
        segment = []
    }

    func finish() { calls.append("finish") }
    func close() { calls.append("close") }
}

/// `seconds` of audio at a constant level, delivered as fast as it is read.
final class FakeSource: AudioSource {
    private var left: Int
    private let value: Float
    private let failOpen: Bool
    var closed = 0

    init(seconds: Double, value: Float = 0.1, failOpen: Bool = false) {
        left = Int(seconds * Double(speechSampleRate))
        self.value = value
        self.failOpen = failOpen
    }

    func open() throws {
        if failOpen { throw MicError("in use") }
    }

    func read(into buffer: inout [Float]) throws -> Int {
        guard left > 0 else { return -1 }
        let n = min(buffer.count, left)
        for i in 0..<n { buffer[i] = value }
        left -= n
        return n
    }

    func close() { closed += 1 }
}

final class SpeechSessionTests: XCTestCase {
    private func chunk(_ n: Int, _ value: Float = 0.1) -> [Float] { [Float](repeating: value, count: n) }

    func testJoinsEnglishSegmentsWithSpacesAndChineseWithout() {
        let en = SpeechSession(recognizer: FakeRecognizer(["good", "morning", "everyone"], endpointAfter: 2),
                               language: SpeechLanguages.en)
        en.feed(chunk(speechSampleRate), count: speechSampleRate)
        en.feed(chunk(speechSampleRate / 2), count: speechSampleRate / 2)
        XCTAssertEqual("good morning everyone", en.finish())

        let zh = SpeechSession(recognizer: FakeRecognizer(["\u{5927}\u{5bb6}", "\u{65e9}\u{4e0a}\u{597d}"], endpointAfter: 1),
                               language: SpeechLanguages.zh)
        zh.feed(chunk(speechSampleRate / 2), count: speechSampleRate / 2)
        zh.feed(chunk(speechSampleRate / 2), count: speechSampleRate / 2)
        XCTAssertEqual("\u{5927}\u{5bb6}\u{65e9}\u{4e0a}\u{597d}", zh.finish())
    }

    func testAnEndpointStartsANewSegmentAndTheTextKeepsTheOldOnes() {
        let rec = FakeRecognizer(["one", "two", "three"], endpointAfter: 1)
        let s = SpeechSession(recognizer: rec, language: SpeechLanguages.en)
        XCTAssertEqual("one", s.feed(chunk(speechSampleRate / 2), count: speechSampleRate / 2))
        XCTAssertEqual("one two", s.feed(chunk(speechSampleRate / 2), count: speechSampleRate / 2))
        XCTAssertEqual(["begin", "reset", "reset"], rec.calls)
    }

    func testFinishPadsTheEndWithSilence() {
        let rec = FakeRecognizer(["hello"])
        let s = SpeechSession(recognizer: rec, language: SpeechLanguages.en)
        s.feed(chunk(speechSampleRate), count: speechSampleRate)
        XCTAssertEqual("hello", s.finish())
        XCTAssertEqual(SpeechSession.tailSamples, rec.tailSamples)
        XCTAssertEqual("finish", rec.calls.last)
    }

    func testLevelFollowsTheLoudness() {
        XCTAssertEqual(0, Level.of([Float](repeating: 0, count: 960), count: 960))
        XCTAssertEqual(1, Level.of(chunk(960, 0.9), count: 960))
        let quiet = Level.of(chunk(960, 0.01), count: 960)    // -40 dBFS
        XCTAssertTrue((0.4...0.45).contains(quiet), "\(quiet)")
    }

    func testOnlySimplifiedChineseAndEnglishHaveSpeech() {
        XCTAssertEqual("zh", SpeechLanguages.model("zh-Hans"))
        XCTAssertEqual("en", SpeechLanguages.model("en"))
        XCTAssertNil(SpeechLanguages.model("zh-Hant"))
        XCTAssertNil(SpeechLanguages.model("ja"))
        XCTAssertEqual("zh-Hans", SpeechLanguages.code("zh"))
    }
}

final class SpeechInputTests: XCTestCase {
    private var now: UInt64 = 1_000
    private let lock = NSLock()

    /// Runs one hold on a queue that starts after the release, so the hold has a known length.
    private func hold(_ source: AudioSource, _ recognizer: @escaping () throws -> SpeechRecognizer,
                      releaseAfterMs: UInt64?) -> (SpeechOutcome, [SpeechPhase]) {
        let queue = DispatchQueue(label: "test-asr")
        queue.suspend()
        var phases: [SpeechPhase] = []
        let input = SpeechInput(queue: queue, clock: { self.lock.withLock { self.now } }) { phase in
            self.lock.withLock { phases.append(phase) }
        }
        let done = expectation(description: "outcome")
        var outcome: SpeechOutcome?
        input.start(source: source, language: SpeechLanguages.en, recognizer: recognizer) {
            outcome = $0
            done.fulfill()
        }
        if let ms = releaseAfterMs {
            lock.withLock { now += ms }
            input.stop()
        }
        queue.resume()
        wait(for: [done], timeout: 10)
        return (outcome!, lock.withLock { phases })
    }

    private func text(_ o: SpeechOutcome) -> String? {
        if case let .text(t, _, _) = o { return t }
        return nil
    }

    func testAHoldIsRecognizedUpToTheRelease() {
        let source = FakeSource(seconds: 10)
        let (outcome, phases) = hold(source, { FakeRecognizer(["good", "morning", "and", "more"]) }, releaseAfterMs: 1_200)
        // 1.2 s of audio is read (20 chunks of 60 ms), the rest of the source is not
        guard case let .text(t, audioMs, _) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual("good morning", t)
        XCTAssertEqual(1_200, audioMs)
        XCTAssertEqual(.listening(text: "", level: 0), phases.first)
        XCTAssertEqual(.recognizing(text: "good morning"), phases.dropLast().last)
        XCTAssertEqual(.idle, phases.last)
        XCTAssertGreaterThanOrEqual(source.closed, 1)
    }

    func testATapIsTooShort() {
        let (outcome, _) = hold(FakeSource(seconds: 10), { FakeRecognizer(["x"]) }, releaseAfterMs: 300)
        guard case .tooShort = outcome else { return XCTFail("\(outcome)") }
    }

    func testAudioWithoutWordsIsNoSpeech() {
        let (outcome, _) = hold(FakeSource(seconds: 10), { FakeRecognizer([]) }, releaseAfterMs: 2_000)
        guard case .noSpeech = outcome else { return XCTFail("\(outcome)") }
    }

    func testABusyMicrophoneFails() {
        let (outcome, _) = hold(FakeSource(seconds: 1, failOpen: true), { FakeRecognizer(["x"]) }, releaseAfterMs: 1_000)
        guard case let .failed(e) = outcome, e is MicError else { return XCTFail("\(outcome)") }
    }

    func testAMissingModelFails() {
        let (outcome, _) = hold(FakeSource(seconds: 1), { throw AsrModelError(.noModel) }, releaseAfterMs: 1_000)
        guard case let .failed(e) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual("speech_no_model", Messages.speech(e).key)
    }

    func testAHoldEndsByItselfAfterAMinute() {
        let (outcome, _) = hold(FakeSource(seconds: 90), { FakeRecognizer(["long"]) }, releaseAfterMs: nil)
        guard case let .text(_, audioMs, _) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(60_000, audioMs)
    }

    func testAFileSourceEndsTheHoldAtItsEnd() {
        let (outcome, _) = hold(FakeSource(seconds: 1), { FakeRecognizer(["a", "b"]) }, releaseAfterMs: nil)
        XCTAssertEqual("a b", text(outcome))
    }

    func testTheWordsBeforeTheRecognizerIsLoadedCount() {
        let entered = DispatchSemaphore(value: 0)
        let loaded = DispatchSemaphore(value: 0)
        let input = SpeechInput(queue: DispatchQueue(label: "test-asr"), clock: { self.lock.withLock { self.now } }) { _ in }
        let done = expectation(description: "outcome")
        var outcome: SpeechOutcome?
        input.start(source: FakeSource(seconds: 10), language: SpeechLanguages.en, recognizer: {
            entered.signal()
            loaded.wait()
            return FakeRecognizer(["hello", "there", "again"])
        }) {
            outcome = $0
            done.fulfill()
        }
        entered.wait()
        // released while the model was still loading: the audio of the whole hold is recognized afterwards
        lock.withLock { now += 1_500 }
        input.stop()
        loaded.signal()
        wait(for: [done], timeout: 10)
        XCTAssertEqual("hello there again", outcome.flatMap(text))
    }
}

final class AsrModelStoreTests: XCTestCase {
    private var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("vnmt-asr-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    static let zhTokens = (1...40).map { "\(Character(UnicodeScalar(0x4E00 + $0)!)) \($0)" }.joined(separator: "\n")
    static let enTokens = (1...40).map { "\u{2581}w\($0) \($0)" }.joined(separator: "\n")

    /// A model folder as the Files app unpacks a model zip into, optionally without one file.
    static func folder(_ url: URL, tokens: String, skip: String? = nil) throws -> URL {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for f in AsrModelStore.files where f != skip {
            try Data((f == "tokens.txt" ? tokens : "\(url.lastPathComponent) \(f)").utf8).write(to: url.appendingPathComponent(f))
        }
        return url
    }

    private func store(pushed: URL? = nil, freeSpace: Int64? = nil, minModelBytes: Int64 = 0) -> AsrModelStore {
        AsrModelStore(dir: dir.appendingPathComponent("asr"), pushed: pushed, bundled: nil, freeSpace: { _ in freeSpace },
                      minModelBytes: minModelBytes)
    }

    func testImportsTheUnpackedZipAndKeepsIt() throws {
        let picked = try Self.folder(dir.appendingPathComponent("Downloads/VoxNexus-ASR-zh-mnn"), tokens: Self.zhTokens)
        let s = store()
        let staged = try s.stage(from: picked)
        XCTAssertEqual("zh", staged.language)
        let m = try s.commit(staged)
        XCTAssertEqual(dir.appendingPathComponent("asr/zh").path, m.dir.path)
        XCTAssertEqual(.imported, s.find("zh")?.source)
        XCTAssertEqual("VoxNexus-ASR-zh-mnn", s.installed()["zh"]?.name)
        XCTAssertNil(s.find("en"))
        // the license files of the zip stay with the model
        XCTAssertEqual("VoxNexus-ASR-zh-mnn LICENSE", try String(contentsOf: m.dir.appendingPathComponent("LICENSE"), encoding: .utf8))
    }

    func testAFolderAboveTheModelIsFineAndTheLanguageComesFromTheTokens() throws {
        _ = try Self.folder(dir.appendingPathComponent("Downloads/x/mnn"), tokens: Self.enTokens)
        let staged = try store().stage(from: dir.appendingPathComponent("Downloads"))
        XCTAssertEqual("en", staged.language)
    }

    func testTheZipItselfOrAPartialFolderIsRefused() throws {
        let zip = dir.appendingPathComponent("VoxNexus-ASR-zh-mnn.zip")
        try Data("PK".utf8).write(to: zip)
        XCTAssertThrowsError(try store().stage(from: zip)) { XCTAssertEqual(AsrModelError(.zipped), $0 as? AsrModelError) }
        let partial = try Self.folder(dir.appendingPathComponent("partial"), tokens: Self.zhTokens, skip: "NOTICE")
        XCTAssertThrowsError(try store().stage(from: partial)) {
            XCTAssertEqual(AsrModelError(.notAsrModel), $0 as? AsrModelError)
        }
    }

    func testTinyModelFilesAreRefusedBeforeTheRuntimeSeesThem() throws {
        let picked = try Self.folder(dir.appendingPathComponent("m"), tokens: Self.zhTokens)
        XCTAssertThrowsError(try store(minModelBytes: 1_000).stage(from: picked)) {
            XCTAssertEqual(AsrModelError(.notAsrModel), $0 as? AsrModelError)
        }
    }

    func testAnImportNeedsFreeSpace() throws {
        let picked = try Self.folder(dir.appendingPathComponent("m"), tokens: Self.zhTokens)
        XCTAssertThrowsError(try store(freeSpace: 1_000).stage(from: picked)) {
            XCTAssertEqual(.notEnoughSpace, ($0 as? AsrModelError)?.kind)
        }
    }

    func testAPushedModelComesFirst() throws {
        let pushed = dir.appendingPathComponent("Documents/asr")
        _ = try Self.folder(pushed.appendingPathComponent("en"), tokens: Self.enTokens)
        XCTAssertEqual(.pushed, store(pushed: pushed).find("en")?.source)
    }

    /// The system may keep the files of an asset pack apart: the store links them into one folder for the runtime
    /// and keeps the links while they are right.
    func testHostedFilesKeptApartAreLinkedIntoOneFolder() throws {
        let hosted = ScatteredHosted(root: dir.appendingPathComponent("pack"))
        try hosted.put("zh", tokens: Self.zhTokens)
        try hosted.put("en", tokens: Self.enTokens, skip: "joiner.mnn")
        let s = AsrModelStore(dir: dir.appendingPathComponent("asr"), pushed: nil, bundled: nil, hosted: hosted)
        // Background Assets is asked off the main thread only, in resolveHosted
        XCTAssertNil(s.find("zh"))
        let problems = s.resolveHosted()
        let m = try XCTUnwrap(s.find("zh"))
        XCTAssertEqual(.hosted, m.source)
        XCTAssertEqual(dir.appendingPathComponent("asr/.hosted/zh").path, m.dir.path)
        let bytes = try AsrModelStore.files.reduce(Int64(0)) {
            $0 + Int64(try Data(contentsOf: hosted.url(for: "asr/zh/\($1)")).count)
        }
        XCTAssertEqual(bytes, m.bytes)
        XCTAssertEqual("zh encoder.mnn", try String(contentsOf: m.dir.appendingPathComponent("encoder.mnn"), encoding: .utf8))
        XCTAssertNil(problems["zh"])
        // a wrong link is made again
        let notice = m.dir.appendingPathComponent("NOTICE").path
        try FileManager.default.removeItem(atPath: notice)
        try FileManager.default.createSymbolicLink(atPath: notice, withDestinationPath: dir.appendingPathComponent("gone").path)
        s.resolveHosted()
        XCTAssertEqual(m.dir.path, s.find("zh")?.dir.path)
        XCTAssertEqual(try hosted.url(for: "asr/zh/NOTICE").path, try FileManager.default.destinationOfSymbolicLink(atPath: notice))
        // a file missing from the pack: no model, and the About screen says which and that it cannot be copied
        XCTAssertNil(s.find("en"))
        let en = try XCTUnwrap(problems["en"])
        XCTAssertTrue(en.hasPrefix("asr/en: in place: joiner.mnn: nothing readable at "), en)
        XCTAssertTrue(en.contains("; copy: "), en)
        XCTAssertEqual([:], store().resolveHosted())
    }

    /// Files that cannot be read by path are copied through the pack, once: the copy counts in the next run too, and
    /// a file that changed in the pack is copied again.
    func testHostedFilesUnreadableByPathAreCopiedOnce() throws {
        let hosted = SealedHosted()
        for language in SpeechLanguages.all {
            for f in AsrModelStore.files {
                hosted.files["asr/\(language)/\(f)"] = Data((f == "tokens.txt"
                    ? (language == "zh" ? Self.zhTokens : Self.enTokens) : "\(language) \(f)").utf8)
            }
        }
        let asr = dir.appendingPathComponent("asr")
        let s = AsrModelStore(dir: asr, pushed: nil, bundled: nil, hosted: hosted)
        XCTAssertEqual([:], s.resolveHosted())
        XCTAssertEqual(12, hosted.copies)
        let m = try XCTUnwrap(s.find("zh"))
        XCTAssertEqual(.hosted, m.source)
        XCTAssertEqual(asr.appendingPathComponent(".pack/zh").path, m.dir.path)
        XCTAssertEqual("zh encoder.mnn", try String(contentsOf: m.dir.appendingPathComponent("encoder.mnn"), encoding: .utf8))
        XCTAssertEqual("en", s.find("en")?.language)
        // the next run: the copy is there before the pack is looked through, and is not copied again
        let next = AsrModelStore(dir: asr, pushed: nil, bundled: nil, hosted: hosted)
        XCTAssertEqual(.hosted, next.find("en")?.source)
        next.resolveHosted()
        XCTAssertEqual(12, hosted.copies)
        // a new version of the pack with another English model
        hosted.files["asr/en/encoder.mnn"] = Data("en encoder.mnn, version 2".utf8)
        next.resolveHosted()
        XCTAssertEqual(18, hosted.copies)
        XCTAssertEqual("en encoder.mnn, version 2",
                       try String(contentsOf: asr.appendingPathComponent(".pack/en/encoder.mnn"), encoding: .utf8))
    }
}

/// An asset pack whose files cannot be read by path, only through the pack.
private final class SealedHosted: HostedModel, @unchecked Sendable {
    var files: [String: Data] = [:]
    private(set) var copies = 0

    func ensureLocal(onProgress: @escaping @Sendable (Double) -> Void) async throws -> Int? { nil }

    func url(for path: String) throws -> URL { URL(fileURLWithPath: "/nonexistent/sealed").appendingPathComponent(path) }

    func copy(_ path: String, to target: URL) throws {
        guard let data = files[path] else { throw CocoaError(.fileNoSuchFile) }
        try data.write(to: target)
        copies += 1
    }

    func size(of path: String) -> Int64? { files[path].map { Int64($0.count) } }
}

/// An asset pack whose files the system keeps in a folder each.
private final class ScatteredHosted: HostedModel, @unchecked Sendable {
    let root: URL

    init(root: URL) {
        self.root = root
    }

    func ensureLocal(onProgress: @escaping @Sendable (Double) -> Void) async throws -> Int? { nil }

    func url(for path: String) throws -> URL {
        root.appendingPathComponent(path.replacingOccurrences(of: "/", with: "_"))
            .appendingPathComponent((path as NSString).lastPathComponent)
    }

    func put(_ language: String, tokens: String, skip: String? = nil) throws {
        for f in AsrModelStore.files where f != skip {
            let u = try url(for: "asr/\(language)/\(f)")
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data((f == "tokens.txt" ? tokens : "\(language) \(f)").utf8).write(to: u)
        }
    }
}

@MainActor
final class SpeechFlowTests: XCTestCase {
    private var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("vnmt-flow-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func model(words: [String], speechModel: Bool = true) async throws -> TranslateModel {
        let gguf = dir.appendingPathComponent("model.gguf")
        try Data("GGUF....".utf8).write(to: gguf)
        let store = ModelStore(dir: dir.appendingPathComponent("models"), pushed: gguf, bundled: nil, freeSpace: { _ in nil })
        let pushed = dir.appendingPathComponent("Documents/asr")
        if speechModel {
            _ = try AsrModelStoreTests.folder(pushed.appendingPathComponent("zh"), tokens: AsrModelStoreTests.zhTokens)
        }
        let speech = SpeechModels(store: AsrModelStore(dir: dir.appendingPathComponent("asr"), pushed: pushed, bundled: nil),
                                  open: { _ in FakeRecognizer(words) })
        let m = TranslateModel(engine: EngineRepository(store: store, engine: FakeEngine()), settings: MemorySettings(),
                               speechModels: speech)
        m.engine.start()
        await m.engine.idle()
        return m
    }

    private func settle(_ m: TranslateModel) async {
        for _ in 0..<500 {
            if m.speech == .idle && !m.running { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("still busy")
    }

    func testAHoldTypesTheTextAndTranslatesIt() async throws {
        let m = try await model(words: ["da", "jia"])
        XCTAssertNil(m.speechBlocker())
        m.startSpeech(source: FakeSource(seconds: 1))
        XCTAssertTrue(m.busy)
        await settle(m)
        // the recognized text becomes the input and is translated (the fake engine upper-cases)
        XCTAssertEqual("da jia", m.input)
        await m.idle()
        XCTAssertEqual("DA JIA", m.output)
        XCTAssertNil(m.error)
    }

    func testOtherSourcesAndMissingModelsOpenADialog() async throws {
        let m = try await model(words: [], speechModel: false)
        XCTAssertEqual(.noModel, m.speechBlocker())
        m.pick(.source, "ja")
        XCTAssertEqual(.unsupported, m.speechBlocker())
        m.pick(.source, "en")
        XCTAssertEqual(.noModel, m.speechBlocker())
    }

    /// TestFlight and App Store builds: the speech models come in an asset pack of their own, which can arrive after
    /// the app started; they count once it is there, without a restart.
    func testSpeechModelsOfTheAssetPackCountOnceItArrives() async throws {
        let gguf = dir.appendingPathComponent("model.gguf")
        try Data("GGUF....".utf8).write(to: gguf)
        let store = ModelStore(dir: dir.appendingPathComponent("models"), pushed: gguf, bundled: nil, freeSpace: { _ in nil })
        let pack = dir.appendingPathComponent("pack")
        let speech = SpeechModels(store: AsrModelStore(dir: dir.appendingPathComponent("asr"), pushed: nil, bundled: nil,
                                                       hosted: FakeHosted(root: pack)),
                                  open: { _ in FakeRecognizer(["x"]) })
        XCTAssertNil(speech.models[SpeechLanguages.zh])
        // the pack arrives while the translation model loads
        _ = try AsrModelStoreTests.folder(pack.appendingPathComponent("asr/zh"), tokens: AsrModelStoreTests.zhTokens)
        let m = TranslateModel(engine: EngineRepository(store: store, engine: FakeEngine()), settings: MemorySettings(),
                               speechModels: speech)
        m.engine.start()
        await m.engine.idle()
        try await until { speech.models[SpeechLanguages.zh] != nil }
        XCTAssertEqual(.hosted, speech.models[SpeechLanguages.zh]?.source)
        XCTAssertNil(m.speechBlocker())
        // English only later: a press looks through the pack again, and the next one finds it
        m.pick(.source, "en")
        XCTAssertEqual(.noModel, m.speechBlocker())
        try await Task.sleep(nanoseconds: 100_000_000)
        _ = try AsrModelStoreTests.folder(pack.appendingPathComponent("asr/en"), tokens: AsrModelStoreTests.enTokens)
        XCTAssertEqual(.noModel, m.speechBlocker())
        try await until { speech.models[SpeechLanguages.en] != nil }
        XCTAssertNil(m.speechBlocker())
        XCTAssertEqual(.hosted, speech.models[SpeechLanguages.en]?.source)
    }

    /// The translation model's asset pack and the speech models' pack, as in TestFlight and App Store builds; both
    /// in one folder, as all asset packs of an app share one namespace. Returns the speech models' pack.
    private func hostedModel() throws -> (TranslateModel, SpeechModels, FakeHosted, URL) {
        let pack = dir.appendingPathComponent("pack")
        _ = try ModelTests.modelsFolder(pack.appendingPathComponent("models"))
        let store = ModelStore(dir: dir.appendingPathComponent("models"), pushed: nil, bundled: nil,
                               hosted: FakeHosted(root: pack), freeSpace: { _ in nil })
        let speechPack = FakeHosted(root: pack)
        let speech = SpeechModels(store: AsrModelStore(dir: dir.appendingPathComponent("asr"), pushed: nil, bundled: nil,
                                                       hosted: speechPack),
                                  open: { _ in FakeRecognizer(["x"]) })
        let m = TranslateModel(engine: EngineRepository(store: store, engine: FakeEngine()), settings: MemorySettings(),
                               speechModels: speech)
        return (m, speech, speechPack, pack)
    }

    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("timed out")
    }

    /// An app updated from a build without speech input, or whose speech pack download failed: the app downloads the
    /// pack as soon as the translation model is ready; a press after a failed download tries again.
    func testTheSpeechAssetPackIsDownloadedWhenItIsNotThere() async throws {
        let (m, speech, speechPack, pack) = try hostedModel()
        speechPack.failing = true
        m.engine.start()
        await m.engine.idle()
        XCTAssertEqual(.hosted, m.engine.state.info?.modelSource)
        try await until { speech.download == .failed }
        XCTAssertEqual(1, speechPack.downloads)
        XCTAssertEqual("Offline()", speech.problem)
        XCTAssertEqual(.downloading, m.speechBlocker())
        try await until { speech.download == .failed }
        XCTAssertEqual(2, speechPack.downloads)
        // back online: the next press brings the pack with both models
        speechPack.failing = false
        speechPack.arrives = {
            _ = try AsrModelStoreTests.folder(pack.appendingPathComponent("asr/zh"), tokens: AsrModelStoreTests.zhTokens)
            _ = try AsrModelStoreTests.folder(pack.appendingPathComponent("asr/en"), tokens: AsrModelStoreTests.enTokens)
        }
        XCTAssertEqual(.downloading, m.speechBlocker())
        try await until { speech.download == nil }
        XCTAssertEqual(.hosted, speech.models[SpeechLanguages.zh]?.source)
        XCTAssertNil(speech.problem)
        XCTAssertNil(m.speechBlocker())
        m.pick(.source, "en")
        XCTAssertNil(m.speechBlocker())
        XCTAssertEqual(3, speechPack.downloads)
    }

    /// A speech pack on the device without the model: no more downloads, a press offers the import.
    func testASpeechPackWithoutTheModelLeavesTheImport() async throws {
        let (m, speech, speechPack, _) = try hostedModel()
        m.engine.start()
        await m.engine.idle()
        try await until { speech.download == nil && speechPack.downloads == 1 }
        XCTAssertEqual(.noModel, m.speechBlocker())
        XCTAssertEqual(1, speechPack.downloads)
        // the About screen tells what the pack lacks
        let lines = speech.problem?.components(separatedBy: "\n") ?? []
        XCTAssertEqual(2, lines.count)
        XCTAssertEqual(true, lines.first?.hasPrefix("asr/zh: in place: encoder.mnn: nothing readable at "))
        XCTAssertEqual(true, lines.last?.hasPrefix("asr/en: in place: encoder.mnn: nothing readable at "))
    }

    func testATapLeavesTheInputAndExplains() async throws {
        let m = try await model(words: ["x"])
        m.setInput("kept")
        m.startSpeech(source: FakeSource(seconds: 0.2))
        await settle(m)
        XCTAssertEqual("kept", m.input)
        XCTAssertEqual("speech_too_short", m.error?.key)
    }

    /// The debug hook of the device tests: a WAV file is recognized like a hold and translated, also when the last
    /// pair had another target.
    func testTheDebugHookRecognizesAWavFileAndTranslatesIt() async throws {
        let m = try await model(words: ["da", "jia"])
        m.pick(.target, "ja")
        let wav = dir.appendingPathComponent("speech.wav")
        try Self.wav(seconds: 1.5).write(to: wav)
        m.runSpeech(wav, source: "zh-Hans", target: "en")
        for _ in 0..<500 where m.output.isEmpty {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        await m.idle()
        XCTAssertEqual(LanguagePair("zh-Hans", "en"), m.pair)
        XCTAssertEqual("da jia", m.input)
        XCTAssertEqual("DA JIA", m.output)
        XCTAssertEqual(.idle, m.speech)
    }

    /// 16 kHz mono 16-bit PCM with a quiet tone.
    static func wav(seconds: Double) -> Data {
        let n = Int(seconds * Double(speechSampleRate))
        var d = Data()
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + 2 * n); d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(speechSampleRate); u32(2 * speechSampleRate)
        u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(2 * n)
        for i in 0..<n {
            let v = Int16(3000 * sin(Double(i) * 2 * Double.pi * 440 / Double(speechSampleRate)))
            withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) }
        }
        return d
    }
}
