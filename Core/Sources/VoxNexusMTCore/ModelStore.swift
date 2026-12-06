import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// A model file ready to be loaded.
public struct PreparedModel: Equatable, Sendable {
    public enum Source: String, Sendable { case imported, bundled, pushed, hosted }

    public var url: URL
    public var name: String
    public var sizeBytes: Int64
    public var source: Source
    /// Time spent copying the model into private storage, 0 when it was already in place.
    public var copyMs: Int64
    /// The model's terms that came with it (bundled or hosted model): file name (`ModelStore.termFiles`) to file.
    public var terms: [String: URL]
    /// Version of the hosted asset pack, nil for other sources.
    public var version: Int?

    public init(url: URL, name: String, sizeBytes: Int64, source: Source, copyMs: Int64, terms: [String: URL] = [:],
                version: Int? = nil) {
        self.url = url
        self.name = name
        self.sizeBytes = sizeBytes
        self.source = source
        self.copyMs = copyMs
        self.terms = terms
        self.version = version
    }
}

/// Why no model could be prepared; the UI maps `kind` to a message.
public struct ModelError: Error, Equatable, CustomStringConvertible, Sendable {
    public enum Kind: String, Sendable { case noModel, notEnoughSpace, notGGUF, damaged, io, download }

    public var kind: Kind
    public var bytes: Int64

    public init(_ kind: Kind, bytes: Int64 = 0) {
        self.kind = kind
        self.bytes = bytes
    }

    public var description: String { "model: \(kind.rawValue) (\(bytes) bytes)" }
}

/// A model the system downloads for the app: on iOS an Apple-hosted asset pack (Background Assets). The translation
/// model's pack is laid out like the bundled `models` folder: `models/model.json`, the GGUF it names and the model's
/// terms; the speech models' pack holds `asr/<language>/` (`AsrModelStore`).
public protocol HostedModel: Sendable {
    /// Makes the files available on the device, downloading them if needed; `onProgress` gets the share done, 0...1.
    /// Returns the version of the asset pack, nil when unknown.
    func ensureLocal(onProgress: @escaping @Sendable (Double) -> Void) async throws -> Int?
    /// The local file for a path in the asset pack, e.g. `models/model.json`; valid for the life of the process.
    func url(for path: String) throws -> URL
    /// Copies the file at `path` in the asset pack to `target`, a new file: for a file that cannot be read by path.
    func copy(_ path: String, to target: URL) throws
    /// The size of the file at `path` in the asset pack, nil when it cannot be told.
    func size(of path: String) -> Int64?
}

extension HostedModel {
    public func copy(_ path: String, to target: URL) throws {
        try FileManager.default.copyItem(at: url(for: path), to: target)
    }

    public func size(of path: String) -> Int64? {
        (try? url(for: path)).flatMap { ModelStore.size(of: $0) }
    }
}

/// Finds the model to load, in this order:
/// 1. debug builds only: `model.gguf` copied into the app's Documents folder (Finder or `xcrun simctl`), to try
///    another model without rebuilding
/// 2. a model the user imported with the file picker (`importModel`)
/// 3. the model bundled in the app (`models/` in the app bundle), loaded in place
/// Otherwise `prepare` throws `ModelError.Kind.noModel`, and `EngineRepository` falls back to
/// 4. the hosted model (`hosted`), which the system downloads with the app; `hostedModel()` reads it once it is local.
public final class ModelStore: @unchecked Sendable {
    /// Private storage for an imported model; not backed up.
    public let dir: URL
    /// Debug builds: Documents/model.gguf; nil in release builds.
    public let pushed: URL?
    /// The `models` folder of the app bundle, with model.json written by scripts/bundle-model.sh.
    public let bundled: URL?
    /// The model the system downloads for the app (Apple-hosted asset pack), if the app has one.
    public let hosted: HostedModel?
    private let freeSpace: (URL) -> Int64?
    private let clock: () -> UInt64

    public init(
        dir: URL, pushed: URL?, bundled: URL?, hosted: HostedModel? = nil,
        freeSpace: @escaping (URL) -> Int64? = ModelStore.availableCapacity,
        clock: @escaping () -> UInt64 = { DispatchTime.now().uptimeNanoseconds }
    ) {
        self.dir = dir
        self.pushed = pushed
        self.bundled = bundled
        self.hosted = hosted
        self.freeSpace = freeSpace
        self.clock = clock
    }

    public func prepare() throws -> PreparedModel {
        if let model = pushedModel() { return model }
        if let model = importedModel() { return model }
        return try bundledModel()
    }

    /// Copies a GGUF chosen by the user into private storage; it replaces any earlier import. `onProgress` gets the
    /// copied share, 0...1, whenever it grows by a percent.
    public func importModel(from url: URL, onProgress: (Double) -> Void) throws -> PreparedModel {
        let name = url.lastPathComponent.isEmpty ? "model.gguf" : url.lastPathComponent
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
        let input: FileHandle
        do {
            input = try FileHandle(forReadingFrom: url)
        } catch {
            throw ModelError(.io)
        }
        defer { try? input.close() }
        let magic = (try? input.read(upToCount: 4)) ?? Data()
        guard magic == Data("GGUF".utf8) else { throw ModelError(.notGGUF) }

        let t0 = clock()
        try createDir()
        let target = dir.appendingPathComponent(Self.imported)
        let info = dir.appendingPathComponent(Self.importedInfo)
        try? FileManager.default.removeItem(at: info)
        let written = try copy(head: magic, from: input, to: target, size: size.flatMap { $0 > 0 ? $0 : nil },
                               onProgress: onProgress)
        let json = try JSONSerialization.data(withJSONObject: ["name": name, "size": written], options: [.sortedKeys])
        do {
            try json.write(to: info)
        } catch {
            throw ModelError(.io, bytes: written)
        }
        return PreparedModel(url: target, name: name, sizeBytes: written, source: .imported,
                             copyMs: Int64((clock() &- t0) / 1_000_000))
    }

