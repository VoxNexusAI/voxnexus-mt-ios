import Foundation
import Observation

/// What the About page shows about the loaded model and engine.
public struct EngineInfo: Equatable, Sendable {
    public var modelName: String
    public var modelBytes: Int64
    public var modelSource: PreparedModel.Source
    public var engineVersion: String
    public var cpuVariant: String
    public var languages: [String]
    public var copyMs: Int64
    public var initMs: Int64
    /// Version of the hosted asset pack, nil for other sources.
    public var modelVersion: Int?
    /// The model's terms that came with it: file name (`ModelStore.termFiles`) to file.
    public var modelTerms: [String: URL]

    public init(modelName: String, modelBytes: Int64, modelSource: PreparedModel.Source, engineVersion: String,
                cpuVariant: String, languages: [String], copyMs: Int64, initMs: Int64, modelVersion: Int? = nil,
                modelTerms: [String: URL] = [:]) {
        self.modelName = modelName
        self.modelBytes = modelBytes
        self.modelSource = modelSource
        self.engineVersion = engineVersion
        self.cpuVariant = cpuVariant
        self.languages = languages
        self.copyMs = copyMs
        self.initMs = initMs
        self.modelVersion = modelVersion
        self.modelTerms = modelTerms
    }
}

public enum ModelState {
    /// Copying a model the user picked, progress in 0...1.
    case importing(Double)
    /// The system is downloading the hosted model, progress in 0...1.
    case downloading(Double)
    case loading
    case ready(Translator, EngineInfo)
    /// No bundled, imported, pushed or hosted model: the user has to import one.
    case noModel
    case failed(Error)

    public var translator: Translator? {
        if case let .ready(translator, _) = self { return translator }
        return nil
    }

    public var info: EngineInfo? {
        if case let .ready(_, info) = self { return info }
        return nil
    }

    public var isReady: Bool { translator != nil }
}

/// How the repository reaches the engine; `NativeEngine` in the app, a fake in tests.
public protocol EngineFactory: Sendable {
    var version: String { get }
    var cpuVariant: String { get }
    /// Loads a model; called on the engine queue. Throws `VoxNexusMtError`.
    func open(modelPath: String) throws -> TranslationBackend
}

/// Loads the model and keeps it for the life of the app.
@MainActor
@Observable
public final class EngineRepository {
    public private(set) var state: ModelState = .loading
    /// A failed import while another model stays loaded; the UI shows it once and clears it.
    public var importError: Error?
    /// Called when a model is ready.
    @ObservationIgnored public var onReady: ((EngineInfo) -> Void)?

    @ObservationIgnored private let store: ModelStore
    @ObservationIgnored private let engine: EngineFactory
    @ObservationIgnored private let log: (String) -> Void
    @ObservationIgnored private var started = false
    @ObservationIgnored private var tail: Task<Void, Never>?

    public init(store: ModelStore, engine: EngineFactory, log: @escaping (String) -> Void = { _ in }) {
        self.store = store
        self.engine = engine
        self.log = log
    }

    public func start() {
        guard !started else { return }
        started = true
        enqueue(importing: false) { store, _ in try store.prepare() }
    }

    public func retry() {
        switch state {
        case .failed, .noModel: enqueue(importing: false) { store, _ in try store.prepare() }
        default: break
        }
    }

    /// Imports a GGUF picked by the user and loads it in place of the current model. The caller keeps `url`
    /// accessible until the copy is done: `access` is called before and `release` after it.
    public func importModel(from url: URL, access: @escaping @Sendable () -> Bool = { true },
                            release: @escaping @Sendable () -> Void = {}) {
        enqueue(importing: true) { store, progress in
            let granted = access()
            defer { if granted { release() } }
            return try store.importModel(from: url, onProgress: progress)
        }
    }

    /// Waits for the loads started so far (tests).
    public func idle() async {
        await tail?.value
    }

    private typealias Prepare = @Sendable (ModelStore, @escaping (Double) -> Void) throws -> PreparedModel

    private func enqueue(importing: Bool, _ prepare: @escaping Prepare) {
        let previous = tail
        tail = Task {
            await previous?.value
            await self.load(importing: importing, prepare)
        }
    }

    private func load(importing: Bool, _ prepare: @escaping Prepare) async {
        let previous = state
        do {
            state = importing ? .importing(0) : .loading
            let model = try await prepared(importing: importing, prepare)
            state = .loading
            // free the old model first: two of them may not fit in memory
            if let old = previous.translator {
                old.cancel()
                _ = try? await perform(on: Translator.engine) { old.close() }
            }
            let t0 = DispatchTime.now().uptimeNanoseconds
            let engine = self.engine
            let backend = try await perform(on: Translator.engine) { try engine.open(modelPath: model.url.path) }
            let translator = Translator(backend: backend)
            await warmUp(translator)
            let info = EngineInfo(
                modelName: model.name,
                modelBytes: model.sizeBytes,
                modelSource: model.source,
                engineVersion: engine.version,
                cpuVariant: engine.cpuVariant,
                languages: translator.languages,
                copyMs: model.copyMs,
                initMs: Int64((DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000),
                modelVersion: model.version,
                modelTerms: model.terms
            )
            log("VNMT_READY {\"model\":\"\(info.modelName)\",\"bytes\":\(info.modelBytes),"
                + "\"source\":\"\(info.modelSource.rawValue)\",\"version\":\(info.modelVersion ?? 0),\"copy_ms\":\(info.copyMs),\"init_ms\":\(info.initMs),"
                + "\"cpu_variant\":\"\(info.cpuVariant)\",\"engine\":\"\(info.engineVersion)\","
                + "\"languages\":\(info.languages.count)}")
            state = .ready(translator, info)
            onReady?(info)
        } catch {
            log("VNMT_FAILED model load: \(error)")
            if importing, previous.isReady, !isLoading {
                // a bad pick must not take away the model that was working
                state = previous
                importError = error
            } else if let e = error as? ModelError, e.kind == .noModel {
                state = .noModel
            } else {
                state = .failed(error)
            }
        }
    }

    /// The model `prepare` finds; when there is none, the hosted model, which may first have to be downloaded.
    private func prepared(importing: Bool, _ prepare: @escaping Prepare) async throws -> PreparedModel {
        let store = self.store
        do {
            return try await perform(on: .global(qos: .userInitiated)) {
                try prepare(store) { progress in
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            if case .importing = self.state { self.state = .importing(progress) }
                        }
                    }
                }
            }
        } catch let e as ModelError where e.kind == .noModel && !importing {
            guard let hosted = store.hosted else { throw e }
            state = .downloading(0)
            let version: Int?
            do {
                version = try await hosted.ensureLocal { progress in
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            if case .downloading = self.state { self.state = .downloading(min(max(progress, 0), 1)) }
                        }
                    }
                }
            } catch {
                log("VNMT_FAILED model download: \(error)")
                throw ModelError(.download)
            }
            state = .loading
            var model = try await perform(on: .global(qos: .userInitiated)) { try store.hostedModel() }
            model.version = version
            return model
        }
    }

    private var isLoading: Bool {
        if case .loading = state { return true }
        return false
    }

    /// The first call pays one-time costs (threadpools, graph allocation); keep them out of the user's first
    /// translation.
    private func warmUp(_ translator: Translator) async {
        let langs = translator.languages
        guard langs.contains("en"), let target = langs.first(where: { $0 != "en" }) else { return }
        do {
            let r = try await translator.translate("Hello.", source: "en", target: target)
            log("warm-up translation: \(Int(r.wallMs)) ms")
        } catch {
            log("warm-up translation failed: \(error)")
        }
    }
}
