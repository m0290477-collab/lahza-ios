import Combine
import Foundation
import ImageIO
import SwiftUI
import UIKit

final class AppSettings: ObservableObject {
    private let d = UserDefaults.standard

    /// Self-timer in seconds: 0 (off), 3 or 10.
    @Published var timer: Int { didSet { d.set(timer, forKey: "timer") } }
    @Published var sounds: Bool { didSet { d.set(sounds, forKey: "sounds") } }
    @Published var haptics: Bool { didSet { d.set(haptics, forKey: "haptics") } }
    @Published var zebra: Bool { didSet { d.set(zebra, forKey: "zebra") } }
    @Published var peaking: Bool { didSet { d.set(peaking, forKey: "peaking") } }
    @Published var histogram: Bool { didSet { d.set(histogram, forKey: "histogram") } }
    @Published var grid: Bool { didSet { d.set(grid, forKey: "grid") } }
    @Published var heif: Bool { didSet { d.set(heif, forKey: "heif") } }
    @Published var raw: Bool { didSet { d.set(raw, forKey: "raw") } }
    @Published var onboarded: Bool { didSet { d.set(onboarded, forKey: "onboarded") } }
    @Published var lookID: String { didSet { d.set(lookID, forKey: "lookID") } }
    @Published var hiddenLooks: [String] { didSet { d.set(hiddenLooks, forKey: "hiddenLooks") } }
    @Published var mirrorSelfie: Bool { didSet { d.set(mirrorSelfie, forKey: "mirrorSelfie") } }
    @Published var hdr: Bool { didSet { d.set(hdr, forKey: "hdr") } }
    @Published var maxResolution: Bool { didSet { d.set(maxResolution, forKey: "maxResolution") } }
    @Published var embedLocation: Bool { didSet { d.set(embedLocation, forKey: "embedLocation") } }
    /// Saved and shared photos get the white instant-print frame (default on); off = the photo only.
    @Published var printFrame: Bool { didSet { d.set(printFrame, forKey: "printFrame") } }
    /// Build 17 (owner: a different intro each time the app opens): play the next intro video at every cold launch.
    @Published var introEveryLaunch: Bool { didSet { d.set(introEveryLaunch, forKey: "introEveryLaunch") } }
    /// Build 18: prints take the selected camera's frame (off: the plain white frame).
    @Published var themedFrames: Bool { didSet { d.set(themedFrames, forKey: "themedFrames") } }
    /// Photo fun: shaking the phone speeds up a developing print (light haptics while you shake).
    @Published var shakeDevelop: Bool { didSet { d.set(shakeDevelop, forKey: "shakeDevelop") } }
    /// Build 40 (Settings): every shot goes to Photos (off: it stays in the Lahza album only).
    @Published var autoSave: Bool { didSet { d.set(autoSave, forKey: "autoSave") } }
    /// Build 40: with the print frame on, the unframed original is saved to Photos too.
    @Published var saveOriginal: Bool { didSet { d.set(saveOriginal, forKey: "saveOriginal") } }
    /// Build 40: saved shots also go into a "Lahza" album in Photos (needs full library access).
    @Published var photosAlbum: Bool { didSet { d.set(photosAlbum, forKey: "photosAlbum") } }
    /// Build 40: a film-style date stamp on saved / shared prints and in the album.
    @Published var dateStamp: Bool { didSet { d.set(dateStamp, forKey: "dateStamp") } }
    @Published var dateStampStyle: Int { didSet { d.set(dateStampStyle, forKey: "dateStampStyle") } }
    /// Build 40: the camera the app opens with ("" = the last one used).
    @Published var launchCamera: String { didSet { d.set(launchCamera, forKey: "launchCamera") } }

    /// Default values of every user setting (Reset all settings puts these back).
    static let defaults: [String: Any] = ["sounds": true, "haptics": true, "histogram": false, "grid": false,
                              "heif": true, "zebra": false, "peaking": false, "raw": false, "timer": 0,
                              "mirrorSelfie": true, "hdr": true, "maxResolution": true, "embedLocation": true, "printFrame": true,
                              "introEveryLaunch": true, "themedFrames": true, "shakeDevelop": true, "autoSave": true, "saveOriginal": false,
                              "photosAlbum": false, "dateStamp": false, "dateStampStyle": 0, "launchCamera": "",
                              "filmPack": false, "soundPrints": false]