    private func pushedModel() -> PreparedModel? {
        guard let f = pushed, let size = Self.size(of: f), size > 0 else { return nil }
        return PreparedModel(url: f, name: f.lastPathComponent, sizeBytes: size, source: .pushed, copyMs: 0)
    }

    private func importedModel() -> PreparedModel? {
        let f = dir.appendingPathComponent(Self.imported)
        let info = dir.appendingPathComponent(Self.importedInfo)
        guard let size = Self.size(of: f),
              let data = try? Data(contentsOf: info),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              (json["size"] as? NSNumber)?.int64Value == size
        else { return nil }
        let name = json["name"] as? String ?? f.lastPathComponent
        return PreparedModel(url: f, name: name, sizeBytes: size, source: .imported, copyMs: 0)
    }

    /// The bundled model is read in place: the app bundle is signed, and the engine maps the file.
    private func bundledModel() throws -> PreparedModel {
        guard let dir = bundled else { throw ModelError(.noModel) }
        return try manifestModel(source: .bundled, missing: .noModel) { dir.appendingPathComponent($0) }
    }

    /// The hosted model, read in place once `hosted.ensureLocal` has returned; throws `damaged` when its files are
    /// incomplete.
    public func hostedModel() throws -> PreparedModel {
        guard let hosted else { throw ModelError(.noModel) }
        return try manifestModel(source: .hosted, missing: .damaged) { try hosted.url(for: "models/" + $0) }
    }

    /// A model described by `model.json` in a `models` folder whose files `resolve` finds; `missing` is the error when
    /// there is no readable manifest.
    private func manifestModel(source: PreparedModel.Source, missing: ModelError.Kind,
                               resolve: (String) throws -> URL) throws -> PreparedModel {
        guard let manifestURL = try? resolve("model.json"),
              let data = try? Data(contentsOf: manifestURL),
              let manifest = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let file = manifest["file"] as? String,
              let expected = (manifest["size"] as? NSNumber)?.int64Value
        else { throw ModelError(missing) }
        guard let url = try? resolve(file), let size = Self.size(of: url), size == expected else {
            throw ModelError(.damaged, bytes: expected)
        }
        var terms: [String: URL] = [:]
        for name in Self.termFiles {
            if let u = try? resolve(name), Self.size(of: u) != nil { terms[name] = u }
        }
        let name = manifest["name"] as? String ?? file
        return PreparedModel(url: url, name: name, sizeBytes: size, source: source, copyMs: 0, terms: terms)
    }

    private func createDir() throws {
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            throw ModelError(.io)
        }
        #if canImport(Darwin)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var d = dir
        try? d.setResourceValues(values)
        #endif
    }

    /// Writes `head` and the rest of `input` to `target` through a temporary file, after checking the free space
    /// when the size is known. Returns the number of bytes written.
    private func copy(head: Data, from input: FileHandle, to target: URL, size: Int64?,
                      onProgress: (Double) -> Void) throws -> Int64 {
        if let size {
            let needed = size + Self.spaceMargin
            if let free = freeSpace(dir), free < needed { throw ModelError(.notEnoughSpace, bytes: needed) }
        }
        let tmp = URL(fileURLWithPath: target.path + ".tmp")
        var written: Int64 = 0
        var ok = false
        defer { if !ok { try? FileManager.default.removeItem(at: tmp) } }
        do {
            guard FileManager.default.createFile(atPath: tmp.path, contents: nil) else { throw ModelError(.io) }
            let output = try FileHandle(forWritingTo: tmp)
            defer { try? output.close() }
            try output.write(contentsOf: head)
            written += Int64(head.count)
            var percent = -1
            while true {
                let chunk = try input.read(upToCount: Self.chunk) ?? Data()
                if chunk.isEmpty { break }
                try output.write(contentsOf: chunk)
                written += Int64(chunk.count)
                if let size {
                    let p = Int(written * 100 / size)
                    if p != percent {
                        percent = p
                        onProgress(min(Double(written) / Double(size), 1))
                    }
                }
            }
            try output.synchronize()
        } catch let e as ModelError {
            throw e
        } catch {
            throw ModelError(.io, bytes: written)
        }
        if let size, written != size { throw ModelError(.damaged, bytes: written) }
        guard rename(tmp.path, target.path) == 0 else { throw ModelError(.io, bytes: written) }
        ok = true
        return written
    }

    /// Free space for files the user asked for, on the volume of `url`; nil when unknown.
    public static func availableCapacity(_ url: URL) -> Int64? {
        #if os(iOS) || os(macOS)
        let probe = FileManager.default.fileExists(atPath: url.path) ? url : url.deletingLastPathComponent()
        return try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
        #else
        return nil
        #endif
    }

    static func size(of url: URL) -> Int64? {
        // a link counts with the size of its file (the speech models' links, AsrModelStore)
        let url = url.resolvingSymlinksInPath()
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue,
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        else { return nil }
        return Int64(size)
    }

    /// The model's terms that go with every copy of it (VoxNexus MT Community License 1.0, section 5.1).
    public static let termFiles = ["LICENSE", "NOTICE", "GEMMA_TERMS"]
    static let imported = "imported.gguf"
    static let importedInfo = "imported.json"
    static let spaceMargin: Int64 = 64 << 20
    static let chunk = 4 << 20
}
