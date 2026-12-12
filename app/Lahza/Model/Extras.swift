import CoreImage
import CoreLocation
import Foundation
import ImageIO
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - stats + achievements

/// On-device shooting stats (never leave the phone): first photo, shutter count, days used, streaks,
/// most used style, and a few badges.
final class StatsStore: ObservableObject {
    private let d = UserDefaults.standard
    @Published private(set) var firstShot: Date?
    @Published private(set) var shutterCount: Int
    @Published private(set) var videoCount: Int
    @Published private(set) var selfieCount: Int
    @Published private(set) var days: [String]
    @Published private(set) var lookCounts: [String: Int]
    @Published private(set) var nightShots: Int

    init() {
        if LaunchArgs.has("--reset") {
            for k in ["st.first", "st.count", "st.video", "st.selfie", "st.days", "st.looks", "st.night"] { d.removeObject(forKey: k) }
        }
        firstShot = d.object(forKey: "st.first") as? Date
        shutterCount = d.integer(forKey: "st.count")
        videoCount = d.integer(forKey: "st.video")
        selfieCount = d.integer(forKey: "st.selfie")
        days = d.stringArray(forKey: "st.days") ?? []
        lookCounts = (d.dictionary(forKey: "st.looks") as? [String: Int]) ?? [:]
        nightShots = d.integer(forKey: "st.night")
        markToday()
    }

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    func markToday() {
        let t = Self.dayFormat.string(from: Date())
        if !days.contains(t) {
            days.append(t)
            if days.count > 800 { days.removeFirst(days.count - 800) }
            d.set(days, forKey: "st.days")
        }
    }

    func recordShot(look: String, video: Bool, front: Bool) {
        if firstShot == nil { firstShot = Date(); d.set(firstShot, forKey: "st.first") }
        shutterCount += 1; d.set(shutterCount, forKey: "st.count")
        if video { videoCount += 1; d.set(videoCount, forKey: "st.video") }
        if front { selfieCount += 1; d.set(selfieCount, forKey: "st.selfie") }
        lookCounts[look, default: 0] += 1; d.set(lookCounts, forKey: "st.looks")
        let h = Calendar.current.component(.hour, from: Date())
        if h >= 22 || h < 5 { nightShots += 1; d.set(nightShots, forKey: "st.night") }
        markToday()
    }

    var daysUsed: Int { days.count }

    private var dayDates: [Date] { days.compactMap { Self.dayFormat.date(from: $0) }.sorted() }

    var currentStreak: Int {
        let cal = Calendar(identifier: .gregorian)
        var set = Set(days)
        var n = 0
        var day = Date()
        while set.contains(Self.dayFormat.string(from: day)) {
            set.remove(Self.dayFormat.string(from: day))
            n += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return n
    }

    var maxStreak: Int {
        let cal = Calendar(identifier: .gregorian)
        var best = 0, run = 0
        var last: Date?
        for dt in dayDates {
            if let l = last, let next = cal.date(byAdding: .day, value: 1, to: l), cal.isDate(next, inSameDayAs: dt) { run += 1 } else { run = 1 }
            best = max(best, run)
            last = dt
        }
        return best
    }

    var mostUsedLook: String? { lookCounts.max(by: { $0.value < $1.value })?.key }

    struct Badge: Identifiable {
        let id: String
        let icon: String
        let progress: Double
        var done: Bool { progress >= 1 }
        var title: String { L("ach.\(id)") }
        var detail: String { L("ach.\(id).s") }
    }

    var badges: [Badge] {
        let tried = Double(lookCounts.keys.filter { !$0.hasPrefix("custom_") }.count)
        return [
            Badge(id: "first", icon: "camera.fill", progress: min(1, Double(shutterCount))),
            Badge(id: "ten", icon: "photo.stack.fill", progress: min(1, Double(shutterCount) / 10)),
            Badge(id: "hundred", icon: "rosette", progress: min(1, Double(shutterCount) / 100)),
            Badge(id: "styles", icon: "paintpalette.fill", progress: min(1, tried / 8)),
            Badge(id: "streak", icon: "flame.fill", progress: min(1, Double(maxStreak) / 3)),
            Badge(id: "night", icon: "moon.stars.fill", progress: min(1, Double(nightShots))),
            Badge(id: "selfie", icon: "person.crop.circle.fill", progress: min(1, Double(selfieCount))),
            Badge(id: "video", icon: "video.fill", progress: min(1, Double(videoCount))),
        ]
    }
}

// MARK: - location (only to tag your own photos, when you allow it)

final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationService()
    private let manager = CLLocationManager()
    private(set) var last: CLLocation?
    private var running = false
    private var onAuth: ((Bool) -> Void)?
    @Published private(set) var status: CLAuthorizationStatus

    override init() {
        status = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 50
    }

    var authorized: Bool { status == .authorizedWhenInUse || status == .authorizedAlways }

    /// Shows the system prompt once; calls back when the user answered (or right away if already decided).
    func request(_ done: @escaping (Bool) -> Void) {
        if status != .notDetermined { done(authorized); return }
        onAuth = done
        manager.requestWhenInUseAuthorization()
    }

    /// Build 63: access was refused (or restricted): only the Settings app can turn it back on.
    var denied: Bool { status == .denied || status == .restricted }