    /// Photo fun: film packs of 10 prints with a counter (off by default; off never blocks a shot).
    @Published var filmPack: Bool { didSet { d.set(filmPack, forKey: "filmPack") } }
    /// Photo fun: record ~3 s of sound with each print (asks for the microphone when turned on).
    @Published var soundPrints: Bool { didSet { d.set(soundPrints, forKey: "soundPrints") } }

    init() {
        if LaunchArgs.has("--reset"), let bid = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bid)
        }
        let d = UserDefaults.standard
        d.register(defaults: Self.defaults)
        // Build 8: the viewfinder aids start clean once (grid, histogram, zebra and focus peaking were left on)
        if !d.bool(forKey: "b8.aidsReset") {
            for k in ["grid", "histogram", "zebra", "peaking"] { d.set(false, forKey: k) }
            d.set(true, forKey: "b8.aidsReset")
        }
        timer = [0, 3, 10].contains(d.integer(forKey: "timer")) ? d.integer(forKey: "timer") : 0
        sounds = d.bool(forKey: "sounds")
        haptics = d.bool(forKey: "haptics")
        zebra = d.bool(forKey: "zebra")
        peaking = d.bool(forKey: "peaking")
        histogram = d.bool(forKey: "histogram")
        grid = d.bool(forKey: "grid")
        heif = d.bool(forKey: "heif")
        raw = d.bool(forKey: "raw")
        onboarded = d.bool(forKey: "onboarded")
        lookID = d.string(forKey: "lookID") ?? "natural"
        hiddenLooks = d.stringArray(forKey: "hiddenLooks") ?? []
        mirrorSelfie = d.bool(forKey: "mirrorSelfie")
        hdr = d.bool(forKey: "hdr")
        maxResolution = d.bool(forKey: "maxResolution")
        embedLocation = d.bool(forKey: "embedLocation")
        // build 63 (owner: "Embed location must be on, or ask to turn it on"): on by default, and switched on once
        // for phones that had it off; Lahza asks for location access after the camera is up (CameraControls)
        if !d.bool(forKey: "b63.locationOn") {
            embedLocation = true
            d.set(true, forKey: "b63.locationOn")
        }
        printFrame = d.bool(forKey: "printFrame")
        introEveryLaunch = d.bool(forKey: "introEveryLaunch")
        themedFrames = d.bool(forKey: "themedFrames")
        shakeDevelop = d.bool(forKey: "shakeDevelop")
        autoSave = d.bool(forKey: "autoSave")
        saveOriginal = d.bool(forKey: "saveOriginal")
        photosAlbum = d.bool(forKey: "photosAlbum")
        dateStamp = d.bool(forKey: "dateStamp")
        dateStampStyle = d.integer(forKey: "dateStampStyle")
        launchCamera = d.string(forKey: "launchCamera") ?? ""
        if LaunchArgs.has("--date-stamp") { dateStamp = true }
        filmPack = d.bool(forKey: "filmPack")
        soundPrints = d.bool(forKey: "soundPrints")
        if LaunchArgs.has("--film-pack") { filmPack = true }
        if let v = LaunchArgs.value("-packLeft"), let n = Int(v) { UserDefaults.standard.set(n, forKey: "filmPackLeft") }
        if LaunchArgs.has("--photo-only") { printFrame = false }
        if LaunchArgs.has("--onboarded") { onboarded = true }
        if LaunchArgs.has("--no-onboard") { onboarded = false }
        if let t = LaunchArgs.value("-timer"), let v = Int(t) { timer = v }
    }
}

extension AppSettings {
    /// Build 40: every setting back to its default. The camera, the album, stats and onboarding are kept.
    func resetAll() {
        for k in Self.defaults.keys { d.removeObject(forKey: k) }
        let v = Self.defaults
        timer = 0
        sounds = v["sounds"] as! Bool; haptics = v["haptics"] as! Bool
        zebra = false; peaking = false; histogram = false; grid = false
        heif = true; raw = false; mirrorSelfie = true; hdr = true; maxResolution = true; embedLocation = true
        printFrame = true; introEveryLaunch = true; themedFrames = true; shakeDevelop = true
        autoSave = true; saveOriginal = false; photosAlbum = false; dateStamp = false; dateStampStyle = 0; launchCamera = ""
    }
}

