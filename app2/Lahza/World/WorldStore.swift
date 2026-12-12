import Combine
import CoreText
import SwiftUI
import UIKit

/// The parts of a camera that take their own colour in Customize (C7).
enum PaintSlot: String, CaseIterable, Identifiable, Codable {
    case body, trim, bezel, lens, buttons, dial
    var id: String { rawValue }
    var title: String {
        switch self {
        case .body: return "Body"
        case .trim: return "Trim"
        case .bezel: return "Bezel"
        case .lens: return "Lens ring"
        case .buttons: return "Buttons"
        case .dial: return "Dial"
        }
    }
}

/// Publishes the current world. Theme switching never touches the capture session (SPEC §9): it swaps data,
/// one ~300 KB tile set (decoded off the main thread, neighbours prefetched) and the sound pack (loaded off main).
final class WorldStore: ObservableObject {
    static let shared = WorldStore()
    /// Posted with the camera's own look id when an occasion camera is picked, or "leave:<look>" when leaving it.
    static let ownLookNote = Notification.Name("lahza.world.ownLook")

    @Published private(set) var world: ThemeWorld
    /// Customize: sparse per-part colours on top of the world, saved per camera.
    @Published private(set) var patch: [PaintSlot: RGB] = [:]
    /// Bumped on every visible change (screens that cache drawings key on it).
    @Published private(set) var revision = 0

    private let key = "world.id"
    private let patchKey = "world.patch."

    private init() {
        let d = UserDefaults.standard
        if LaunchArgs.has("--reset") { d.removeObject(forKey: key) }
        var id = d.string(forKey: key)
        if id == nil, let old = d.data(forKey: "cameraTheme"),
           let j = try? JSONSerialization.jsonObject(with: old) as? [String: Any], let oid = j["id"] as? String {
            // migration from builds ≤ 66: keep the camera the person had picked
            id = oid
        }
        if let a = LaunchArgs.value("-theme") { id = a }
        let w = id.flatMap { WorldCatalog.world($0) } ?? WorldCatalog.fallback
        world = Pro.shared.isLocked(w.id) ? WorldCatalog.fallback : w
        patch = Self.loadPatch(world.id)
        WorldFonts.prepare(world)
        Feedback.shared.setPack(world.soundPack)
        TextureCache.prefetch(around: world.id)
    }

    /// The camera the person has picked before (nil on a first launch).
    var savedID: String? { UserDefaults.standard.string(forKey: key) ?? (UserDefaults.standard.data(forKey: "cameraTheme") == nil ? nil : world.id) }

    /// Live change while browsing (chooser): looks, sounds and feels like the camera, not saved.
    func preview(_ id: String) {
        guard let w = WorldCatalog.world(id), w.id != world.id else { return }
        apply(w, save: false)
    }

    /// Picks a camera for good.
    func commit(_ id: String) {
        guard let w = WorldCatalog.world(id) else { return }
        if Pro.shared.isLocked(w.id) {
            UnlockPresenter.shared.show(camera: w.id) { [weak self] ok in if ok { self?.commit(id) } }
            return
        }
        let before = world
        apply(w, save: true)
        // an occasion camera brings its own photo look; leaving it drops that look back to Natural (C8)
        if before.id != w.id {
            if let look = WorldCatalog.ownLook(w.id) {
                NotificationCenter.default.post(name: Self.ownLookNote, object: look)
            } else if let old = WorldCatalog.ownLook(before.id) {
                NotificationCenter.default.post(name: Self.ownLookNote, object: "leave:" + old)
            }
        }
    }

    private func apply(_ w: ThemeWorld, save: Bool) {
        if save { UserDefaults.standard.set(w.id, forKey: key) }
        guard w.id != world.id || save else { return }
        WorldFonts.prepare(w)
        Feedback.shared.setPack(w.soundPack)
        TextureCache.prefetch(around: w.id)
        let p = Self.loadPatch(w.id)
        let changed = w.id != world.id
        withAnimation(.easeInOut(duration: 0.25)) {
            world = w
            patch = p
            if changed { revision &+= 1 }
        }
    }

    // MARK: Customize

    func color(_ s: PaintSlot) -> RGB { patch[s] ?? Self.base(world, s) }

    static func base(_ w: ThemeWorld, _ s: PaintSlot) -> RGB {
        switch s {
        case .body: return w.materials["body"]?.rgb ?? RGB(hex: w.palette.body)
        case .trim: return w.materials["trim"]?.rgb ?? RGB(hex: w.palette.accent)
        case .bezel: return w.materials["trim"]?.rgb ?? RGB(hex: w.palette.accent)
        case .lens: return RGB(hex: w.palette.accent)
        case .buttons: return w.materials["controls"]?.rgb ?? RGB(hex: w.palette.cream)
        case .dial: return w.materials["controls"]?.rgb2 ?? RGB(hex: w.palette.cream)
        }
    }

