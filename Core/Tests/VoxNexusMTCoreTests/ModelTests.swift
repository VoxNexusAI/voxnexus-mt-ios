import Foundation
import XCTest
@testable import VoxNexusMTCore

/// An engine whose models are `FakeBackend`s, or that fails to load.
struct FakeEngine: EngineFactory {
    var failure: VoxNexusMtError?
    let version = "0.1.0"
    let cpuVariant = "test"

    func open(modelPath: String) throws -> TranslationBackend {
        if let failure { throw failure }
        return FakeBackend()
    }
}

/// A hosted model whose files are in a folder; the download fails while `failing` is set, otherwise it runs
/// `arrives` (the files the download brings) and returns version 3.
final class FakeHosted: HostedModel, @unchecked Sendable {
    struct Offline: Error {}

    let root: URL
    var failing = false
    var arrives: (() throws -> Void)?
    private(set) var downloads = 0

    init(root: URL) {
        self.root = root
    }

    func ensureLocal(onProgress: @escaping @Sendable (Double) -> Void) async throws -> Int? {
        downloads += 1
        onProgress(0.5)
        if failing { throw Offline() }
        try arrives?()
        onProgress(1)
        return 3
    }

    func url(for path: String) throws -> URL { root.appendingPathComponent(path) }
}

@MainActor
final class ModelTests: XCTestCase {
    private var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("vnmt-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func file(_ name: String, _ contents: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(contents.utf8).write(to: url)
        return url
    }

    private func model(pushed: URL? = nil, hosted: HostedModel? = nil,
                       engine: FakeEngine = FakeEngine()) -> TranslateModel {
        let store = ModelStore(dir: dir.appendingPathComponent("models"), pushed: pushed, bundled: nil,
                               hosted: hosted, freeSpace: { _ in nil })
        return TranslateModel(engine: EngineRepository(store: store, engine: engine), settings: MemorySettings())
    }

    func testLoadsAModelAndTranslates() async throws {
        let m = model(pushed: try file("model.gguf", "GGUF...."))
        m.engine.start()
        await m.engine.idle()
        XCTAssertEqual(PreparedModel.Source.pushed, m.engine.state.info?.modelSource)
        XCTAssertEqual(["en", "zh-Hans", "ja"], m.engine.state.info?.languages)
        XCTAssertEqual(LanguagePair("zh-Hans", "en"), m.pair)
        m.setInput("  hello\nworld ")
        XCTAssertTrue(m.canTranslate)
        m.translateOrStop()
        await m.idle()
        XCTAssertFalse(m.running)
        XCTAssertEqual("HELLO\nWORLD", m.output)
        XCTAssertEqual("en", m.outputLanguage)
        XCTAssertNotNil(m.result)
        XCTAssertNil(m.error)
    }

    func testSwapTurnsTheTranslationIntoTheInput() async throws {
        let m = model(pushed: try file("model.gguf", "GGUF...."))
        m.engine.start()
        await m.engine.idle()
        m.setInput("abc")
        m.translateOrStop()
        await m.idle()
        m.swap()
        XCTAssertEqual("ABC", m.input)
        XCTAssertEqual(LanguagePair("en", "zh-Hans"), m.pair)
        XCTAssertEqual("", m.output)
        XCTAssertNil(m.result)
    }

    func testTranslatesTextFromAnotherAppOnceTheModelIsReady() async throws {
        let m = model(pushed: try file("model.gguf", "GGUF...."))
        m.engine.start()
        let r = await m.translateText("hello")
        XCTAssertEqual("HELLO", r?.text)
        XCTAssertEqual("hello", m.input)
        XCTAssertEqual("HELLO", m.output)
        XCTAssertEqual("en", m.outputLanguage)
        XCTAssertFalse(m.running)
        let blank = await m.translateText("  \n")
        XCTAssertNil(blank)
        XCTAssertEqual("", m.output)
    }

    func testTextFromAnotherAppStopsTheRunningTranslation() async throws {
        let m = model(pushed: try file("model.gguf", "GGUF...."))
        m.engine.start()
        await m.engine.idle()
        m.setInput(String(repeating: "long text. ", count: 200))
        m.translateOrStop()
        let r = await m.translateText("short")
        XCTAssertEqual("SHORT", r?.text)
        XCTAssertEqual("SHORT", m.output)
        XCTAssertFalse(m.running)
    }

    func testTextFromAnotherAppWaitsInTheInputWithoutAModel() async {
        let m = model()
        m.engine.start()
        let r = await m.translateText("hello")
        XCTAssertNil(r)
        XCTAssertEqual("hello", m.input)
        XCTAssertEqual("", m.output)
    }

    func testWithoutAModelTheUserHasToImportOne() async {
        let m = model()
        m.engine.start()
        await m.engine.idle()
        guard case .noModel = m.engine.state else { return XCTFail("\(m.engine.state)") }
        XCTAssertFalse(m.canTranslate)
    }

    func testAModelTheEngineRejectsFails() async throws {
        let m = model(pushed: try file("model.gguf", "GGUF...."),
                      engine: FakeEngine(failure: VoxNexusMtError(status: Status.modelUnsupported, message: "arch")))
        m.engine.start()
        await m.engine.idle()
        guard case let .failed(error) = m.engine.state else { return XCTFail("\(m.engine.state)") }
        XCTAssertEqual("error_unsupported", Messages.model(error).key)
    }

