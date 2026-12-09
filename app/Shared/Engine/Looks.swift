import CoreImage
import Foundation

/// One film look: an original 3D LUT authored for Lahza (tools/make_assets.py).
struct Look: Identifiable, Hashable {
    let id: String
    let code: String

    var name: String { L("look.\(id)") }
    var note: String { L("look.\(id).note") }
}

final class LookLibrary {
    static let shared = LookLibrary()
    static let dimension = 33

    let looks: [Look] = [
        Look(id: "natural", code: "01"),
        Look(id: "baghdad_dusk", code: "02"),
        Look(id: "desert_gold", code: "03"),
        Look(id: "tigris_night", code: "04"),
        Look(id: "silver60", code: "05"),
        Look(id: "souq_brass", code: "06"),
        Look(id: "palm_grove", code: "07"),
        Look(id: "basra_haze", code: "08"),
    ]

    private var cache: [String: Data] = [:]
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
        guard let url = Bundle.main.url(forResource: id, withExtension: "lut"),
              let d = try? Data(contentsOf: url) else { return nil }
        cache[id] = d
        return d
    }

    /// A fresh filter each call is thread safe; callers on one queue can keep their own.
    func makeFilter(for id: String) -> CIFilter? {
        guard let d = data(for: id), let f = CIFilter(name: "CIColorCubeWithColorSpace") else { return nil }
        f.setValue(Self.dimension, forKey: "inputCubeDimension")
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
