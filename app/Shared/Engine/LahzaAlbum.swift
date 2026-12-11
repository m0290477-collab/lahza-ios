import Foundation
import Photos

/// Build 40 (Settings > Saving > "Lahza" album): saved shots also go into an album named Lahza in Photos.
/// Off by default; turning it on asks for full library access (an album can't be made with add-only access).
enum LahzaAlbum {
    static let title = "Lahza"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: "photosAlbum") }

    static var hasAccess: Bool {
        let s = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return s == .authorized || s == .limited
    }

    static func requestAccess(_ done: @escaping (Bool) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { s in
            DispatchQueue.main.async { done(s == .authorized || s == .limited) }
        }
    }

    private static func find() -> PHAssetCollection? {
        let o = PHFetchOptions()
        o.predicate = NSPredicate(format: "title = %@", title)
        return PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: o).firstObject
    }

    /// Adds a just-saved asset to the album (made the first time). Quietly does nothing without access.
    static func add(_ assetID: String) {
        guard enabled, !LaunchArgs.demo, hasAccess else { return }
        DispatchQueue.global(qos: .utility).async {
            if find() == nil {
                try? PHPhotoLibrary.shared().performChangesAndWait {
                    _ = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
                }
            }
            guard let album = find(),
                  let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject else { return }
            PHPhotoLibrary.shared().performChanges({
                PHAssetCollectionChangeRequest(for: album)?.addAssets([asset] as NSArray)
            }, completionHandler: nil)
        }
    }
}