    func paint(_ s: PaintSlot, _ c: RGB?) {
        var p = patch
        p[s] = c
        patch = p
        revision &+= 1
        let enc = Dictionary(uniqueKeysWithValues: p.map { ($0.key.rawValue, [$0.value.r, $0.value.g, $0.value.b]) })
        UserDefaults.standard.set(enc, forKey: patchKey + world.id)
    }

    func resetPaint() {
        patch = [:]
        revision &+= 1
        UserDefaults.standard.removeObject(forKey: patchKey + world.id)
    }

    private static func loadPatch(_ id: String) -> [PaintSlot: RGB] {
        guard let raw = UserDefaults.standard.dictionary(forKey: "world.patch." + id) as? [String: [Double]] else { return [:] }
        var out: [PaintSlot: RGB] = [:]
        for (k, v) in raw where v.count == 3 { if let s = PaintSlot(rawValue: k) { out[s] = RGB(v[0], v[1], v[2]) } }
        return out
    }
}

// MARK: - fonts (each theme's display + label face, registered when first needed)

enum WorldFonts {
    private static var names: [String: String] = [:]
    private static let lock = NSLock()

    /// Registers the files a world uses (cheap, idempotent).
    static func prepare(_ w: ThemeWorld) {
        _ = name(w.fontFiles.display)
        _ = name(w.fontFiles.label)
    }

    /// PostScript name for a bundled font file (without extension); nil for "system" or a missing file.
    static func name(_ file: String) -> String? {
        guard file != "system" else { return nil }
        lock.lock(); defer { lock.unlock() }
        if let n = names[file] { return n }
        guard let url = Bundle.main.url(forResource: file, withExtension: "ttf"),
              let provider = CGDataProvider(url: url as CFURL), let cg = CGFont(provider) else { return nil }
        var err: Unmanaged<CFError>?
        CTFontManagerRegisterGraphicsFont(cg, &err)
        let n = (cg.postScriptName as String?) ?? file
        names[file] = n
        return n
    }

    static func font(_ file: String, _ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        if let n = name(file) { return .custom(n, fixedSize: size) }
        return .system(size: size, weight: weight, design: .default)
    }

    static func uiFont(_ file: String, _ size: CGFloat) -> UIFont {
        if let n = name(file), let f = UIFont(name: n, size: size) { return f }
        return .systemFont(ofSize: size, weight: .semibold)
    }
}

// MARK: - textures (512 px seamless tiles per theme, decoded off the main thread, bounded cache)

enum TextureCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 48 * 1_048_576
        return c
    }()
    private static let queue = DispatchQueue(label: "lahza.textures", qos: .utility)

    static func image(_ name: String) -> UIImage? {
        if let i = cache.object(forKey: name as NSString) { return i }
        guard let i = decode(name) else { return nil }
        store(i, name)
        return i
    }

    private static func store(_ i: UIImage, _ name: String) {
        let cost = (i.cgImage?.bytesPerRow ?? 1) * (i.cgImage?.height ?? 1)
        cache.setObject(i, forKey: name as NSString, cost: cost)
    }

    static func decode(_ name: String) -> UIImage? {
        let ext = name.hasPrefix("w_shared_") ? "png" : "jpg"
        guard let u = Bundle.main.url(forResource: name, withExtension: ext), let img = UIImage(contentsOfFile: u.path) else { return nil }
        // decode now (not at first draw on the main thread); tiles stay at 2x so a 512 px tile covers 256 pt
        let r = UIGraphicsImageRenderer(size: img.size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = ext == "jpg"; return f }())
        let out = r.image { _ in img.draw(at: .zero) }
        return UIImage(cgImage: out.cgImage!, scale: 2, orientation: .up)
    }

    /// Decodes the world's tiles and its neighbours' in the background (chooser ±1, SPEC §8).
    static func prefetch(around id: String) {
        let all = WorldCatalog.all
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        let ids = [all[i]] + [all[(i + 1) % all.count], all[(i - 1 + all.count) % all.count]]
        queue.async {
            for w in ids {
                for name in w.textures.values where cache.object(forKey: name as NSString) == nil {
                    if let img = decode(name) { store(img, name) }
                }
            }
        }
    }

    static func purge() { cache.removeAllObjects() }
}
