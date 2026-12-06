import Foundation
import Observation

/// A VoxNexus ASR model on the device: `dir` holds `AsrModelStore.files`; `language` is "zh" or "en".
public struct AsrModel: Equatable, Sendable {
    public var language: String
    public var dir: URL
    public var name: String
    public var bytes: Int64
    public var source: PreparedModel.Source

    public init(language: String, dir: URL, name: String, bytes: Int64, source: PreparedModel.Source) {
        self.language = language
        self.dir = dir
        self.name = name
        self.bytes = bytes
        self.source = source
    }
}

/// Why a speech model is missing or was rejected; the UI maps `kind` to a message.
public struct AsrModelError: Error, Equatable, CustomStringConvertible, Sendable {
    public enum Kind: String, Sendable { case noModel, notAsrModel, zipped, notEnoughSpace, io, load }

    public var kind: Kind
    public var bytes: Int64

    public init(_ kind: Kind, bytes: Int64 = 0) {
        self.kind = kind
        self.bytes = bytes
    }

    public var description: String { "speech model: \(kind.rawValue) (\(bytes) bytes)" }
}

/// The VoxNexus ASR models (VoxNexus-ASR-zh-28M-v1, VoxNexus-ASR-en-24M-v1 on Hugging Face), one per language, found in
/// this order:
/// 1. debug builds only: the files of a model zip copied into Documents/asr/<language>/ (Finder)
/// 2. a model the user imported: the folder the Files app makes of the zip (`stage`, `commit`)
/// 3. a model bundled in the app (`asr/<language>/` in the app bundle), read in place
/// 4. the hosted model: `asr/<language>/` of the speech models' own Apple-hosted asset pack (`asr`), which iOS
///    downloads with the app like the translation model's pack; read in place, or copied out of it (`resolveHosted`)
/// Every model keeps the LICENSE and NOTICE of its zip, which the VoxNexus ASR Community License asks to ship with it.
public final class AsrModelStore: @unchecked Sendable {
    /// The files of a model zip that the app uses and keeps.
    public static let files = ["encoder.mnn", "decoder.mnn", "joiner.mnn", "tokens.txt", "LICENSE", "NOTICE"]

    /// Private storage for imported models; not backed up.
    public let dir: URL
    /// Debug builds: Documents/asr; nil in release builds.
    public let pushed: URL?
    /// The `asr` folder of the app bundle.
    public let bundled: URL?
    public let hosted: HostedModel?
    private let freeSpace: (URL) -> Int64?
    /// The hosted models that `resolveHosted` found, by language; `lock` guards it, `resolving` runs one at a time.
    private var resolved: [String: AsrModel] = [:]
    private let lock = NSLock()
    private let resolving = NSLock()
    /// The smallest .mnn file an import accepts. The runtime crashes on a file that is not a model instead of
    /// reporting it, so an import checks this before it loads the model once.
    private let minModelBytes: Int64

    public init(dir: URL, pushed: URL?, bundled: URL?, hosted: HostedModel? = nil,
                freeSpace: @escaping (URL) -> Int64? = ModelStore.availableCapacity, minModelBytes: Int64 = 64 << 10) {
        self.dir = dir
        self.pushed = pushed
        self.bundled = bundled
        self.hosted = hosted
        self.freeSpace = freeSpace
        self.minModelBytes = minModelBytes
    }

    private var staging: URL { dir.appendingPathComponent(".staging") }

    /// The model for `language`, or nil when there is none. It does not call Background Assets: a hosted model is one
    /// that `resolveHosted` found, or the copy of the pack's files from an earlier run.
    public func find(_ language: String) -> AsrModel? {
        if let p = pushed, let m = model(language, in: p.appendingPathComponent(language), source: .pushed) { return m }
        if let m = imported(language) { return m }
        if let b = bundled, let m = model(language, in: b.appendingPathComponent(language), source: .bundled) { return m }
        guard hosted != nil else { return nil }
        lock.lock()
        let found = resolved[language]
        lock.unlock()
        if let found, Self.complete(found.dir) { return found }
        return model(language, in: packCopy(language), source: .hosted)
    }

