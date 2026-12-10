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
    /// The mood's emoji (dial centre, Styles list, print).
    var emoji: String { Look.emoji(id) }

    static func emoji(_ id: String) -> String {
        switch id {
        case "funny": return "😂"
        case "love": return "💖"
        case "hate": return "💢"
        case "luxury": return "👑"
        case "sad": return "🌧️"
        case "calm": return "🍃"
        case "dreamy": return "☁️"
        case "nostalgia": return "📼"
        case "party": return "🎉"
        case "mystery": return "🕵️"
        case "angry": return "😡"
        case "romantic_night": return "🌙"
        case "royal": return "🏰"
        case "chill": return "😎"
        case "energy": return "⚡"
        case "horror": return "👻"
        case "sunny": return "☀️"
        case "classic": return "🎞️"
        default: return "🙂"
        }
    }

    /// The mood's print-frame tint (hex) and the sticker set it suggests.
    static func frameHex(_ id: String) -> String {
        switch id {
        case "funny": return "#FFF3B0"
        case "love": return "#FFE1EA"
        case "hate": return "#2A1414"
        case "luxury": return "#F3E6C4"
        case "sad": return "#DCE4EE"
        case "calm": return "#E8F1EA"
        case "dreamy": return "#EFE6FA"
        case "nostalgia": return "#F2E7D3"
        case "party": return "#F9E0FF"
        case "mystery": return "#D9DEE0"
        case "angry": return "#FFD9CC"
        case "romantic_night": return "#E9DCF2"
        case "royal": return "#E4DDF7"
        case "chill": return "#DDF3F0"
        case "energy": return "#FFF0C9"
        case "horror": return "#CFD6CC"
        case "sunny": return "#FFF1D6"
        case "classic": return "#FFFFFF"
        default: return "#FFFFFF"
        }
    }

    static func stickerSet(_ id: String) -> String? {
        switch id {
        case "funny": return "funny"
        case "love": return "love"
        case "hate": return "rage"
        case "luxury": return "luxury"
        case "sad": return "rain"
        case "calm": return "nature"
        case "dreamy": return "sky"
        case "nostalgia": return "retro"
        case "party": return "party"
        case "mystery": return "mystery"
        case "angry": return "rage"
        case "romantic_night": return "love"
        case "royal": return "luxury"
        case "chill": return "summer"
        case "energy": return "sport"
        case "horror": return "spooky"
        case "sunny": return "summer"
        case "classic": return "retro"
        default: return nil
        }
    }
}

final class LookLibrary {
    static let shared = LookLibrary()
    static let dimension = 33

    // build 13 (owner, 2026-12-09): mood styles replace the film looks; Natural stays as the no-mood default
    private(set) var looks: [Look] = [
        Look(id: "natural", code: "00"),
        Look(id: "funny", code: "01"),
        Look(id: "love", code: "02"),
        Look(id: "hate", code: "03"),
        Look(id: "luxury", code: "04"),
        Look(id: "sad", code: "05"),
        Look(id: "calm", code: "06"),
        Look(id: "dreamy", code: "07"),
        Look(id: "nostalgia", code: "08"),
        Look(id: "party", code: "09"),
        Look(id: "mystery", code: "10"),
        Look(id: "angry", code: "11"),
        Look(id: "romantic_night", code: "12"),
        Look(id: "royal", code: "13"),
        Look(id: "chill", code: "14"),
        Look(id: "energy", code: "15"),
        Look(id: "horror", code: "16"),
        Look(id: "sunny", code: "17"),
        Look(id: "classic", code: "18"),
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