struct RollItem: Codable, Identifiable, Equatable {
    let id: UUID
    let isVideo: Bool
    let file: String
    let thumb: String
    let date: Date
    let lookID: String
    var favorite: Bool
    var assetID: String?
    /// The file is a whole print (white frame included, e.g. stickers on the frame): drawn as it is.
    var framed: Bool?
    /// Build 18: the camera frame this print was made with (nil: the white frame of earlier builds).
    var frameSpec: PrintFrame? = nil
    /// Build 28: a whole-print file with no frame (the edited photo fills the print).
    var noFrame: Bool? = nil
    /// Photo fun: handwriting on the bottom border (fractions of the card width).
    var ink: [InkStroke]? = nil
    /// Photo fun: a photo-booth strip (the file is the whole tall strip, drawn as it is).
    var strip: Bool? = nil
    /// Photo fun: a few seconds of sound recorded with the shot (file name in the roll folder).
    var sound: String? = nil
    /// Photo fun: a time capsule; the print stays sealed until this moment.
    var unlockAt: Date? = nil
}

/// The in-app roll: copies of what you shot with Lahza (your library keeps its own copy).
final class RollStore: ObservableObject {
    @Published private(set) var items: [RollItem] = []
    let dir: URL
    private let indexURL: URL
    /// Health audit: was an unbounded dictionary (300 prints x ~0.5 MB stayed in memory for good).
    private let thumbs: NSCache<NSUUID, UIImage> = {
        let c = NSCache<NSUUID, UIImage>()
        c.totalCostLimit = 40 * 1_048_576
        return c
    }()
    /// Health audit: the index is written on a background queue, newest copy wins (was a JSON encode + atomic
    /// write on the main thread for every favourite, ink stroke save, decorate and shot).
    private let saveQueue = DispatchQueue(label: "lahza.roll.save", qos: .utility)

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        dir = base.appendingPathComponent("Roll", isDirectory: true)
        indexURL = dir.appendingPathComponent("index.json")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if LaunchArgs.has("--reset") { clearAll() }
        if LaunchArgs.has("--qa-plant-broken") { Self.plantBroken(indexURL, dir: dir) }
        items = Self.loadIndex(indexURL, dir: dir)
        // photo fun: re-draw the album when a time capsule opens
        capsuleSub = CapsuleClock.shared.$tick.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
        watchCapsules()
        Self.sweepTemporary()
    }

    /// Build 60 (owner: build 57 crashed on launch right after a video save was killed): the album index is read
    /// one print at a time, so one damaged entry never empties the album; an index that cannot be read at all is
    /// kept aside (index-damaged-<time>.json) instead of being overwritten by the next save; a video print whose
    /// clip is missing or empty (a save cut off mid-way) is left out of the album and its file moved to
    /// Roll/Quarantine. Nothing here force-unwraps or throws.
    private struct Lossy: Decodable {
        let item: RollItem?
        init(from decoder: Decoder) throws { item = try? RollItem(from: decoder) }
    }

    /// UI tests only (build 60): what a killed save can leave behind: an empty clip in the album, an entry that
    /// no longer decodes and a half-written export in the temporary folder.
    static func plantBroken(_ indexURL: URL, dir: URL) {
        let fm = FileManager.default
        var list = ((try? Data(contentsOf: indexURL)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [Any]) ?? []
        let id = UUID().uuidString
        fm.createFile(atPath: dir.appendingPathComponent("\(id).mp4").path, contents: Data())
        let fmt = ISO8601DateFormatter()
        list.insert(["id": id, "isVideo": true, "file": "\(id).mp4", "thumb": "\(id)_t.jpg",
                     "date": Date().timeIntervalSinceReferenceDate, "lookID": "natural", "favorite": false] as [String: Any], at: 0)
        list.insert(["broken": fmt.string(from: Date())], at: 0)
        if let d = try? JSONSerialization.data(withJSONObject: list) { try? d.write(to: indexURL, options: .atomic) }
        fm.createFile(atPath: fm.temporaryDirectory.appendingPathComponent("lahza-edit-\(id).mp4").path,
                      contents: Data(repeating: 0, count: 4096))
    }

    static func loadIndex(_ indexURL: URL, dir: URL) -> [RollItem] {
        let fm = FileManager.default
        guard let data = try? Data(contentsOf: indexURL), !data.isEmpty else { return [] }
        guard let raw = try? JSONDecoder().decode([Lossy].self, from: data) else {
            let stamp = Int(Date().timeIntervalSince1970)
            try? fm.copyItem(at: indexURL, to: dir.appendingPathComponent("index-damaged-\(stamp).json"))
            return []
        }
        var keep: [RollItem] = []
        for case let item? in raw.map({ $0.item }) {
            if item.isVideo {
                let u = dir.appendingPathComponent(item.file)
                let size = (try? fm.attributesOfItem(atPath: u.path)[.size] as? NSNumber)?.int64Value ?? 0
                if size <= 0 {
                    let q = dir.appendingPathComponent("Quarantine", isDirectory: true)
                    try? fm.createDirectory(at: q, withIntermediateDirectories: true)
                    if fm.fileExists(atPath: u.path) { try? fm.moveItem(at: u, to: q.appendingPathComponent(item.file)) }
                    continue
                }
            }
            keep.append(item)
        }
        return keep
    }

    /// Health audit: leftovers of interrupted recordings, exports, sound prints and shares in the temporary folder
    /// (a clip whose Photos save never called back stayed there for good). Only Lahza's own files older than a day.
    static func sweepTemporary() {
        DispatchQueue.global(qos: .background).async {
            let fm = FileManager.default
            let tmp = fm.temporaryDirectory
            guard let list = try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
            let cutoff = Date().addingTimeInterval(-24 * 3600)
            for u in list where u.lastPathComponent.hasPrefix("lahza-") || u.lastPathComponent == "LahzaExport" {
                // build 60: a half-written video save (lahza-edit-*) is never in use at launch: removed right away
                if u.lastPathComponent.hasPrefix("lahza-edit-") { try? fm.removeItem(at: u); continue }
                let d = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                if d < cutoff { try? fm.removeItem(at: u) }
            }
        }
    }

    private func cacheThumb(_ img: UIImage?, _ id: UUID) {
        guard let img else { thumbs.removeObject(forKey: id as NSUUID); return }
        let cost = img.cgImage.map { $0.bytesPerRow * $0.height } ?? 1
        thumbs.setObject(img, forKey: id as NSUUID, cost: cost)
    }

    private var capsuleSub: AnyCancellable?

    private func watchCapsules() {
        let dates = items.compactMap { $0.unlockAt }
        if Thread.isMainThread { CapsuleClock.shared.watch(dates) } else { DispatchQueue.main.async { CapsuleClock.shared.watch(dates) } }
    }

    func url(_ item: RollItem) -> URL { dir.appendingPathComponent(item.file) }

    func thumbnail(_ item: RollItem) -> UIImage? {
        if let t = thumbs.object(forKey: item.id as NSUUID) { return t }
        let img = Self.decodeThumb(dir.appendingPathComponent(item.thumb))
        cacheThumb(img, item.id)
        return img
    }

    /// Build 60 (owner: album tiles went white and re-drew on every grid / wall switch): a thumbnail is decoded
    /// once, downsampled to 600 px and fully decoded up front (CGImageSourceCreateThumbnailAtIndex), so the board
    /// never draws a lazily decoded JPEG. Thread safe (NSCache), so the album warms its cache off the main thread.
    static func decodeThumb(_ url: URL, maxPixel: Int = 600) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceShouldCacheImmediately: true,
                                     kCGImageSourceThumbnailMaxPixelSize: maxPixel]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// Build 60: decodes the album's thumbnails off the main thread before the board draws them.
    func warmThumbnails(_ list: [RollItem]) {
        let todo = list.prefix(40).filter { thumbs.object(forKey: $0.id as NSUUID) == nil }
        guard !todo.isEmpty else { return }
        let base = dir
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            for it in todo {
                guard let self, self.thumbs.object(forKey: it.id as NSUUID) == nil else { continue }
                if let img = Self.decodeThumb(base.appendingPathComponent(it.thumb)) { self.cacheThumb(img, it.id) }
            }
        }
    }

    func image(_ item: RollItem) -> UIImage? {
        guard !item.isVideo else { return thumbnail(item) }
        return UIImage(contentsOfFile: url(item).path) ?? thumbnail(item)
    }

    @discardableResult
    func add(_ media: CapturedMedia, framed: Bool = false, frame: PrintFrame? = nil) -> RollItem? {
        let id = UUID()
        let file = "\(id.uuidString).\(media.fileExtension)"
        let dest = dir.appendingPathComponent(file)
        do {
            if let d = media.data {
                try d.write(to: dest)
            } else if let src = media.fileURL {
                try FileManager.default.copyItem(at: src, to: dest)
            } else { return nil }
        } catch { return nil }
        let thumbName = "\(id.uuidString)_t.jpg"
        if let t = media.thumbnail, let jpg = t.jpegData(compressionQuality: 0.8) {
            try? jpg.write(to: dir.appendingPathComponent(thumbName))
            cacheThumb(t, id)
        }
        let item = RollItem(id: id, isVideo: media.kind == .video, file: file, thumb: thumbName, date: Date(),
                            lookID: media.lookID, favorite: false, assetID: nil, framed: framed ? true : nil,
                            frameSpec: frame)
        items.insert(item, at: 0)
        trim()
        save()
        return item
    }

    /// Puts a new file in place of a print (a decorated print replaces its plain one: one print per shot).
    @discardableResult
    func replace(_ id: UUID, with media: CapturedMedia, framed: Bool, frameSpec: PrintFrame? = nil, noFrame: Bool = false) -> RollItem? {
        guard let i = items.firstIndex(where: { $0.id == id }), let d = media.data else { return nil }
        let old = items[i]
        // build 14: the print keeps its id (an open print viewer kept the old id and lost its item, which left a
        // blank action bar); only the files get a new name
        let nid = old.id
        let tag = String(UUID().uuidString.prefix(8))
        let file = "\(nid.uuidString)-\(tag).\(media.fileExtension)"
        do { try d.write(to: dir.appendingPathComponent(file)) } catch { return nil }
        let thumbName = "\(nid.uuidString)-\(tag)_t.jpg"
        cacheThumb(nil, old.id)
        if let t = media.thumbnail, let jpg = t.jpegData(compressionQuality: 0.8) {
            try? jpg.write(to: dir.appendingPathComponent(thumbName))
            cacheThumb(t, nid)
        }
        if old.file != file { try? FileManager.default.removeItem(at: url(old)) }
        if old.thumb != thumbName { try? FileManager.default.removeItem(at: dir.appendingPathComponent(old.thumb)) }
        let item = RollItem(id: nid, isVideo: false, file: file, thumb: thumbName, date: old.date, lookID: old.lookID,
                            favorite: old.favorite, assetID: nil, framed: framed ? true : nil, frameSpec: frameSpec ?? old.frameSpec,
                            noFrame: noFrame ? true : nil)
        var kept = item
        // photo fun: the handwriting stays with the print when it is decorated / edited
        kept.ink = old.ink
        kept.strip = old.strip
        kept.sound = old.sound
        kept.unlockAt = old.unlockAt
        items[i] = kept
        save()
        return kept
    }

    /// Photo fun: the handwriting on a print's bottom border (empty clears it).
    func setInk(_ id: UUID, _ strokes: [InkStroke]) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].ink = strokes.isEmpty ? nil : strokes
        save()
    }

    /// Photo fun: moves a recorded sound into the roll and ties it to the print.
    func setSound(_ id: UUID, from url: URL) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { try? FileManager.default.removeItem(at: url); return }
        let name = "\(id.uuidString)_s.m4a"
        let dest = dir.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: dest)
        do { try FileManager.default.moveItem(at: url, to: dest) } catch { return }
        items[i].sound = name
        save()
    }

    func soundURL(_ item: RollItem) -> URL? { item.sound.map { dir.appendingPathComponent($0) } }

    /// Photo fun: seal a print until `date` (nil opens it).
    func setUnlock(_ id: UUID, _ date: Date?) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].unlockAt = date
        save()
        watchCapsules()
    }

    func markStrip(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].strip = true
        items[i].noFrame = true
        save()
    }

    /// Build 41: an edited clip in place of a video print (same id; the original clip is kept by the editor).
    @discardableResult
    func replaceVideo(_ id: UUID, with src: URL, thumbnail: UIImage?, framed: Bool, frameSpec: PrintFrame? = nil, noFrame: Bool = false) -> RollItem? {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return nil }
        let old = items[i]
        let tag = String(UUID().uuidString.prefix(8))
        let ext = src.pathExtension.isEmpty ? "mp4" : src.pathExtension
        let file = "\(id.uuidString)-\(tag).\(ext)"
        do { try FileManager.default.copyItem(at: src, to: dir.appendingPathComponent(file)) } catch { return nil }
        let thumbName = "\(id.uuidString)-\(tag)_t.jpg"
        cacheThumb(nil, id)
        if let t = thumbnail, let jpg = t.jpegData(compressionQuality: 0.8) {
            try? jpg.write(to: dir.appendingPathComponent(thumbName))
            cacheThumb(t, id)
        }
        if old.file != file { try? FileManager.default.removeItem(at: url(old)) }
        if old.thumb != thumbName { try? FileManager.default.removeItem(at: dir.appendingPathComponent(old.thumb)) }
        let item = RollItem(id: id, isVideo: true, file: file, thumb: thumbName, date: old.date, lookID: old.lookID,
                            favorite: old.favorite, assetID: nil, framed: framed ? true : nil, frameSpec: frameSpec ?? old.frameSpec,
                            noFrame: noFrame ? true : nil)
        items[i] = item
        save()
        return item
    }

    func setAsset(_ id: UUID, _ asset: String?) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].assetID = asset
        save()
    }

    func toggleFavorite(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].favorite.toggle()
        save()
    }

    func delete(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        let it = items.remove(at: i)
        EditSidecar.remove(self, it.id)
        if let snd = it.sound { try? FileManager.default.removeItem(at: dir.appendingPathComponent(snd)) }
        if it.unlockAt != nil { TimeCapsule.cancel(it.id) }
        try? FileManager.default.removeItem(at: url(it))
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(it.thumb))
        cacheThumb(nil, id)
        save()
    }

    /// Keeps the in-app roll at 300 prints. Health audit: favourites, sealed time capsules and prints with a sound
    /// are never the ones dropped (the oldest plain print goes; it was simply the last one, favourite or not).
    private func trim() {
        while items.count > 300 {
            guard let victim = items.last(where: { !$0.favorite && $0.unlockAt == nil && $0.sound == nil }) ?? items.last else { break }
            delete(victim.id)
        }
    }

    private func clearAll() {
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        items = []
    }

    private func save() {
        let snapshot = items
        let url = indexURL
        saveQueue.async {
            if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: url, options: .atomic) }
        }
    }
}