    func start() {
        guard authorized, !running else { return }
        running = true
        manager.startUpdatingLocation()
    }

    func stop() {
        guard running else { return }
        running = false
        manager.stopUpdatingLocation()
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        status = m.authorizationStatus
        if status != .notDetermined, let cb = onAuth {
            onAuth = nil
            cb(authorized)
        }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let l = locations.last { last = l }
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}
}

/// Writes GPS metadata into a JPEG/HEIC (keeps everything else).
enum GeoTag {
    static func add(_ loc: CLLocation, to data: Data) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil), let type = CGImageSourceGetType(src),
              var props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any] else { return nil }
        let c = loc.coordinate
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd"
        let t = DateFormatter()
        t.timeZone = TimeZone(identifier: "UTC")
        t.locale = Locale(identifier: "en_US_POSIX")
        t.dateFormat = "HH:mm:ss.SS"
        props[kCGImagePropertyGPSDictionary as String] = [
            kCGImagePropertyGPSLatitude as String: abs(c.latitude),
            kCGImagePropertyGPSLatitudeRef as String: c.latitude >= 0 ? "N" : "S",
            kCGImagePropertyGPSLongitude as String: abs(c.longitude),
            kCGImagePropertyGPSLongitudeRef as String: c.longitude >= 0 ? "E" : "W",
            kCGImagePropertyGPSAltitude as String: abs(loc.altitude),
            kCGImagePropertyGPSAltitudeRef as String: loc.altitude < 0 ? 1 : 0,
            kCGImagePropertyGPSHPositioningError as String: loc.horizontalAccuracy,
            kCGImagePropertyGPSDateStamp as String: f.string(from: loc.timestamp),
            kCGImagePropertyGPSTimeStamp as String: t.string(from: loc.timestamp),
        ] as [String: Any]
        props[kCGImageDestinationLossyCompressionQuality as String] = 0.94
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, type, 1, nil) else { return nil }
        CGImageDestinationAddImageFromSource(dest, src, 0, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}

// MARK: - look swatches + .cube import

enum LookSwatch {
    private static var cache: [String: UIImage] = [:]

    /// The bundled swatch, or the demo picture through the look (imported looks).
    static func image(_ id: String) -> UIImage? {
        if let i = cache[id] { return i }
        if let i = Art.image("look_\(id).jpg") { cache[id] = i; return i }
        guard let i = sample(id, maxPixel: 240) else { return nil }
        cache[id] = i
        return i
    }

    /// The sample picture rendered with a look (Styles detail page).
    static func sample(_ id: String, maxPixel: CGFloat = 900) -> UIImage? {
        guard let url = Bundle.main.url(forResource: "demo_scene", withExtension: "jpg"), let ci = CIImage(contentsOf: url) else { return nil }
        let s = min(1, maxPixel / max(ci.extent.width, ci.extent.height))
        let small = ci.transformed(by: CGAffineTransform(scaleX: s, y: s))
        let out = LookLibrary.shared.apply(small, lookID: id)
        guard let cg = SharedCI.context.createCGImage(out, from: small.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

enum CubeImport {
    enum Failure: Error { case unreadable, noSize, badData }

    /// Parses an Adobe/Resolve .cube 3D LUT (LUT_3D_SIZE 2...65) into CIColorCube float data.
    static func parse(_ text: String) throws -> (dim: Int, data: Data) {
        var dim = 0
        var values: [Float] = []
        var dmin: [Float] = [0, 0, 0], dmax: [Float] = [1, 1, 1]
        for raw in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard let head = parts.first else { continue }
            if head == "LUT_3D_SIZE", parts.count > 1 { dim = Int(parts[1]) ?? 0; continue }
            if head == "DOMAIN_MIN", parts.count > 3 { dmin = parts[1...3].compactMap { Float($0) }; continue }
            if head == "DOMAIN_MAX", parts.count > 3 { dmax = parts[1...3].compactMap { Float($0) }; continue }
            if head.first?.isLetter == true { continue }
            let f = parts.prefix(3).compactMap { Float($0) }
            if f.count == 3 { values.append(contentsOf: f) }
        }
        guard (2...65).contains(dim) else { throw Failure.noSize }
        guard values.count == dim * dim * dim * 3, dmin.count == 3, dmax.count == 3 else { throw Failure.badData }
        var rgba = [Float](repeating: 1, count: dim * dim * dim * 4)
        for i in 0..<(dim * dim * dim) {
            for c in 0..<3 {
                let span = max(1e-6, dmax[c] - dmin[c])
                rgba[i * 4 + c] = max(0, min(1, (values[i * 3 + c] - dmin[c]) / span))
            }
        }
        return (dim, rgba.withUnsafeBufferPointer { Data(buffer: $0) })
    }

    static func importFile(_ url: URL) throws -> Look {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) else { throw Failure.unreadable }
        let (dim, data) = try parse(text)
        let title = url.deletingPathExtension().lastPathComponent
        return LookLibrary.shared.addCustom(title: String(title.prefix(24)), dimension: dim, data: data)
    }

    static var types: [UTType] {
        var t: [UTType] = []
        if let c = UTType(filenameExtension: "cube") { t.append(c) }
        t.append(.data)
        return t
    }
}
