import Foundation
import CoreLocation

/// What happens to a finished shot after it is in the album: one Photos add per shot (framed print by default,
/// date stamp, location, keep-original), off the main thread. Moved out of the camera state machine (SPEC §11.1).
enum PrintPipeline {
    static func save(_ m: CapturedMedia, item: RollItem, strip: Bool, frame: PrintFrame, settings: AppSettings, location loc0: CLLocation?, roll: RollStore) {
        // build 40: Settings > Saving > Save to Photos off: the shot stays in the Lahza album only
        if !settings.autoSave {
            if let raw = m.rawURL { try? FileManager.default.removeItem(at: raw) }
            if let v = m.fileURL { try? FileManager.default.removeItem(at: v) }
            return
        }
        let stamp: Date? = settings.dateStamp && m.kind == .photo && m.rawURL == nil && !strip ? item.date : nil
        let keepOriginal = settings.saveOriginal
        // exactly one Photos add per shot (PhotoSaver skips the library itself in demo runs)
        // Photos gets the whole print with its white frame (Settings > Capture > Print frame, default on).
        // RAW shots keep the original so the RAW pair stays intact.
        if settings.printFrame, m.kind == .photo, m.rawURL == nil, !strip {
            let loc = settings.embedLocation ? loc0 : nil
            DispatchQueue.global(qos: .userInitiated).async { [weak roll] in
                var out = PrintExport.framedMedia(m, frame: frame, stamp: stamp) ?? m
                if let loc, let d = out.data, let tagged = GeoTag.add(loc, to: d) {
                    out = CapturedMedia(kind: out.kind, data: tagged, fileURL: nil, rawURL: nil, fileExtension: out.fileExtension,
                                        lookID: out.lookID, thumbnail: out.thumbnail)
                }
                PhotoSaver.save(out) { asset in
                    DispatchQueue.main.async { roll?.setAsset(item.id, asset) }
                }
                // build 40: Settings > Saving > Keep the original too
                if keepOriginal { PhotoSaver.save(m) { _ in } }
            }
            return
        }
        let plainLoc = settings.embedLocation ? loc0 : nil
        DispatchQueue.global(qos: .userInitiated).async { [weak roll] in
            var plain = m
            // build 40: Settings > Prints > Date stamp, burned into the saved photo (off the main thread)
            if let stamp, var st = DateStamp.stampedMedia(m, date: stamp) {
                if let plainLoc, let d = st.data, let tagged = GeoTag.add(plainLoc, to: d) {
                    st = CapturedMedia(kind: .photo, data: tagged, fileURL: nil, rawURL: nil, fileExtension: st.fileExtension,
                                       lookID: st.lookID, thumbnail: st.thumbnail)
                }
                plain = st
            }
            PhotoSaver.save(plain) { asset in
                DispatchQueue.main.async {
                    roll?.setAsset(item.id, asset)
                    if let raw = m.rawURL { try? FileManager.default.removeItem(at: raw) }
                    if let v = m.fileURL { try? FileManager.default.removeItem(at: v) }
                }
            }
        }
    }
}