/// Health audit: a print's picture for the viewer, decoded off the main thread with ImageIO at the size the
/// screen needs (a 48 MP photo was decoded whole on the main thread, ~190 MB, on every re-draw), kept in a small
/// cache that empties itself under memory pressure.
enum PrintImages {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 48 * 1_048_576
        c.countLimit = 12
        return c
    }()

    static func cached(_ key: String) -> UIImage? { cache.object(forKey: key as NSString) }

    /// Decodes `url` to at most `maxPixel` on its long side; `bare` cuts the picture window out of a whole-print file.
    static func load(_ url: URL, maxPixel: Int, bare: Bool) async -> UIImage? {
        let key = "\(url.lastPathComponent)|\(maxPixel)|\(bare)" as NSString
        if let c = cache.object(forKey: key) { return c }
        let img: UIImage? = await Task.detached(priority: .userInitiated) {
            guard let img = decode(url, maxPixel: maxPixel) else { return nil }
            return bare ? PrintExport.photoOnly(fromFramed: img) : img
        }.value
        if let img, let cg = img.cgImage { cache.setObject(img, forKey: key, cost: cg.bytesPerRow * cg.height) }
        return img
    }

    /// ImageIO thumbnail of the file (any thread), decoded now, upright.
    static func decode(_ url: URL, maxPixel: Int) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixel),
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}