    /// Looks for the speech models in the asset pack; call it off the main thread, as `ModelStore.hostedModel` is
    /// called (Background Assets asks that of `url(for:)`). Each file is looked up on its own, as the translation
    /// model's are. The runtime opens the files of a model by path, in one folder: files that the system keeps apart
    /// get links in `dir/.hosted/<language>/`, and files that cannot be read by path are copied through the pack
    /// (`HostedModel.copy`) into `dir/.pack/<language>/`, again only when the pack's files change. Returns why a
    /// language has no model, by language: what the About screen shows.
    @discardableResult
    public func resolveHosted() -> [String: String] {
        guard let h = hosted else { return [:] }
        resolving.lock()
        defer { resolving.unlock() }
        var problems: [String: String] = [:]
        for language in SpeechLanguages.all {
            var why: [String] = []
            var found = inPlace(language, h, why: &why)
            if found != nil {
                try? FileManager.default.removeItem(at: packCopy(language))
            } else {
                do {
                    found = try copyFromPack(language, h)
                } catch {
                    why.append("copy: \(error)")
                }
            }
            lock.lock()
            resolved[language] = found
            lock.unlock()
            if found == nil { problems[language] = String("asr/\(language): \(why.joined(separator: "; "))".prefix(400)) }
        }
        return problems
    }

    /// The model of `language` read in place from the asset pack, or nil with the reason in `why`.
    private func inPlace(_ language: String, _ h: HostedModel, why: inout [String]) -> AsrModel? {
        let fm = FileManager.default
        var urls: [String: URL] = [:]
        var failures: [String] = []
        for name in Self.files {
            do {
                let u = try h.url(for: "asr/\(language)/\(name)")
                if (ModelStore.size(of: u) ?? 0) > 0, fm.isReadableFile(atPath: u.resolvingSymlinksInPath().path) {
                    urls[name] = u
                } else {
                    failures.append("\(name): nothing readable at \(u.path)")
                }
            } catch {
                failures.append("\(name): \(error)")
            }
        }
        if let first = failures.first {
            why.append("in place: \(first)" + (failures.count > 1 ? " (and \(failures.count - 1) more files)" : ""))
            return nil
        }
        let folders = Set(urls.values.map { $0.deletingLastPathComponent().standardizedFileURL.path })
        if folders.count == 1, let tokens = urls["tokens.txt"] {
            return model(language, in: tokens.deletingLastPathComponent(), source: .hosted)
        }
        let links = dir.appendingPathComponent(".hosted").appendingPathComponent(language)
        let current = urls.allSatisfy { name, u in
            (try? fm.destinationOfSymbolicLink(atPath: links.appendingPathComponent(name).path)) == u.path
        }
        if !current {
            try? fm.removeItem(at: links)
            do {
                try fm.createDirectory(at: links, withIntermediateDirectories: true)
                for (name, u) in urls {
                    try fm.createSymbolicLink(atPath: links.appendingPathComponent(name).path, withDestinationPath: u.path)
                }
            } catch {
                why.append("links: \(error)")
                return nil
            }
        }
        return model(language, in: links, source: .hosted)
    }

    private func packCopy(_ language: String) -> URL {
        dir.appendingPathComponent(".pack").appendingPathComponent(language)
    }