    func testImportsAModelAndKeepsIt() async throws {
        let m = model()
        m.engine.start()
        await m.engine.idle()
        m.importModel(from: try file("picked.gguf", "GGUF and the rest of a model"))
        await m.engine.idle()
        XCTAssertEqual(PreparedModel.Source.imported, m.engine.state.info?.modelSource)
        XCTAssertEqual("picked.gguf", m.engine.state.info?.modelName)
        // the next start finds the import
        let store = ModelStore(dir: dir.appendingPathComponent("models"), pushed: nil, bundled: nil)
        let prepared = try store.prepare()
        XCTAssertEqual(.imported, prepared.source)
        XCTAssertEqual(28, prepared.sizeBytes)
    }

    func testABadImportKeepsTheWorkingModel() async throws {
        let m = model(pushed: try file("model.gguf", "GGUF...."))
        m.engine.start()
        await m.engine.idle()
        m.importModel(from: try file("notes.txt", "hello"))
        await m.engine.idle()
        XCTAssertTrue(m.engine.state.isReady)
        XCTAssertEqual(ModelError(.notGGUF), m.engine.importError as? ModelError)
    }

    func testAnImportNeedsFreeSpace() throws {
        let store = ModelStore(dir: dir.appendingPathComponent("models"), pushed: nil, bundled: nil,
                               freeSpace: { _ in 1000 })
        XCTAssertThrowsError(try store.importModel(from: try file("m.gguf", "GGUF1234"), onProgress: { _ in })) {
            XCTAssertEqual(.notEnoughSpace, ($0 as? ModelError)?.kind)
        }
        XCTAssertNil(ModelStore.size(of: dir.appendingPathComponent("models/imported.gguf.tmp")))
    }

    func testFindsABundledModel() throws {
        let bundled = try modelsFolder("bundle/models")
        let model = try ModelStore(dir: dir.appendingPathComponent("models"), pushed: nil, bundled: bundled).prepare()
        XCTAssertEqual(.bundled, model.source)
        XCTAssertEqual("VoxNexus-MT-0.6B-Q4_0.gguf", model.name)
        XCTAssertEqual(bundled.appendingPathComponent("NOTICE"), model.terms["NOTICE"])
        XCTAssertNil(model.version)
    }

    private func modelsFolder(_ path: String, terms: Bool = true) throws -> URL {
        try Self.modelsFolder(dir.appendingPathComponent(path), terms: terms)
    }

    /// A `models` folder as scripts/bundle-model.sh and scripts/make-asset-pack.sh lay it out.
    static func modelsFolder(_ models: URL, terms: Bool = true) throws -> URL {
        try FileManager.default.createDirectory(at: models, withIntermediateDirectories: true)
        try Data("GGUF1234".utf8).write(to: models.appendingPathComponent("voxnexus-mt.gguf"))
        try Data(#"{"file":"voxnexus-mt.gguf","name":"VoxNexus-MT-0.6B-Q4_0.gguf","size":8}"#.utf8)
            .write(to: models.appendingPathComponent("model.json"))
        if terms {
            for name in ModelStore.termFiles {
                try Data("terms".utf8).write(to: models.appendingPathComponent(name))
            }
        }
        return models
    }

    func testDownloadsTheHostedModel() async throws {
        _ = try modelsFolder("pack/models")
        let hosted = FakeHosted(root: dir.appendingPathComponent("pack"))
        let m = model(hosted: hosted)
        m.engine.start()
        await m.engine.idle()
        let info = try XCTUnwrap(m.engine.state.info, "\(m.engine.state)")
        XCTAssertEqual(.hosted, info.modelSource)
        XCTAssertEqual("VoxNexus-MT-0.6B-Q4_0.gguf", info.modelName)
        XCTAssertEqual(3, info.modelVersion)
        XCTAssertEqual(Set(ModelStore.termFiles), Set(info.modelTerms.keys))
        XCTAssertEqual(1, hosted.downloads)
    }

    func testAFailedDownloadCanBeRetried() async throws {
        _ = try modelsFolder("pack/models")
        let hosted = FakeHosted(root: dir.appendingPathComponent("pack"))
        hosted.failing = true
        let m = model(hosted: hosted)
        m.engine.start()
        await m.engine.idle()
        guard case let .failed(error) = m.engine.state else { return XCTFail("\(m.engine.state)") }
        XCTAssertEqual("error_download", Messages.model(error).key)
        hosted.failing = false
        m.retryModel()
        await m.engine.idle()
        XCTAssertEqual(.hosted, m.engine.state.info?.modelSource)
        XCTAssertEqual(2, hosted.downloads)
    }

    func testAnIncompleteHostedModelIsDamaged() async throws {
        let models = try modelsFolder("pack/models")
        try FileManager.default.removeItem(at: models.appendingPathComponent("voxnexus-mt.gguf"))
        let m = model(hosted: FakeHosted(root: dir.appendingPathComponent("pack")))
        m.engine.start()
        await m.engine.idle()
        guard case let .failed(error) = m.engine.state else { return XCTFail("\(m.engine.state)") }
        XCTAssertEqual("error_damaged", Messages.model(error).key)
    }

    func testAModelOnTheDeviceNeedsNoDownload() async throws {
        let hosted = FakeHosted(root: dir.appendingPathComponent("pack"))
        let m = model(pushed: try file("model.gguf", "GGUF...."), hosted: hosted)
        m.engine.start()
        await m.engine.idle()
        XCTAssertEqual(.pushed, m.engine.state.info?.modelSource)
        XCTAssertEqual(0, hosted.downloads)
    }

    func testKeepsTheSettingsInAFile() {
        let url = dir.appendingPathComponent("settings/settings.json")
        let a = FileSettings(url: url)
        a.set("ja", for: "source")
        a.set(true, for: "dark")
        let b = FileSettings(url: url)
        XCTAssertEqual("ja", b.string("source"))
        XCTAssertTrue(b.bool("dark"))
        XCTAssertFalse(b.bool("other"))
    }
}
