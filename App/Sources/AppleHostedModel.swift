import BackgroundAssets
import Darwin
import Foundation
import os
import Security
import System
import VoxNexusMTCore

/// An Apple-hosted asset pack (Background Assets): the system downloads it from Apple's servers with the app (essential
/// download policy) and keeps it up to date; the app itself makes no network connection. The app has two:
/// `translation` holds `models/` (scripts/make-asset-pack.sh, assets/Manifest.json): model.json, the GGUF and the
/// model's terms; `speech` holds `asr/<language>/` (scripts/make-asr-asset-pack.sh, assets/Manifest-asr.json): the
/// speech models with their terms. Two packs, so that an update of one does not download the files of the other and
/// a pack new to an installed app is downloaded like a first one. TestFlight and App Store builds only: other builds
/// have no asset pack unless a mock server serves one (README, Model).
struct AppleHostedModel: HostedModel {
    static let translation = AppleHostedModel(assetPackID: "model")
    static let speech = AppleHostedModel(assetPackID: "asr")

    /// Whether the app may ask the system for its asset packs: Background Assets stops a process without a team ID
    /// with a fatal error. On the Mac that is a build that is not signed or signed to run locally (CI, a contributor
    /// without a team), which then uses imported or pushed models only; apps on an iPhone are always signed by a team.
    static let usable: Bool = {
        #if os(macOS)
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: UInt32(kSecCSSigningInformation)), &info)
                == errSecSuccess,
              let signing = info as? [String: Any]
        else { return false }
        return signing[kSecCodeInfoTeamIdentifier as String] is String
        #else
        return true
        #endif
    }()

    let assetPackID: String

    /// Returns the version of the pack when this call downloaded it, else nil: `assetPack(withID:)` gives the newest
    /// version on the server, which the pack on the device may predate (`localVersion(ofAssetPackWithID:)` needs
    /// iOS 27.2).
    func ensureLocal(onProgress: @escaping @Sendable (Double) -> Void) async throws -> Int? {
        let manager = AssetPackManager.shared
        let id = assetPackID
        let downloaded = OSAllocatedUnfairLock(initialState: false)
        let updates = Task {
            for await update in manager.statusUpdates(forAssetPackWithID: id) {
                switch update {
                case let .downloading(_, progress):
                    downloaded.withLock { $0 = true }
                    onProgress(progress.fractionCompleted)
                case .began, .finished:
                    downloaded.withLock { $0 = true }
                default:
                    break
                }
            }
        }
        defer { updates.cancel() }
        let pack = try await Self.assetPack(id, manager)
        AppSetup.log("asset pack \(id): v\(pack.version) on the server, making it local")
        try await manager.ensureLocalAvailability(of: pack)
        onProgress(1)
        return downloaded.withLock { $0 } ? pack.version : nil
    }

    /// `assetPack(withID:)` answers from the system's cached list of the app's asset packs when there is one, and that
    /// list may predate a pack new to an installed app (the speech models' pack): then it asks the server.
    private static func assetPack(_ id: String, _ manager: AssetPackManager) async throws -> AssetPack {
        do {
            return try await manager.assetPack(withID: id)
        } catch {
            AppSetup.log("asset pack \(id): \(error); asking the server for the app's asset packs")
            do {
                let (updating, removed) = try await manager.checkForUpdates()
                AppSetup.log("asset packs: updating \(updating.sorted()), removed \(removed.sorted())")
            } catch {
                AppSetup.log("asset packs: check for updates failed: \(error)")
            }
            return try await manager.assetPack(withID: id)
        }
    }

    /// Reads the file through the descriptor Background Assets opens, which works where its path cannot be read.
    func copy(_ path: String, to target: URL) throws {
        let source = try AssetPackManager.shared.descriptor(for: FilePath(path), searchingInAssetPackWithID: assetPackID)
        defer { try? source.close() }
        let out = try FileDescriptor.open(FilePath(target.path), .writeOnly, options: [.create, .truncate, .exclusiveCreate],
                                          permissions: [.ownerReadWrite, .groupRead, .otherRead])
        defer { try? out.close() }
        var buffer = [UInt8](repeating: 0, count: 1 << 20)
        while true {
            let n = try buffer.withUnsafeMutableBytes { try source.read(into: $0) }
            if n == 0 { break }
            try buffer.withUnsafeBytes { _ = try out.writeAll(UnsafeRawBufferPointer(rebasing: $0[0..<n])) }
        }
    }

    func size(of path: String) -> Int64? {
        guard let fd = try? AssetPackManager.shared.descriptor(for: FilePath(path), searchingInAssetPackWithID: assetPackID)
        else { return nil }
        defer { try? fd.close() }
        return try? fd.seek(offset: 0, from: .end)
    }

    /// The engine opens the model by path. `url(for:)` gives one; should the file not be readable there, the path
    /// of a descriptor that Background Assets opens is used instead.
    func url(for path: String) throws -> URL {
        let manager = AssetPackManager.shared
        let url = try manager.url(for: FilePath(path))
        if FileManager.default.isReadableFile(atPath: url.path) { return url }
        let fd = try manager.descriptor(for: FilePath(path), searchingInAssetPackWithID: assetPackID)
        defer { try? fd.close() }
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd.rawValue, F_GETPATH, &buf) != -1 else { throw CocoaError(.fileReadUnknown) }
        let resolved = URL(fileURLWithPath: String(cString: buf))
        AppSetup.log("asset pack: \(path) read through its descriptor path")
        return resolved
    }
}
