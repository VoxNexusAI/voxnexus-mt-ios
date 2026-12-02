import BackgroundAssets
import ExtensionFoundation
import StoreKit

/// The downloader extension of the Apple-hosted asset pack (AppleHostedModel): the system runs it to download the
/// model with the app and to update it when the app is not running. The system implementation does everything; the
/// download policy is in assets/Manifest.json.
@main
struct DownloaderExtension: StoreDownloaderExtension {
    func shouldDownload(_ assetPack: AssetPack) -> Bool {
        true
    }
}