    /// The model of `language` copied out of the asset pack; a copy whose files have the sizes of the pack's is kept.
    private func copyFromPack(_ language: String, _ h: HostedModel) throws -> AsrModel {
        let target = packCopy(language)
        let current = Self.files.allSatisfy { name in
            let size = ModelStore.size(of: target.appendingPathComponent(name))
            return size != nil && size == h.size(of: "asr/\(language)/\(name)")
        }
        if current, let m = model(language, in: target, source: .hosted) { return m }
        let fm = FileManager.default
        let staging = target.deletingLastPathComponent().appendingPathComponent(".\(language)")
        try? fm.removeItem(at: staging)
        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            for name in Self.files { try h.copy("asr/\(language)/\(name)", to: staging.appendingPathComponent(name)) }
            guard Self.complete(staging) else { throw AsrModelError(.notAsrModel) }
            try? fm.removeItem(at: target)
            try fm.moveItem(at: staging, to: target)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
        notBackedUp()
        guard let m = model(language, in: target, source: .hosted) else { throw AsrModelError(.io) }
        return m
    }

    /// The models that `find` would load, by language.
    public func installed() -> [String: AsrModel] {
        var out: [String: AsrModel] = [:]
        for l in SpeechLanguages.all { out[l] = find(l) }
        return out
    }

    /// Copies a model picked by the user into a staging folder and checks it; `commit` makes it the model of its
    /// language. `url` is the folder the Files app unpacks VoxNexus-ASR-<language>-mnn.zip into (or a folder above
    /// it); only the expected files are taken, by name. A zip itself is refused with `zipped`.
    public func stage(from url: URL) throws -> AsrModel {
        if url.pathExtension.lowercased() == "zip" { throw AsrModelError(.zipped) }
        var found: [String: URL] = [:]
        guard let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey]) else {
            throw AsrModelError(.io)
        }
        for case let file as URL in walker {
            let name = file.lastPathComponent
            guard Self.files.contains(name), found[name] == nil, !file.path.contains("offline"),
                  ModelStore.size(of: file) != nil else { continue }
            found[name] = file
        }
        guard Self.files.allSatisfy({ found[$0] != nil }),
              Self.files.filter({ $0.hasSuffix(".mnn") }).allSatisfy({ (ModelStore.size(of: found[$0]!) ?? 0) >= minModelBytes })
        else { throw AsrModelError(.notAsrModel) }
        let total = Self.files.reduce(Int64(0)) { $0 + (ModelStore.size(of: found[$1]!) ?? 0) }
        if let free = freeSpace(dir), free < total + Self.spaceMargin {
            throw AsrModelError(.notEnoughSpace, bytes: total + Self.spaceMargin)
        }
        let fm = FileManager.default
        try? fm.removeItem(at: staging)
        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            for name in Self.files { try fm.copyItem(at: found[name]!, to: staging.appendingPathComponent(name)) }
        } catch {
            try? fm.removeItem(at: staging)
            throw AsrModelError(.io, bytes: total)
        }
        let language = Self.language(ofTokens: staging.appendingPathComponent("tokens.txt"))
        let name = url.lastPathComponent
        return AsrModel(language: language, dir: staging, name: name, bytes: total, source: .imported)
    }

    /// Makes the staged model the imported model of its language, replacing an earlier import.
    public func commit(_ staged: AsrModel) throws -> AsrModel {
        let fm = FileManager.default
        let target = dir.appendingPathComponent(staged.language)
        try? fm.removeItem(at: target)
        do {
            try fm.moveItem(at: staging, to: target)
            let info = try JSONSerialization.data(withJSONObject: ["name": staged.name, "size": staged.bytes],
                                                  options: [.sortedKeys])
            try info.write(to: target.appendingPathComponent(Self.info))
        } catch {
            throw AsrModelError(.io)
        }
        notBackedUp()
        var model = staged
        model.dir = target
        return model
    }

    private func notBackedUp() {
        #if canImport(Darwin)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var d = dir
        try? d.setResourceValues(values)
        #endif
    }

    public func discard() {
        try? FileManager.default.removeItem(at: staging)
    }

    private func imported(_ language: String) -> AsrModel? {
        let d = dir.appendingPathComponent(language)
        guard let data = try? Data(contentsOf: d.appendingPathComponent(Self.info)),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              var m = model(language, in: d, source: .imported)
        else { return nil }
        m.name = json["name"] as? String ?? language
        return m
    }

    private func model(_ language: String, in d: URL, source: PreparedModel.Source) -> AsrModel? {
        guard Self.complete(d) else { return nil }
        let bytes = Self.files.reduce(Int64(0)) { $0 + (ModelStore.size(of: d.appendingPathComponent($1)) ?? 0) }
        return AsrModel(language: language, dir: d, name: "VoxNexus-ASR-\(language)-mnn", bytes: bytes, source: source)
    }

    public static func complete(_ d: URL) -> Bool {
        files.allSatisfy { (ModelStore.size(of: d.appendingPathComponent($0)) ?? 0) > 0 }
    }

    /// "zh" when the token list holds Chinese characters (the Chinese model has thousands), else "en".
    public static func language(ofTokens url: URL) -> String {
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let cjk = text.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count
        return cjk >= 16 ? SpeechLanguages.zh : SpeechLanguages.en
    }

    static let info = "imported.json"
    static let spaceMargin: Int64 = 32 << 20
}

