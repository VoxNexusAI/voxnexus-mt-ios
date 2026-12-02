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

    /// Returns the version of the pack (`localVersion(ofAssetPackWithID:)` needs iOS 27.2).
    func ensureLocal(onProgress: @escaping @Sendable (Double) -> Void) async throws -> Int? {
        let manager = AssetPackManager.shared
        let updates = Task {
            for await update in manager.statusUpdates(forAssetPackWithID: Self.assetPackID) {
                if case let .downloading(_, progress) = update { onProgress(progress.fractionCompleted) }
            }
        }
        defer { updates.cancel() }
        let pack = try await manager.assetPack(withID: Self.assetPackID)
        try await manager.ensureLocalAvailability(of: pack)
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
