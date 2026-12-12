import CoreImage
import Foundation

/// One film look: an original 3D LUT authored for Lahza (tools/make_assets.py).
struct Look: Identifiable, Hashable, Codable {
    let id: String
    let code: String
    /// Imported looks carry their file name; built-in looks are localized.
    var title: String? = nil
    var dimension: Int? = nil

    var name: String { title ?? L("look.\(id)") }
    var note: String { title == nil ? L("look.\(id).note") : L("look.custom.note") }
    var isCustom: Bool { title != nil }
}

final class LookLibrary {
    static let shared = LookLibrary()
    static let dimension = 33

    private(set) var looks: [Look] = [
        Look(id: "natural", code: "01"),
        Look(id: "baghdad_dusk", code: "02"),
        Look(id: "desert_gold", code: "03"),
        Look(id: "tigris_night", code: "04"),
        Look(id: "silver60", code: "05"),
        Look(id: "souq_brass", code: "06"),
        Look(id: "palm_grove", code: "07"),
        Look(id: "basra_haze", code: "08"),
        // build 19: the occasion cameras' own looks
        Look(id: "fireside", code: "09"),
        Look(id: "pumpkin_night", code: "10"),
        // build 20
        Look(id: "lantern_glow", code: "11"),
        Look(id: "frosting", code: "12"),
        // build 21
        Look(id: "eid_morning", code: "13"),
        Look(id: "veil", code: "14"),
        Look(id: "midnight_spark", code: "15"),
        // build 22
        Look(id: "crayon_pop", code: "16"),
        Look(id: "honor_roll", code: "17"),
        Look(id: "rose_glow", code: "18"),
    ]

    private var cache: [String: Data] = [:]

    private static var customDir: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent("Looks", isDirectory: true)
    }

    init() {
        guard let dir = Self.customDir, let d = try? Data(contentsOf: dir.appendingPathComponent("custom.json")),
              let list = try? JSONDecoder().decode([Look].self, from: d) else { return }
        looks.append(contentsOf: list)
    }

    /// Adds an imported .cube look (data: RGBA float cube, red fastest) and saves it.
    @discardableResult
    func addCustom(title: String, dimension: Int, data: Data) -> Look {
        let n = looks.filter { $0.isCustom }.count + 1
        let look = Look(id: "custom_" + UUID().uuidString.prefix(8).lowercased(), code: "C\(n)", title: title, dimension: dimension)
        if let dir = Self.customDir {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: dir.appendingPathComponent(look.id + ".lut"))
            lock.lock(); cache[look.id] = data; lock.unlock()
            looks.append(look)
            let custom = looks.filter { $0.isCustom }
            if let j = try? JSONEncoder().encode(custom) { try? j.write(to: dir.appendingPathComponent("custom.json")) }
        }
        return look
    }

    func removeCustom(_ id: String) {
        guard let dir = Self.customDir else { return }
        looks.removeAll { $0.id == id && $0.isCustom }
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(id + ".lut"))
        let custom = looks.filter { $0.isCustom }
        if let j = try? JSONEncoder().encode(custom) { try? j.write(to: dir.appendingPathComponent("custom.json")) }
    }
    private let lock = NSLock()
    private let sRGB = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    func index(of id: String) -> Int {
        looks.firstIndex(where: { $0.id == id }) ?? 0
    }

    func look(at index: Int) -> Look {
        looks[max(0, min(looks.count - 1, index))]
    }

    func data(for id: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        if let d = cache[id] { return d }
        let url = id.hasPrefix("custom_") ? Self.customDir?.appendingPathComponent(id + ".lut") : Bundle.main.url(forResource: id, withExtension: "lut")
        guard let url, let d = try? Data(contentsOf: url) else { return nil }
        cache[id] = d
        return d
    }

    /// A fresh filter each call is thread safe; callers on one queue can keep their own.
    func makeFilter(for id: String) -> CIFilter? {
        guard let d = data(for: id), let f = CIFilter(name: "CIColorCubeWithColorSpace") else { return nil }
        let dim = looks.first(where: { $0.id == id })?.dimension ?? Self.dimension
        f.setValue(dim, forKey: "inputCubeDimension")
        f.setValue(d, forKey: "inputCubeData")
        f.setValue(sRGB, forKey: "inputColorSpace")
        return f
    }

    func apply(_ image: CIImage, lookID: String) -> CIImage {
        guard let f = makeFilter(for: lookID) else { return image }
        f.setValue(image, forKey: kCIInputImageKey)
        return f.outputImage ?? image
    }
}