/// The end of a speech model import: the model, or why it failed.
public enum AsrImportResult {
    case imported(AsrModel)
    case failed(Error)
}

/// The speech models on the device and the one recognizer kept loaded (the last language used). Loading, feeding and
/// closing recognizers happen on the speech queue (`SpeechInput.queue`); `open` makes a recognizer of a model.
@MainActor
@Observable
public final class SpeechModels {
    /// Installed models by language ("zh", "en").
    public private(set) var models: [String: AsrModel] = [:]
    public private(set) var importing = false
    /// The last finished import, for the app to report; set back to nil once shown.
    public var importResult: AsrImportResult?
    /// The download of the speech models' asset pack (`fetchFromPack`), nil when there is none.
    public private(set) var download: PackDownload?
    /// Why the last download of the asset pack failed, or which models it lacked: shown on the About screen, so that
    /// a tester can tell what went wrong without the system log. Nil when there is nothing to tell.
    public private(set) var problem: String?

    public enum PackDownload: Equatable, Sendable {
        case running(Double)
        case failed
    }

    @ObservationIgnored private let store: AsrModelStore
    @ObservationIgnored nonisolated(unsafe) private let open: (AsrModel) throws -> SpeechRecognizer
    @ObservationIgnored private let log: (String) -> Void
    /// Only touched on the speech queue.
    @ObservationIgnored nonisolated(unsafe) private var loaded: (String, SpeechRecognizer)?
    /// The asset pack is on the device and was looked through in this run; doing it again would not bring a missing
    /// model.
    @ObservationIgnored private var packChecked = false
    /// `fetchFromPack` is at work (also when it shows no download).
    @ObservationIgnored private var checking = false
    /// `lookAgain` is at work.
    @ObservationIgnored private var looking = false

    public init(store: AsrModelStore, open: @escaping (AsrModel) throws -> SpeechRecognizer,
                log: @escaping (String) -> Void = { _ in }) {
        self.store = store
        self.open = open
        self.log = log
        models = store.installed()
        // models of an asset pack that is already on the device, without waiting for the translation model
        if store.hosted != nil, SpeechLanguages.all.contains(where: { models[$0] == nil }) {
            Task {
                await resolveHosted()
                refresh()
            }
        }
    }

    /// `AsrModelStore.resolveHosted` off the main thread.
    @discardableResult
    private func resolveHosted() async -> [String: String] {
        let store = self.store
        return await Task.detached(priority: .userInitiated) { store.resolveHosted() }.value
    }

    public func refresh() {
        models = store.installed()
        if SpeechLanguages.all.allSatisfy({ models[$0] != nil }) { problem = nil }
    }

