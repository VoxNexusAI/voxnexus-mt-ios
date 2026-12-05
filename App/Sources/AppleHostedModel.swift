import BackgroundAssets
import Darwin
import Foundation
import System
import VoxNexusMTCore

/// The model as an Apple-hosted asset pack (Background Assets). The system downloads it from Apple's servers with
/// the app (essential download policy, assets/Manifest.json) and keeps it up to date; the app itself makes no network
/// connection. The pack holds `models/` as scripts/make-asset-pack.sh lays it out: model.json, the GGUF and the
/// model's terms. TestFlight and App Store builds only: other builds have no asset pack unless a mock server serves
/// one (README, Model).
struct AppleHostedModel: HostedModel {
    static let assetPackID = "model"

    func ensureLocal(onProgress: @escaping @Sendable (Double) -> Void) async throws -> Int? {
        try await local(latest: false, onProgress: onProgress)
    }

    /// The newest version of the pack, e.g. with the speech models when the one on the device predates them (the
    /// system updates a pack in the background, but not at once). From iOS 26.4 `ensureLocalAvailability` waits for
    /// it; before, a check for updates schedules the download and its status updates tell when it is done.
    func update(onProgress: @escaping @Sendable (Double) -> Void) async throws -> Int? {
        if #available(iOS 26.4, *) { return try await local(latest: true, onProgress: onProgress) }
        let manager = AssetPackManager.shared
        let done = Task { () -> (any Error)? in
            for await update in manager.statusUpdates(forAssetPackWithID: Self.assetPackID) {
                switch update {
                case let .downloading(_, progress): onProgress(progress.fractionCompleted)
                case let .failed(_, error): return error
                default: break
                }
            }
            return nil
        }
        let (updating, _) = try await manager.checkForUpdates()
        if updating.contains(Self.assetPackID) {
            if let error = await done.value { throw error }
        } else {
            done.cancel()
        }
        return try await local(latest: false, onProgress: onProgress)
    }

    /// Returns the version of the pack (`localVersion(ofAssetPackWithID:)` needs iOS 27.2).
    private func local(latest: Bool, onProgress: @escaping @Sendable (Double) -> Void) async throws -> Int? {
        let manager = AssetPackManager.shared
        let updates = Task {
            for await update in manager.statusUpdates(forAssetPackWithID: Self.assetPackID) {
                if case let .downloading(_, progress) = update { onProgress(progress.fractionCompleted) }
            }
        }
        defer { updates.cancel() }
        let pack = try await manager.assetPack(withID: Self.assetPackID)
        if latest {
            if #available(iOS 26.4, *) {
                try await manager.ensureLocalAvailability(of: pack, requireLatestVersion: true)
            } else {
                try await manager.ensureLocalAvailability(of: pack)
            }
        } else {
            try await manager.ensureLocalAvailability(of: pack)
        }
        onProgress(1)
        return pack.version
    }

    /// The engine opens the model by path. `url(for:)` gives one; should the file not be readable there, the path
    /// of a descriptor that Background Assets opens is used instead.
    func url(for path: String) throws -> URL {
        let manager = AssetPackManager.shared
        let url = try manager.url(for: FilePath(path))
        if FileManager.default.isReadableFile(atPath: url.path) { return url }
        let fd = try manager.descriptor(for: FilePath(path), searchingInAssetPackWithID: Self.assetPackID)
        defer { try? fd.close() }
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd.rawValue, F_GETPATH, &buf) != -1 else { throw CocoaError(.fileReadUnknown) }
        let resolved = URL(fileURLWithPath: String(cString: buf))
        AppSetup.log("asset pack: \(path) read through its descriptor path")
        return resolved
    }
}