    /// TestFlight and App Store builds: iOS downloads the speech models' asset pack with the app, but it may not be on
    /// the device yet (an app updated from a build without it, a download that failed or was put off). This makes the
    /// pack local as the translation model's download does, with its progress when a language has no model, then
    /// looks through it again (`AsrModelStore.resolveHosted`); models already found in the pack are checked quietly,
    /// once per run. Returns false when there is nothing to do: no asset pack, a check running, no hosted or missing
    /// model, or the pack already looked through.
    @discardableResult
    public func fetchFromPack(then done: @escaping @MainActor () -> Void = {}) -> Bool {
        if case .running = download { return false }
        guard let hosted = store.hosted, !packChecked, !checking else { return false }
        let shown = SpeechLanguages.all.contains { models[$0] == nil }
        guard shown || SpeechLanguages.all.contains(where: { models[$0]?.source == .hosted }) else { return false }
        checking = true
        if shown {
            download = .running(0)
            problem = nil
        }
        log("speech models: making their asset pack local")
        Task {
            do {
                let version = try await hosted.ensureLocal { progress in
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            if case .running = self.download { self.download = .running(min(max(progress, 0), 1)) }
                        }
                    }
                }
                let problems = await resolveHosted()
                packChecked = true
                download = nil
                refresh()
                let why = SpeechLanguages.all.filter { models[$0] == nil }.compactMap { problems[$0] }
                problem = why.isEmpty ? nil : why.joined(separator: "\n")
                log("speech models: asset pack v\(version ?? 0), models \(models.mapValues { $0.dir.path })"
                    + (problem.map { "; \($0)" } ?? ""))
            } catch {
                if shown {
                    download = .failed
                    problem = String(String(describing: error).prefix(300))
                }
                log("speech models: asset pack download failed: \(error)")
            }
            checking = false
            done()
        }
        return true
    }

    /// Looks through the asset pack again in the background when a language has no model: a pack that arrived since
    /// the app started counts without a restart.
    public func lookAgain(then done: @escaping @MainActor () -> Void = {}) {
        guard store.hosted != nil, !looking, SpeechLanguages.all.contains(where: { models[$0] == nil }) else { return }
        looking = true
        Task {
            await resolveHosted()
            looking = false
            refresh()
            done()
        }
    }

    /// The recognizer for `language`, loading its model if needed; call on the speech queue. Throws `AsrModelError`.
    nonisolated public func recognizer(_ language: String) throws -> SpeechRecognizer {
        if let (l, r) = loaded, l == language { return r }
        guard let model = store.find(language) else { throw AsrModelError(.noModel) }
        unload()
        let r = try open(model)
        loaded = (language, r)
        return r
    }

    /// Loads the model of `language` in the background, so that the first hold starts at once.
    public func preload(_ language: String) {
        guard models[language] != nil else { return }
        let log = self.log
        SpeechInput.queue.async {
            do {
                _ = try self.recognizer(language)
                log("speech model \(language) loaded")
            } catch {
                log("speech model \(language) could not be loaded: \(error)")
            }
        }
    }

    /// Imports a model folder picked by the user; the runtime must load it before it replaces the current model.
    public func importModel(from url: URL, access: @escaping @Sendable () -> Bool = { true },
                            release: @escaping @Sendable () -> Void = {}) {
        guard !importing else { return }
        importing = true
        let store = self.store
        SpeechInput.queue.async {
            let granted = access()
            let result: AsrImportResult
            do {
                let staged: AsrModel
                do {
                    defer { if granted { release() } }
                    staged = try store.stage(from: url)
                }
                do {
                    try self.open(staged).close()
                } catch {
                    store.discard()
                    throw error
                }
                self.unload()
                result = .imported(try store.commit(staged))
            } catch {
                result = .failed(error)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.importing = false
                    self.models = store.installed()
                    self.importResult = result
                    if case let .failed(e) = result { self.log("speech model import failed: \(e)") }
                }
            }
        }
    }

    nonisolated private func unload() {
        loaded?.1.close()
        loaded = nil
    }
}
