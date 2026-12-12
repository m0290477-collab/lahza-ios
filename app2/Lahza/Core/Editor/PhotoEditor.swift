import AVFoundation
import CoreImage
import SwiftUI
import UIKit
import Vision

// Build 28 (owner): Decorate becomes a whole photo editor: Templates | Frames | Filters | Adjust | Stickers,
// a one-tap Auto edit (on-device only: Core Image + Vision), Undo / Redo and Revert to original.
// Everything is a recipe applied to the original photo, which is kept beside the print, so any edit can be
// changed again or undone later, even after Save.

/// Every edit of one print, applied to its original photo.
struct EditRecipe: Codable, Equatable {
    /// nil = no frame (the photo fills the whole print).
    var frame: PrintFrame?
    var filter: String = "original"
    var intensity: Double = 1
    var brightness: Double = 0
    var contrast: Double = 1
    var saturation: Double = 1
    var stickers: [PlacedSticker] = []
    // build 42: video extras (nil on photos and on recipes saved before)
    var develop: Bool?
    var speed: String?
    var motion: String?
    var projector: Bool?

    /// The print's picture area, in print-width units (the print is 1 wide and 1.15 tall).
    var photoRect: CGRect {
        frame == nil ? CGRect(x: 0, y: 0, width: 1, height: PrintGeo.heightK)
                     : CGRect(x: PrintGeo.inset, y: PrintGeo.inset, width: PrintGeo.windowK, height: PrintGeo.windowK)
    }
    var hasColourEdit: Bool { filter != "original" || brightness != 0 || contrast != 1 || saturation != 1 }
}

// MARK: - filters

enum EditFilters {
    static let basic: [(id: String, name: String)] = [
        ("original", "Original"), ("warm", "Warm"), ("cool", "Cool"), ("mono", "Mono"), ("sepia", "Sepia"),
        ("fade", "Fade"), ("vivid", "Vivid"), ("night", "Night"), ("film", "Film"),
    ]

    static func name(_ id: String) -> String {
        if let b = basic.first(where: { $0.id == id }) { return b.name }
        if LookLibrary.shared.looks.contains(where: { $0.id == id }) { return LookLibrary.shared.look(at: LookLibrary.shared.index(of: id)).name }
        return id.capitalized
    }

    /// The colour edit of a recipe on an upright image (no frame, no stickers).
    static func apply(_ src: CIImage, _ r: EditRecipe) -> CIImage {
        let ext = src.extent
        var img = src
        if r.filter != "original" {
            let f = filtered(src, r.filter)
            let k = max(0, min(1, r.intensity))
            if k >= 0.999 {
                img = f
            } else if k > 0.001 {
                img = f.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: src, kCIInputTimeKey: 1 - k])
            }
        }
        if r.brightness != 0 || r.contrast != 1 || r.saturation != 1 {
            img = img.applyingFilter("CIColorControls", parameters: [
                kCIInputBrightnessKey: r.brightness, kCIInputContrastKey: r.contrast, kCIInputSaturationKey: r.saturation,
            ])
        }
        return img.cropped(to: ext)
    }

    static func filtered(_ src: CIImage, _ id: String) -> CIImage {
        switch id {
        case "warm":
            return src.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 5200, y: 8)])
                .applyingFilter("CIVibrance", parameters: ["inputAmount": 0.15])
        case "cool":
            return src.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 8200, y: -4)])
        case "mono":
            return src.applyingFilter("CIPhotoEffectMono")
        case "sepia":
            return src.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 0.85])
        case "fade":
            return src.applyingFilter("CIPhotoEffectFade")
        case "vivid":
            return src.applyingFilter("CIVibrance", parameters: ["inputAmount": 0.7])
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.08, kCIInputSaturationKey: 1.12])
        case "night":
            return src.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -0.35])
                .applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 9500, y: 10)])
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.12, kCIInputSaturationKey: 0.85])
        case "8mm":
            // build 42 (video): the 8mm grade; grain, light leaks, weave and flicker move per frame (VideoFX)
            return src.applyingFilter("CIPhotoEffectTransfer")
                .applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 0.22])
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.06, kCIInputSaturationKey: 0.82])
        case "film":
            return src.applyingFilter("CIPhotoEffectChrome")
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 0.94, kCIInputSaturationKey: 0.92])
        default:
            // one of the app's own looks (3D LUTs), e.g. an occasion camera's look
            return LookLibrary.shared.apply(src, lookID: id)
        }
    }

    /// An upright CIImage of a UIImage.
    static func ci(_ ui: UIImage) -> CIImage? {
        guard let cg = ui.cgImage else { return nil }
        let o: CGImagePropertyOrientation
        switch ui.imageOrientation {
        case .up: o = .up
        case .down: o = .down
        case .left: o = .left
        case .right: o = .right
        case .upMirrored: o = .upMirrored
        case .downMirrored: o = .downMirrored
        case .leftMirrored: o = .leftMirrored
        case .rightMirrored: o = .rightMirrored
        @unknown default: o = .up
        }
        let c = CIImage(cgImage: cg).oriented(o)
        return c.transformed(by: CGAffineTransform(translationX: -c.extent.minX, y: -c.extent.minY))
    }

    /// The photo scaled so its long side is at most `maxPx` (upright).
    static func scaled(_ ui: UIImage, maxPx: CGFloat) -> CIImage? {
        guard var c = ci(ui) else { return nil }
        let l = max(c.extent.width, c.extent.height)
        if l > maxPx {
            let k = maxPx / l
            c = c.transformed(by: CGAffineTransform(scaleX: k, y: k))
            c = c.transformed(by: CGAffineTransform(translationX: -c.extent.minX, y: -c.extent.minY))
        }
        return c
    }

    static func render(_ c: CIImage) -> UIImage? {
        guard let cg = SharedCI.context.createCGImage(c, from: c.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)) else { return nil }
        return UIImage(cgImage: cg, scale: 1, orientation: .up)
    }

    /// The edited photo (colour only) at most `maxPx` on its long side.
    static func edited(_ ui: UIImage, _ r: EditRecipe, maxPx: CGFloat) -> UIImage? {
        guard let c = scaled(ui, maxPx: maxPx) else { return nil }
        if !r.hasColourEdit { return render(c) }
        return render(apply(c, r))
    }
}

// MARK: - templates

/// One-tap looks: one for every camera (colourways, moods, occasions) = its frame + a filter + its decorations.
struct EditTemplate: Identifiable {
    let id: String
    let name: String
    let frame: PrintFrame
    let filter: String
    let intensity: Double
    let stickers: [StickerKind]

    static var all: [EditTemplate] {
        // the current camera's own template first (SPEC §6.5), then every other camera
        let cur = WorldStore.shared.world.id
        return (WorldCatalog.all.filter { $0.id == cur } + WorldCatalog.all.filter { $0.id != cur }).map { make($0) }
    }

    static func make(_ t: ThemeWorld) -> EditTemplate {
        let m: String? = t.group == .classic ? nil : t.id
        let look = m.flatMap { lookFor($0) } ?? classicFilter(t.id)
        return EditTemplate(id: t.id, name: t.name, frame: PrintFrame.forWorld(t),
                            filter: look, intensity: WorldCatalog.ownLook(t.id) != nil ? 0.85 : 0.7, stickers: decorations(m, t.id))
    }

    static func lookFor(_ m: String) -> String? {
        if let o = WorldCatalog.ownLook(m) { return o }
        switch m {
        case "funny", "party", "energy", "rage": return "vivid"
        case "love": return "warm"
        case "luxury", "royal": return "film"
        case "horror", "mystery": return "night"
        case "nostalgia": return "sepia"
        case "chill": return "cool"
        case "sad": return "fade"
        default: return "warm"
        }
    }

    static func classicFilter(_ id: String) -> String {
        switch id {
        case "mint", "lilac": return "cool"
        case "night": return "film"
        case "allcream": return "fade"
        case "berry": return "vivid"
        default: return "warm"
        }
    }

    static func decorations(_ m: String?, _ id: String) -> [StickerKind] {
        func e(_ s: String) -> StickerKind { .emoji(s) }
        guard let m else { return [.art("sparkles"), e("📸"), .art("sparkles")] }
        switch m {
        case "funny": return [.art("partyhat"), e("🤪"), .art("sparkles")]
        case "love": return [.art("heart"), .art("hearts3"), .art("heartpink")]
        case "rage": return [e("🔥"), e("💢"), e("⚡️")]
        case "luxury": return [e("💎"), .art("sparkles"), e("🥂")]
        case "royal": return [.art("crown"), .art("sparkles"), e("👑")]
        case "horror": return [e("🦇"), e("👻"), e("🕸️")]
        case "party": return [.art("partyhat"), e("🎉"), e("🪩")]
        case "nostalgia": return [e("📼"), e("📻"), .art("sparkles")]
        case "chill": return [e("🌴"), e("🌊"), e("☀️")]
        case "mystery": return [e("🔮"), e("🌙"), .art("sparkles")]
        case "sad": return [e("🌧️"), e("💙"), e("☁️")]
        case "energy": return [e("⚡️"), e("🔥"), .art("burst.yay")]
        case "christmas": return [e("🎄"), e("⭐️"), e("🎁")]
        case "halloween": return [e("🎃"), e("🦇"), e("👻")]
        case "ramadan": return [e("🌙"), e("⭐️"), .art("sparkles")]
        case "birthday": return [e("🎂"), .art("partyhat"), e("🎈")]
        case "eid": return [e("🌙"), e("🎁"), .art("sparkles")]
        case "wedding": return [e("💍"), e("🤍"), e("💐")]
        case "newyear": return [e("🎆"), e("🥂"), .art("sparkles")]
        case "kids": return [e("🧸"), e("🖍️"), e("🌈")]
        case "graduation": return [e("🎓"), e("📜"), e("⭐️")]
        case "engagement": return [e("💍"), .art("heart"), .art("sparkles")]
        default: return [.art("sparkles")]
        }
    }

    /// The template applied to a recipe: frame, filter and its decorations along the bottom margin of the print
    /// (never over the photo).
    func applied(to r: EditRecipe) -> EditRecipe {
        var o = r
        o.frame = frame
        o.filter = filter
        o.intensity = intensity
        o.stickers = EditTemplate.marginStickers(stickers)
        return o
    }

    static func marginStickers(_ kinds: [StickerKind]) -> [PlacedSticker] {
        // the bottom margin of the print runs from y 0.817 to 1 (fractions of the print height)
        let xs: [CGFloat] = [0.2, 0.5, 0.8]
        return kinds.prefix(3).enumerated().map { i, k in
            var s = PlacedSticker(kind: k, pos: CGPoint(x: xs[i], y: 0.905), scale: 0.6, angle: Double([-8, 0, 8][i]))
            s.pos = StickerMath.clamped(s.pos, s)
            return s
        }
    }
}

// MARK: - original kept beside the print

/// The photo exactly as it was taken (or as it was when first edited), and the current recipe, next to the
/// print in the roll folder: `<id>.orig.<ext>`, `<id>.orig.json`, `<id>.edit.json`.
struct EditSidecar: Codable {
    var file: String
    var framed: Bool
    var frameSpec: PrintFrame?

    static func dir(_ roll: RollStore) -> URL { roll.dir }
    static func metaURL(_ roll: RollStore, _ id: UUID) -> URL { roll.dir.appendingPathComponent("\(id.uuidString).orig.json") }
    static func recipeURL(_ roll: RollStore, _ id: UUID) -> URL { roll.dir.appendingPathComponent("\(id.uuidString).edit.json") }

    static func load(_ roll: RollStore, _ id: UUID) -> EditSidecar? {
        guard let d = try? Data(contentsOf: metaURL(roll, id)) else { return nil }
        return try? JSONDecoder().decode(EditSidecar.self, from: d)
    }

    /// Keeps a copy of the print's current file as its original, once.
    @discardableResult
    static func ensure(_ roll: RollStore, _ item: RollItem) -> EditSidecar? {
        if let s = load(roll, item.id) { return s }
        let ext = (item.file as NSString).pathExtension.isEmpty ? "jpg" : (item.file as NSString).pathExtension
        let name = "\(item.id.uuidString).orig.\(ext)"
        let dest = roll.dir.appendingPathComponent(name)
        do {
            if !FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.copyItem(at: roll.url(item), to: dest) }
        } catch { return nil }
        let s = EditSidecar(file: name, framed: item.framed == true && item.noFrame != true, frameSpec: item.frameSpec)
        if let d = try? JSONEncoder().encode(s) { try? d.write(to: metaURL(roll, item.id)) }
        return s
    }

    static func recipe(_ roll: RollStore, _ id: UUID) -> EditRecipe? {
        guard let d = try? Data(contentsOf: recipeURL(roll, id)) else { return nil }
        return try? JSONDecoder().decode(EditRecipe.self, from: d)
    }

    static func remove(_ roll: RollStore, _ id: UUID) {
        let fm = FileManager.default
        if let s = load(roll, id) { try? fm.removeItem(at: roll.dir.appendingPathComponent(s.file)) }
        try? fm.removeItem(at: metaURL(roll, id))
        try? fm.removeItem(at: recipeURL(roll, id))
    }
}

// MARK: - Auto

/// One-tap Auto: the template of the camera in use, a filter chosen from the photo's own light and colour, a hat /
/// crown / glasses on faces (Vision, on device) and decorations where there are no faces. Each tap is a new variation.
enum AutoEditor {
    struct Analysis { var luma: Double; var warmth: Double; var sat: Double; var faces: [CGRect]; var eyes: [(CGPoint, CGPoint)] }

    /// Runs off the main thread. Face rects are normalized with a top-left origin.
    static func analyse(_ photo: UIImage) -> Analysis {
        var a = Analysis(luma: 0.5, warmth: 0, sat: 0.3, faces: [], eyes: [])
        guard let small = EditFilters.scaled(photo, maxPx: 640) else { return a }
        let avg = small.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: small.extent)])
        var px = [UInt8](repeating: 0, count: 4)
        SharedCI.context.render(avg, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                                format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        let r = Double(px[0]) / 255, g = Double(px[1]) / 255, b = Double(px[2]) / 255
        a.luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
        a.warmth = r - b
        a.sat = max(r, g, b) - min(r, g, b)
        guard let cg = EditFilters.render(small)?.cgImage else { return a }
        let req = VNDetectFaceLandmarksRequest()
        let h = VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:])
        try? h.perform([req])
        for f in (req.results ?? []).prefix(4) {
            let bb = f.boundingBox
            let rect = CGRect(x: bb.minX, y: 1 - bb.maxY, width: bb.width, height: bb.height)
            a.faces.append(rect)
            if let l = f.landmarks?.leftEye?.normalizedPoints, let rr = f.landmarks?.rightEye?.normalizedPoints, !l.isEmpty, !rr.isEmpty {
                func centre(_ pts: [CGPoint]) -> CGPoint {
                    let x = pts.map(\.x).reduce(0, +) / CGFloat(pts.count), y = pts.map(\.y).reduce(0, +) / CGFloat(pts.count)
                    return CGPoint(x: bb.minX + x * bb.width, y: 1 - (bb.minY + y * bb.height))
                }
                a.eyes.append((centre(l), centre(rr)))
            }
        }
        return a
    }

    /// A photo point (normalized, top-left origin) as a fraction of the print, for a photo of `size` filling
    /// the recipe's picture area (aspect fill).
    static func printPoint(_ p: CGPoint, photo size: CGSize, _ r: EditRecipe) -> CGPoint {
        let area = r.photoRect
        let k = max(area.width / max(1, size.width), area.height / max(1, size.height))
        let w = size.width * k, h = size.height * k
        let ox = area.minX + (area.width - w) / 2, oy = area.minY + (area.height - h) / 2
        return CGPoint(x: ox + p.x * w, y: (oy + p.y * h) / PrintGeo.heightK)
    }

    static func make(base: EditRecipe, theme: ThemeWorld, photo: UIImage, a: Analysis, variation v: Int) -> EditRecipe {
        let tpl = EditTemplate.make(theme)
        var r = tpl.applied(to: base)
        // colour from the photo itself
        let options = [tpl.filter, a.warmth < 0 ? "warm" : "film", a.sat < 0.12 ? "vivid" : "fade"]
        r.filter = options[v % options.count]
        r.intensity = [0.85, 0.65, 0.75][v % 3]
        r.brightness = a.luma < 0.28 ? 0.08 : (a.luma > 0.75 ? -0.03 : 0)
        r.contrast = a.luma < 0.28 ? 1.06 : 1.0
        r.saturation = a.sat < 0.1 ? 1.12 : 1.0
        // faces: a hat or crown on the head, or glasses on the eyes (every other variation)
        let size = CGSize(width: photo.size.width, height: photo.size.height)
        let m = theme.group == .classic ? "" : theme.id
        let hat: StickerKind = ["royal", "luxury", "wedding", "engagement"].contains(m) ? .art("crown") : .art("partyhat")
        var faceRects: [CGRect] = []
        for (i, f) in a.faces.enumerated() {
            let tl = printPoint(CGPoint(x: f.minX, y: f.minY), photo: size, r)
            let br = printPoint(CGPoint(x: f.maxX, y: f.maxY), photo: size, r)
            let fw = br.x - tl.x
            faceRects.append(CGRect(x: tl.x, y: tl.y, width: fw, height: br.y - tl.y))
            let glasses = (v + i) % 2 == 1 && a.eyes.indices.contains(i)
            if glasses {
                let (le, re) = a.eyes[i]
                let p1 = printPoint(le, photo: size, r), p2 = printPoint(re, photo: size, r)
                let mid = CGPoint(x: (p1.x + p2.x) / 2, y: (p1.y + p2.y) / 2)
                let ang = atan2((p2.y - p1.y) * PrintGeo.heightK, p2.x - p1.x) * 180 / .pi
                r.stickers.append(PlacedSticker(kind: .art("glasses"), pos: mid, scale: max(0.3, fw * 0.95 / 0.2), angle: Double(ang)))
            } else {
                let p = CGPoint(x: (tl.x + br.x) / 2, y: tl.y - (br.y - tl.y) * 0.32)
                r.stickers.append(PlacedSticker(kind: hat, pos: p, scale: max(0.3, fw * 0.75 / 0.2), angle: Double(((v + i) % 3) - 1) * 8))
            }
        }
        // a small sparkle in an empty corner of the photo, never over a face
        let corners = [CGPoint(x: 0.16, y: 0.12), CGPoint(x: 0.84, y: 0.12), CGPoint(x: 0.16, y: 0.72), CGPoint(x: 0.84, y: 0.72)]
        for k in 0..<4 {
            let c = corners[(v + k) % 4]
            let box = CGRect(x: c.x - 0.08, y: c.y - 0.07, width: 0.16, height: 0.14)
            if !faceRects.contains(where: { $0.insetBy(dx: -0.03, dy: -0.03).intersects(box) }) {
                r.stickers.append(PlacedSticker(kind: tpl.stickers.last ?? .art("sparkles"), pos: c, scale: 0.55, angle: Double(v % 2 == 0 ? -10 : 10)))
                break
            }
        }
        r.stickers = r.stickers.map { s in var c = s; c.pos = StickerMath.clamped(s.pos, s); return c }
        return r
    }
}

// MARK: - the print as edited

/// The print drawn from an edited photo: in its frame, or the photo filling the whole print with no frame.
struct EditedPrint: View {
    let photo: UIImage?
    let frame: PrintFrame?
    let width: CGFloat
    var body: some View {
        if let f = frame {
            PrintCard(image: photo, develop: 1, width: width, frame: f)
        } else {
            ZStack {
                Color(red: 0.36, green: 0.33, blue: 0.36)
                if let p = photo { Image(uiImage: p).resizable().scaledToFill() }
            }
            .frame(width: width, height: width * PrintGeo.heightK)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: width * 0.025, style: .continuous))
        }
    }
}

// MARK: - editor

enum EditTab: String, CaseIterable, Identifiable {
    case templates, frames, filters, adjust, stickers, effects
    var id: String { rawValue }
    var title: String {
        switch self {
        case .templates: return "Templates"
        case .frames: return "Frames"
        case .filters: return "Filters"
        case .adjust: return "Adjust"
        case .stickers: return "Stickers"
        case .effects: return "Effects"
        }
    }
    var icon: String {
        switch self {
        case .templates: return "square.grid.2x2.fill"
        case .frames: return "rectangle.portrait.bottomhalf.inset.filled"
        case .filters: return "camera.filters"
        case .adjust: return "slider.horizontal.3"
        case .stickers: return "face.smiling.inverse"
        case .effects: return "film.stack"
        }
    }
}

struct DecorateView: View {
    let item: RollItem
    let close: () -> Void
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var settings: AppSettings

    /// The photo the recipe is applied to (the original, without its frame).
    @State private var basePhoto: UIImage?
    /// The base photo with the colour edits, at screen size.
    @State private var preview: UIImage?
    @State private var recipe = EditRecipe()
    @State private var initial = EditRecipe()
    @State private var original = EditRecipe()
    @State private var history: [EditRecipe] = []
    @State private var cursor = 0
    @State private var tab: EditTab = .templates
    @State private var selected: UUID?
    @State private var pack = "funny"
    @State private var saving = false
    @State private var saved = false
    @State private var confirmRevert = false
    @State private var autoRuns = 0
    @State private var autoBusy = false
    @State private var analysis: AutoEditor.Analysis?
    @State private var thumbs: [String: UIImage] = [:]
    @State private var thumbBase: UIImage?
    // live two-finger gesture on the selected sticker
    @State private var pinch: CGFloat = 1
    @State private var twist: Double = 0
    @State private var dragFrom: CGPoint?
    @State private var lastCanvas: CGSize = .zero
    @State private var previewToken = 0
    // build 41: the same editor for a video (the clip plays in the print window; Save exports an MP4)
    @StateObject private var video = VideoEditPlayer()
    @State private var videoURL: URL?
    @State private var exporter: VideoEditExporter?
    @State private var exportProgress: Double?
    @State private var exportError: String?
    private var isVideo: Bool { item.isVideo }
    @State private var projector: AVAudioPlayer?
    private var tabs: [EditTab] { isVideo ? EditTab.allCases : EditTab.allCases.filter { $0 != .effects } }

    var body: some View {
        ZStack {
            W.backdrop.ignoresSafeArea()
            VStack(spacing: 8) {
                header
                GeometryReader { g in
                    let fit = canvasSize(in: g.size)
                    let _ = DispatchQueue.main.async { if lastCanvas != fit { lastCanvas = fit } }
                    canvas(size: fit)
                        .frame(width: fit.width, height: fit.height)
                        .shadow(color: W.shadow.opacity(0.3), radius: 12, y: 8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                toolRow
                panel
            }
            if let p = exportProgress, !saved {
                exportOverlay(p)
            }
            if let msg = exportError, !saved {
                Text(verbatim: msg)
                    .font(W.font(15, .heavy)).foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20).padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.black.opacity(0.85)))
                    .padding(.horizontal, 30)
                    .transition(.opacity)
                    .onTapGesture { exportError = nil }
                    .accessibilityIdentifier("video.export.error")
            }
            if saved {
                Label(L("deco.saved"), systemImage: "checkmark.circle.fill")
                    .font(W.font(17, .heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 18).frame(height: 48)
                    .background(Capsule().fill(Color.black.opacity(0.85)))
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityIdentifier("deco.saved")
            }
        }
        .environment(\.colorScheme, .dark)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("deco.view")
        .onAppear(perform: load)
        .onDisappear {
            exporter?.cancel()
            video.stop()
            projector?.stop()
        }
        .onChange(of: colourKey) { _, _ in refreshPreview() }
        .onChange(of: recipe) { _, r in if isVideo { video.setRecipe(r); syncProjector() } }
        .confirmationDialog("Revert to original?", isPresented: $confirmRevert, titleVisibility: .visible) {
            Button("Revert to original", role: .destructive) { change { $0 = original } }
                .accessibilityIdentifier("edit.revert.confirm")
        } message: {
            Text(verbatim: isVideo ? "Every edit goes, and the video is back exactly as it was recorded. You can still undo this."
                                   : "Every edit goes, and the photo is back exactly as it was taken. You can still undo this.")
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: saved)
    }

    // MARK: load

    private func load() {
        if isVideo { loadVideo(); return }
        let side = EditSidecar.load(roll, item.id)
        var origImage: UIImage?
        if let s = side { origImage = UIImage(contentsOfFile: roll.dir.appendingPathComponent(s.file).path) }
        let wasFramed = side?.framed ?? (item.framed == true && item.noFrame != true)
        let raw = origImage ?? roll.image(item)
        // a whole-print file (decorated in an earlier build): edit its picture window
        if let r = raw { basePhoto = wasFramed ? PrintExport.photoOnly(fromFramed: r) : r }
        var o = EditRecipe()
        o.frame = side?.frameSpec ?? item.frameSpec ?? .classic
        original = o
        let start = EditSidecar.recipe(roll, item.id) ?? o
        recipe = start
        initial = start
        history = [start]
        cursor = 0
        if LaunchArgs.has("--demo-stickers") && recipe.stickers.isEmpty {
            tab = .stickers
            recipe.stickers = [
                PlacedSticker(kind: .art("crown"), pos: CGPoint(x: 0.5, y: 0.2), scale: 1.5, angle: -8),
                PlacedSticker(kind: .art("glasses"), pos: CGPoint(x: 0.3, y: 0.5), scale: 1.2, angle: 6),
                PlacedSticker(kind: .art("bubble.yasalam"), pos: CGPoint(x: 0.68, y: 0.905), scale: 1.3, angle: 4),
                PlacedSticker(kind: .emoji("💖"), pos: CGPoint(x: 0.16, y: 0.9), scale: 1.0, angle: -10),
                PlacedSticker(kind: .emoji("⭐️"), pos: CGPoint(x: 0.94, y: 0.06), scale: 0.8, angle: 12),
            ].map { st in var c = st; c.pos = Self.clamped(st.pos, st); return c }
            selected = recipe.stickers.last?.id
            commit()
            if LaunchArgs.has("--demo-export") {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                    save()
                }
            }
        }
        if LaunchArgs.has("--demo-auto") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { runAuto() } }
        baseReady()
    }

    /// The preview and the filter / template thumbnails, once the base picture is known.
    private func baseReady() {
        refreshPreview()
        if let b = basePhoto {
            DispatchQueue.global(qos: .userInitiated).async {
                let t = EditFilters.scaled(b, maxPx: 220).flatMap { EditFilters.render($0) }
                DispatchQueue.main.async { thumbBase = t; buildThumbs() }
            }
        }
    }

    /// A video: the original clip (kept beside the print after the first save) plays in the window; a still from
    /// it stands in for thumbnails, Auto and the moment before the player starts.
    private func loadVideo() {
        let side = EditSidecar.load(roll, item.id)
        let src = side.map { roll.dir.appendingPathComponent($0.file) }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
            ?? roll.url(item)
        videoURL = src
        basePhoto = roll.thumbnail(item)
        var o = EditRecipe()
        o.frame = side?.frameSpec ?? item.frameSpec ?? .classic
        original = o
        let start = EditSidecar.recipe(roll, item.id) ?? o
        recipe = start
        initial = start
        history = [start]
        cursor = 0
        video.setRecipe(start)
        video.load(src)
        DispatchQueue.global(qos: .userInitiated).async {
            let poster = VideoEditPlayer.poster(src)
            DispatchQueue.main.async {
                if let poster { basePhoto = poster }
                baseReady()
                if LaunchArgs.has("--demo-auto") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { runAuto() } }
            }
        }
    }

    private var colourKey: String { "\(recipe.filter)|\(recipe.intensity)|\(recipe.brightness)|\(recipe.contrast)|\(recipe.saturation)" }

    private func refreshPreview() {
        guard let b = basePhoto else { return }
        previewToken &+= 1
        let tok = previewToken, r = recipe
        let px = max(600, lastCanvas.width * 3)
        DispatchQueue.global(qos: .userInitiated).async {
            let out = EditFilters.edited(b, r, maxPx: px)
            DispatchQueue.main.async { if tok == previewToken { preview = out } }
        }
    }

    private func buildThumbs() {
        guard let t = thumbBase else { return }
        let ids = EditFilters.basic.map(\.id) + EditTemplate.all.map(\.filter)
        DispatchQueue.global(qos: .utility).async {
            var out: [String: UIImage] = [:]
            for id in Set(ids) {
                var r = EditRecipe(); r.filter = id; r.intensity = 1
                out[id] = EditFilters.edited(t, r, maxPx: 220)
            }
            DispatchQueue.main.async { thumbs = out }
        }
    }

    // MARK: history

    /// One undoable step.
    private func change(_ f: (inout EditRecipe) -> Void) {
        var r = recipe
        f(&r)
        guard r != recipe else { return }
        recipe = r
        commit()
    }

    /// Records the current recipe as a step (after a gesture ends, or a change).
    private func commit() {
        guard history.indices.contains(cursor) else { history = [recipe]; cursor = 0; return }
        if history[cursor] == recipe { return }
        history = Array(history.prefix(cursor + 1)) + [recipe]
        if history.count > 80 { history.removeFirst(history.count - 80) }
        cursor = history.count - 1
    }

    private func undo() {
        guard cursor > 0 else { return }
        Feedback.shared.play(.toggle, intensity: 0.5)
        cursor -= 1
        recipe = history[cursor]
        if let s = selected, !recipe.stickers.contains(where: { $0.id == s }) { selected = nil }
    }

    private func redo() {
        guard cursor < history.count - 1 else { return }
        Feedback.shared.play(.toggle, intensity: 0.5)
        cursor += 1
        recipe = history[cursor]
    }

    // MARK: header + tools

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                Feedback.shared.play(.pop)
                close()
            } label: { Image(systemName: "xmark") }
                .buttonStyle(WorldButtonStyle(size: 46, tone: .panel, feel: nil))
                .accessibilityIdentifier("deco.close")
                .accessibilityLabel(L("a11y.close"))
            Button(action: undo) { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(WorldButtonStyle(size: 40, tone: .panel, feel: nil))
                .disabled(cursor == 0).opacity(cursor == 0 ? 0.4 : 1)
                .accessibilityIdentifier("edit.undo").accessibilityLabel("Undo")
            Button(action: redo) { Image(systemName: "arrow.uturn.forward") }
                .buttonStyle(WorldButtonStyle(size: 40, tone: .panel, feel: nil))
                .disabled(cursor >= history.count - 1).opacity(cursor >= history.count - 1 ? 0.4 : 1)
                .accessibilityIdentifier("edit.redo").accessibilityLabel("Redo")
            Spacer()
            Button { save() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.down.fill")
                    Text(verbatim: L("deco.save"))
                }
                .font(W.font(15, .heavy)).foregroundStyle(W.onAccent)
                .padding(.horizontal, 14).frame(height: 44)
                .background(Capsule().fill(W.accent))
                .shadow(color: W.shadow.opacity(0.3), radius: 3, y: 3)
            }
            .buttonStyle(PressStyle(depth: 2))
            .disabled(saving || recipe == initial)
            .opacity(recipe == initial ? 0.5 : 1)
            .accessibilityIdentifier("deco.save")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var toolRow: some View {
        HStack(spacing: 10) {
            Button { runAuto() } label: {
                Label(autoBusy ? "Working…" : "Auto", systemImage: "wand.and.stars")
                    .font(W.font(15, .heavy)).foregroundStyle(W.onAccent)
                    .padding(.horizontal, 16).frame(height: 40)
                    .background(Capsule().fill(W.accent))
            }
            .buttonStyle(PressStyle(depth: 2))
            .disabled(autoBusy || basePhoto == nil)
            .accessibilityIdentifier("edit.auto")
            if let sel = selected, recipe.stickers.contains(where: { $0.id == sel }) {
                Button {
                    Feedback.shared.play(.button)
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                        change { $0.stickers.removeAll { $0.id == sel } }
                        selected = nil
                    }
                } label: {
                    Label(L("deco.delete"), systemImage: "trash.fill")
                        .font(W.font(15, .heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(height: 40)
                        .background(Capsule().fill(Color(red: 0.86, green: 0.22, blue: 0.2)))
                }
                .buttonStyle(PressStyle(depth: 2))
                .accessibilityIdentifier("deco.delete")
            }
            Spacer(minLength: 4)
            Button { confirmRevert = true } label: {
                Label("Revert", systemImage: "arrow.counterclockwise")
                    .font(W.font(14, .heavy)).foregroundStyle(W.ink)
                    .padding(.horizontal, 12).frame(height: 40)
                    .background(Capsule().fill(W.panelDeep))
            }
            .buttonStyle(.plain)
            .disabled(recipe == original)
            .opacity(recipe == original ? 0.45 : 1)
            .accessibilityIdentifier("edit.revert")
        }
        .padding(.horizontal, 16)
    }

    // MARK: canvas

    private func canvasSize(in avail: CGSize) -> CGSize {
        let aspect = 1 / PrintGeo.heightK
        let maxW = max(100, avail.width - 52), maxH = max(100, avail.height - 16)
        var w = maxW, h = w / aspect
        if h > maxH { h = maxH; w = h * aspect }
        return CGSize(width: w, height: h)
    }

    private func canvas(size: CGSize) -> some View {
        ZStack {
            EditedPrint(photo: preview ?? basePhoto, frame: recipe.frame, width: size.width)
            if isVideo { videoWindow(size: size) }
            ForEach(recipe.stickers) { st in
                stickerNode(st, size: size)
            }
            if isVideo, let m = recipe.motionKind { MotionOverlay(kind: m, size: size, paused: exportProgress != nil).id(m.rawValue) }
        }
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .topTrailing) { if isVideo { muteButton } }
        .contentShape(Rectangle())
        .onTapGesture { selected = nil }
        .simultaneousGesture(MagnifyGesture()
            .onChanged { v in pinch = v.magnification }
            .onEnded { v in
                update(selected) { $0.scale = max(0.3, min(6, $0.scale * v.magnification)); $0.pos = Self.clamped($0.pos, $0) }
                pinch = 1
                commit()
            })
        .simultaneousGesture(RotateGesture()
            .onChanged { v in twist = v.rotation.degrees }
            .onEnded { v in
                update(selected) { $0.angle += v.rotation.degrees; $0.pos = Self.clamped($0.pos, $0) }
                twist = 0
                commit()
            })
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("deco.canvas")
    }

    /// The clip in the print's picture area (aspect fill), exactly where the export puts it.
    private func videoWindow(size: CGSize) -> some View {
        let w = size.width
        let pr = recipe.photoRect
        return VideoLayerView(player: video.player)
            .frame(width: pr.width * w, height: pr.height * w)
            .clipShape(RoundedRectangle(cornerRadius: recipe.frame == nil ? w * 0.025 : 0, style: .continuous))
            .position(x: pr.midX * w, y: pr.midY * w)
            .opacity(video.ready ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityIdentifier("video.canvas")
            .accessibilityValue(video.ready ? "playing" : "loading")
    }

    private var muteButton: some View {
        Button {
            Feedback.shared.play(.toggle, intensity: 0.5)
            video.muted.toggle()
        } label: {
            Image(systemName: video.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color.black.opacity(0.55)))
        }
        .buttonStyle(.plain)
        .padding(8)
        .accessibilityIdentifier("video.mute")
        .accessibilityLabel(video.muted ? "Sound on" : "Sound off")
    }

    private func exportOverlay(_ p: Double) -> some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 14) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.18), lineWidth: 7)
                    Circle().trim(from: 0, to: max(0.02, p)).stroke(W.accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.2), value: p)
                    Text(verbatim: "\(Int((p * 100).rounded()))%").font(W.font(17, .heavy)).foregroundStyle(.white)
                }
                .frame(width: 84, height: 84)
                Text(verbatim: "Saving video…").font(W.font(16, .heavy)).foregroundStyle(.white)
                Button {
                    Feedback.shared.play(.button)
                    exporter?.cancel()
                } label: {
                    Text(verbatim: "Cancel").font(W.font(14, .heavy)).foregroundStyle(W.ink)
                        .padding(.horizontal, 18).frame(height: 38)
                        .background(Capsule().fill(W.panelDeep))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("video.export.cancel")
            }
            .padding(26)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color.black.opacity(0.75)))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("video.saving")
    }

    // MARK: effects (video)

    private func effectChip(_ title: String, _ icon: String, on: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button {
            Feedback.shared.play(.toggle, intensity: 0.5)
            action()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 15, weight: .bold))
                Text(verbatim: title).font(W.font(11, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(on ? W.onAccent : W.ink)
            .frame(minWidth: 62).frame(height: 48).padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(on ? W.accent : W.panelDeep))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func effectRow<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Text(verbatim: title).font(W.font(11, .heavy)).foregroundStyle(W.ink.opacity(0.75))
                    .lineLimit(2).multilineTextAlignment(.leading).frame(width: 54, alignment: .leading)
                content()
            }
            .padding(.horizontal, 16)
        }
    }

    private var effectsPane: some View {
        VStack(spacing: 8) {
            effectRow("Speed") {
                ForEach(VideoSpeed.allCases) { sp in
                    effectChip(sp.title, sp.icon, on: recipe.speedMode == sp, id: "fx.speed.\(sp.rawValue)") {
                        change { $0.speed = sp == .normal ? nil : sp.rawValue }
                    }
                }
                if video.preparing { ProgressView().tint(W.ink).accessibilityIdentifier("fx.preparing") }
            }
            effectRow("Moving") {
                effectChip("None", "circle.slash", on: recipe.motion == nil, id: "fx.motion.none") { change { $0.motion = nil } }
                ForEach(MotionKind.allCases) { m in
                    effectChip(m.title, m.icon, on: recipe.motionKind == m, id: "fx.motion.\(m.rawValue)") {
                        change { $0.motion = m.rawValue }
                    }
                }
            }
            effectRow("Look") {
                effectChip("Developing", "sparkles.rectangle.stack", on: recipe.develop == true, id: "fx.develop") {
                    change { $0.develop = $0.develop == true ? nil : true }
                }
                effectChip("8mm", "film", on: recipe.isEightMM, id: "fx.8mm") {
                    change { r in
                        if r.isEightMM { r.filter = "original"; r.projector = nil } else { r.filter = "8mm"; r.intensity = 1 }
                    }
                }
                if recipe.isEightMM {
                    effectChip("Projector", "speaker.wave.2.fill", on: recipe.projector == true, id: "fx.projector") {
                        change { $0.projector = $0.projector == true ? nil : true }
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    /// The projector's clatter in the preview, while the 8mm look and its sound are on.
    private func syncProjector() {
        let on = isVideo && recipe.isEightMM && recipe.projector == true
        if on {
            if projector == nil, let u = ProjectorSound.previewURL, let p = try? AVAudioPlayer(contentsOf: u) {
                p.numberOfLoops = -1
                p.volume = 0.5
                projector = p
            }
            if projector?.isPlaying == false { projector?.play() }
        } else {
            projector?.stop()
        }
    }

    private func stickerNode(_ st: PlacedSticker, size: CGSize) -> some View {
        let isSel = st.id == selected
        let base = size.width * 0.2
        let sc = st.scale * (isSel ? pinch : 1)
        let ang = st.angle + (isSel ? twist : 0)
        let i = recipe.stickers.firstIndex(where: { $0.id == st.id }) ?? 0
        let inv = 1 / max(0.3, sc)
        return StickerArt(kind: st.kind, s: base)
            .overlay {
                if isSel {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white, style: StrokeStyle(lineWidth: 1.5 * inv, dash: [5 * inv, 4 * inv]))
                        .padding(-6)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isSel {
                    Button {
                        Feedback.shared.play(.button)
                        change { $0.stickers.removeAll { $0.id == st.id } }
                        selected = nil
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 13 * inv, weight: .heavy)).foregroundStyle(.white)
                            .frame(width: 30 * inv, height: 30 * inv)
                            .background(Circle().fill(Color.black.opacity(0.8)))
                    }
                    .buttonStyle(.plain)
                    .offset(x: 14 * inv, y: -14 * inv)
                    .accessibilityIdentifier("deco.delete.x")
                    .accessibilityLabel(L("deco.delete"))
                }
            }
            .scaleEffect(sc)
            .rotationEffect(.degrees(ang))
            .position(x: st.pos.x * size.width, y: st.pos.y * size.height)
            .onTapGesture {
                Feedback.shared.play(.button, intensity: 0.4)
                selected = st.id
                bringToFront(st.id)
            }
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { v in
                    if dragFrom == nil { dragFrom = st.pos; selected = st.id }
                    guard let from = dragFrom else { return }
                    update(st.id) {
                        $0.pos = Self.clamped(CGPoint(x: from.x + v.translation.width / size.width,
                                                      y: from.y + v.translation.height / size.height), $0)
                    }
                }
                .onEnded { _ in dragFrom = nil; commit() })
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("deco.sticker.\(i)")
    }

    // MARK: panel

    private var panel: some View {
        VStack(spacing: 10) {
            // build 28: all five tabs fit on every width (equal columns, icon over a short label)
            HStack(spacing: 4) {
                ForEach(tabs) { t in
                    Button {
                        Feedback.shared.play(.toggle, intensity: 0.5)
                        tab = t
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: t.icon).font(.system(size: 15, weight: .semibold))
                            Text(verbatim: t.title).font(W.font(11, .heavy)).lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .foregroundStyle(tab == t ? W.onAccent : W.ink)
                        .frame(maxWidth: .infinity).frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(tab == t ? W.accent : W.panelDeep))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("edit.tab.\(t.rawValue)")
                    .accessibilityLabel(t.title)
                }
            }
            .padding(.horizontal, 16)
            Group {
                switch tab {
                case .templates: templatesPane
                case .frames: framesPane
                case .filters: filtersPane
                case .adjust: adjustPane
                case .stickers: stickersPane
                case .effects: effectsPane
                }
            }
            .frame(height: 178)
            if tab != .stickers {
                FrameChoice(withFrame: $settings.printFrame, compact: true, video: isVideo)
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 6)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(W.panel)
            .shadow(color: W.shadow.opacity(0.2), radius: 10, y: -3)
            .ignoresSafeArea(edges: .bottom))
    }

    private func chip(_ title: String, on: Bool) -> some View {
        Text(verbatim: title).font(W.font(11, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(on ? W.accent : W.ink)
            .frame(width: 84)
    }

    private var templatesPane: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 10) {
                ForEach(EditTemplate.all) { t in
                    let on = recipe.frame == t.frame && recipe.filter == t.filter
                    Button {
                        Feedback.shared.play(.theme, intensity: 0.6)
                        change {
                            $0 = t.applied(to: $0)
                            if isVideo {
                                let mood: String? = WorldCatalog.world(t.id).flatMap { $0.group == .classic ? nil : $0.id }
                                $0.motion = MotionKind.forTheme(t.id, mood: mood)?.rawValue
                            }
                        }
                        selected = nil
                    } label: {
                        VStack(spacing: 4) {
                            ZStack {
                                EditedPrint(photo: thumbs[t.filter] ?? thumbBase, frame: t.frame, width: 84)
                                ForEach(Array(EditTemplate.marginStickers(t.stickers).enumerated()), id: \.offset) { _, st in
                                    StickerArt(kind: st.kind, s: 84 * 0.2).scaleEffect(st.scale).rotationEffect(.degrees(st.angle))
                                        .position(x: st.pos.x * 84, y: st.pos.y * 84 * PrintGeo.heightK)
                                }
                            }
                            .frame(width: 84, height: 84 * PrintGeo.heightK)
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(on ? W.accent : Color.clear, lineWidth: 3))
                            chip(t.name, on: on)
                        }
                    }
                    .buttonStyle(SquishStyle())
                    .accessibilityIdentifier("edit.template.\(t.id)")
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private static let paperColours: [RGB] = [
        RGB(1, 1, 1), RGB(0.973, 0.933, 0.863), RGB(0.16, 0.16, 0.18), RGB(0.937, 0.525, 0.463), RGB(0.99, 0.79, 0.29),
        RGB(0.55, 0.82, 0.71), RGB(0.553, 0.722, 0.902), RGB(0.73, 0.65, 0.90), RGB(0.85, 0.33, 0.48), RGB(0.60, 0.44, 0.33),
    ]

    private var framesPane: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    Button {
                        Feedback.shared.play(.toggle, intensity: 0.6)
                        change { $0.frame = nil }
                    } label: {
                        VStack(spacing: 4) {
                            EditedPrint(photo: preview ?? thumbBase, frame: nil, width: 62)
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(recipe.frame == nil ? W.accent : Color.clear, lineWidth: 3))
                            Text(verbatim: "No frame").font(W.font(11, .heavy)).foregroundStyle(recipe.frame == nil ? W.accent : W.ink)
                        }
                    }
                    .buttonStyle(SquishStyle())
                    .accessibilityIdentifier("edit.frame.none")
                    ForEach(EditTemplate.all) { t in
                        Button {
                            Feedback.shared.play(.toggle, intensity: 0.6)
                            change { $0.frame = t.frame }
                        } label: {
                            VStack(spacing: 4) {
                                EditedPrint(photo: thumbBase, frame: t.frame, width: 62)
                                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(recipe.frame == t.frame ? W.accent : Color.clear, lineWidth: 3))
                                Text(verbatim: t.name).font(W.font(11, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                                    .foregroundStyle(recipe.frame == t.frame ? W.accent : W.ink).frame(width: 64)
                            }
                        }
                        .buttonStyle(SquishStyle())
                        .accessibilityIdentifier("edit.frame.\(t.id)")
                    }
                }
                .padding(.horizontal, 16)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Text(verbatim: "Paper").font(W.font(12, .heavy)).foregroundStyle(W.ink)
                    ForEach(Array(Self.paperColours.enumerated()), id: \.offset) { i, c in
                        Button {
                            Feedback.shared.play(.pop, intensity: 0.5)
                            change { r in
                                var f = r.frame ?? .classic
                                f.paper = c
                                f.paper2 = c.tone(c.luma > 0.5 ? -0.06 : 0.08)
                                if f.isClassic { f.pattern = "band" }
                                r.frame = f
                            }
                        } label: {
                            Circle().fill(c.color).frame(width: 28, height: 28)
                                .overlay(Circle().strokeBorder(recipe.frame?.paper == c ? W.accent : Color.white.opacity(0.6), lineWidth: recipe.frame?.paper == c ? 3 : 1.5))
                        }
                        .buttonStyle(SquishStyle())
                        .accessibilityIdentifier("edit.paper.\(i)")
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var filtersPane: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(isVideo ? EditFilters.basic + [(id: "8mm", name: "8mm")] : EditFilters.basic, id: \.id) { f in
                        Button {
                            Feedback.shared.play(.knob, intensity: 0.5)
                            change { $0.filter = f.id; if $0.intensity < 0.05 { $0.intensity = 1 } }
                        } label: {
                            VStack(spacing: 4) {
                                Group {
                                    if let t = thumbs[f.id] ?? thumbBase { Image(uiImage: t).resizable().scaledToFill() } else { Color.gray }
                                }
                                .frame(width: 66, height: 66).clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(recipe.filter == f.id ? W.accent : Color.clear, lineWidth: 3))
                                Text(verbatim: f.name).font(W.font(11, .heavy)).foregroundStyle(recipe.filter == f.id ? W.accent : W.ink)
                            }
                        }
                        .buttonStyle(SquishStyle())
                        .accessibilityIdentifier("edit.filter.\(f.id)")
                    }
                }
                .padding(.horizontal, 16)
            }
            if recipe.filter != "original" {
                slider("Intensity", value: $recipe.intensity, range: 0...1, id: "edit.intensity")
            }
        }
    }

    private var adjustPane: some View {
        VStack(spacing: 6) {
            slider("Brightness", value: $recipe.brightness, range: -0.3...0.3, id: "edit.brightness")
            slider("Contrast", value: $recipe.contrast, range: 0.7...1.3, id: "edit.contrast")
            slider("Saturation", value: $recipe.saturation, range: 0...2, id: "edit.saturation")
        }
        .padding(.top, 4)
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, id: String) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: title).font(W.font(13, .heavy)).foregroundStyle(W.ink).frame(width: 84, alignment: .leading)
            Slider(value: value, in: range, onEditingChanged: { editing in if !editing { commit() } })
                .tint(W.accent)
                .accessibilityIdentifier(id)
        }
        .padding(.horizontal, 18)
    }

    private var stickersPane: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(StickerPack.all) { p in
                        Button {
                            Feedback.shared.play(.toggle, intensity: 0.5)
                            pack = p.id
                        } label: {
                            Label(p.title, systemImage: p.icon)
                                .font(W.font(13, .heavy))
                                .foregroundStyle(pack == p.id ? W.onAccent : W.ink)
                                .padding(.horizontal, 11).frame(height: 30)
                                .background(Capsule().fill(pack == p.id ? W.accent2 : W.panelDeep))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("deco.tab.\(p.id)")
                    }
                }
                .padding(.horizontal, 16)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: [GridItem(.fixed(62), spacing: 8), GridItem(.fixed(62), spacing: 8)], spacing: 8) {
                    ForEach(StickerPack.all.first(where: { $0.id == pack })?.items ?? [], id: \.self) { k in
                        Button { add(k) } label: {
                            StickerArt(kind: k, s: 46)
                                .frame(width: 62, height: 62)
                                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.85)))
                                .shadow(color: W.shadow.opacity(0.18), radius: 2, y: 2)
                        }
                        .buttonStyle(SquishStyle())
                        .accessibilityIdentifier("deco.item.\(k.id)")
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: actions

    private func add(_ k: StickerKind) {
        Feedback.shared.play(.pop)
        let n = recipe.stickers.count
        let jitter = CGFloat(n % 5) * 0.06 - 0.12
        var s = PlacedSticker(kind: k, pos: CGPoint(x: 0.5 + jitter, y: 0.42 + jitter * 0.6), scale: 1.2, angle: Double((n % 3) - 1) * 6)
        s.pos = Self.clamped(s.pos, s)
        change { $0.stickers.append(s) }
        selected = s.id
    }

    private func runAuto() {
        guard let photo = basePhoto, !autoBusy else { return }
        autoBusy = true
        Feedback.shared.play(.theme, intensity: 0.7)
        let theme = WorldStore.shared.world
        let v = autoRuns
        autoRuns += 1
        let cached = analysis
        let base = recipe
        DispatchQueue.global(qos: .userInitiated).async {
            var a = cached ?? AutoEditor.analyse(photo)
            // a clip moves: no hat or glasses pinned to where a face was in one still
            if isVideo { a.faces = []; a.eyes = [] }
            DispatchQueue.main.async {
                analysis = a
                var r = AutoEditor.make(base: base, theme: theme, photo: photo, a: a, variation: v)
                if isVideo {
                    r.motion = MotionKind.forTheme(theme.id, mood: theme.group == .classic ? nil : theme.id)?.rawValue ?? (v % 2 == 0 ? MotionKind.sparkles.rawValue : nil)
                    r.develop = v % 2 == 0 ? true : nil
                    r.speed = base.speed
                }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { change { $0 = r } }
                selected = nil
                autoBusy = false
            }
        }
    }

    /// Keeps the whole sticker (its turned bounding box) inside the print.
    static func clamped(_ p: CGPoint, _ st: PlacedSticker) -> CGPoint { StickerMath.clamped(p, st) }

    private func update(_ id: UUID?, _ f: (inout PlacedSticker) -> Void) {
        guard let id, let i = recipe.stickers.firstIndex(where: { $0.id == id }) else { return }
        f(&recipe.stickers[i])
    }

    private func bringToFront(_ id: UUID) {
        guard let i = recipe.stickers.firstIndex(where: { $0.id == id }), i != recipe.stickers.count - 1 else { return }
        let s = recipe.stickers.remove(at: i)
        recipe.stickers.append(s)
    }

    /// Writes the edited print to the album (and Photos), keeping the original + recipe beside it.
    @MainActor private func save() {
        if isVideo { saveVideo(); return }
        guard let base = basePhoto, !saving else { return }
        saving = true
        selected = nil
        // back to exactly the original: put the original file back and forget the edit
        if recipe == original, let side = EditSidecar.load(roll, item.id),
           let d = try? Data(contentsOf: roll.dir.appendingPathComponent(side.file)) {
            let ext = (side.file as NSString).pathExtension
            let media = CapturedMedia(kind: .photo, data: d, fileURL: nil, rawURL: nil, fileExtension: ext.isEmpty ? "jpg" : ext,
                                      lookID: item.lookID, thumbnail: FrameProcessor.thumbnail(from: d))
            _ = roll.replace(item.id, with: media, framed: side.framed, frameSpec: side.frameSpec, noFrame: false)
            EditSidecar.remove(roll, item.id)
            finishSave()
            return
        }
        guard EditSidecar.ensure(roll, item) != nil else { saving = false; return }
        let w: CGFloat = 1000
        let size = PrintGeo.size(w)
        let px = max(base.size.width, base.size.height) * base.scale
        let edited = EditFilters.edited(base, recipe, maxPx: min(4000, px)) ?? base
        let list = recipe.stickers.map { st -> PlacedSticker in var c = st; c.pos = Self.clamped(st.pos, st); return c }
        let flat = ZStack {
            EditedPrint(photo: edited, frame: recipe.frame, width: w)
            ForEach(list) { st in
                StickerArt(kind: st.kind, s: w * 0.2)
                    .scaleEffect(st.scale)
                    .rotationEffect(.degrees(st.angle))
                    .position(x: st.pos.x * w, y: st.pos.y * size.height)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .background(recipe.frame == nil ? Color.black : Color.white)
        .environment(\.layoutDirection, .leftToRight)
        let r = ImageRenderer(content: flat)
        let detail = recipe.frame == nil ? px / w : min(base.size.width, base.size.height) * base.scale / (w * PrintGeo.windowK)
        r.scale = min(4, max(1.5, detail))
        r.isOpaque = true
        guard let out = r.uiImage, let data = out.jpegData(compressionQuality: 0.92) else { saving = false; return }
        if let j = try? JSONEncoder().encode(recipe) { try? j.write(to: EditSidecar.recipeURL(roll, item.id)) }
        let bare = recipe.frame == nil ? out : PrintExport.photoOnly(fromFramed: out)
        let photoData = settings.printFrame ? data : (bare.jpegData(compressionQuality: 0.92) ?? data)
        if LaunchArgs.has("--demo-export"), let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            try? data.write(to: docs.appendingPathComponent("export_framed.jpg"))
            try? bare.jpegData(compressionQuality: 0.9)?.write(to: docs.appendingPathComponent("export_photo.jpg"))
        }
        let media = CapturedMedia(kind: .photo, data: data, fileURL: nil, rawURL: nil, fileExtension: "jpg",
                                  lookID: item.lookID, thumbnail: FrameProcessor.thumbnail(from: data))
        let shotAsset = item.assetID
        let added = roll.replace(item.id, with: media, framed: true, frameSpec: recipe.frame ?? item.frameSpec, noFrame: recipe.frame == nil)
            ?? roll.add(media, framed: true)
        if let added {
            let toPhotos = CapturedMedia(kind: .photo, data: photoData, fileURL: nil, rawURL: nil, fileExtension: "jpg",
                                         lookID: item.lookID, thumbnail: media.thumbnail)
            PhotoSaver.saveDecorated(toPhotos, replacing: shotAsset) { asset in
                DispatchQueue.main.async { roll.setAsset(added.id, asset) }
            }
        }
        finishSave()
    }

    /// Exports the edited clip (off the main thread, with progress) and puts it in the album and Photos; the original
    /// clip and the recipe stay beside it so the edit can change again later.
    @MainActor private func saveVideo() {
        guard let src = videoURL, let geom = video.sourceGeom, !saving else { return }
        saving = true
        selected = nil
        // back to exactly the original: the original clip goes back and the edit is forgotten
        if recipe == original, let side = EditSidecar.load(roll, item.id) {
            let orig = roll.dir.appendingPathComponent(side.file)
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("lahza-orig-\(UUID().uuidString).\((side.file as NSString).pathExtension)")
            if (try? FileManager.default.copyItem(at: orig, to: tmp)) != nil {
                _ = roll.replaceVideo(item.id, with: tmp, thumbnail: Recorder.thumbnail(for: tmp), framed: false, frameSpec: side.frameSpec, noFrame: false)
                EditSidecar.remove(roll, item.id)
                try? FileManager.default.removeItem(at: tmp)
                finishSave()
                return
            }
        }
        // build 60 (owner: taps feel heavy; CI: the save tap blocked the main thread): the progress shows at once,
        // the original is kept aside off the main thread, then the export starts
        exportProgress = 0
        let roll = self.roll, item = self.item
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = EditSidecar.ensure(roll, item) != nil
            Task { @MainActor in
                guard ok else { saving = false; exportProgress = nil; return }
                startVideoExport(src: src, geom: geom)
            }
        }
    }

    @MainActor private func startVideoExport(src: URL, geom: VideoGeom) {
        let withFrame = settings.printFrame
        let r = recipe
        let job = VideoEditExporter.Job(source: src, recipe: r, withFrame: withFrame)
        let layers = VideoEditExporter.layers(job, video: geom.size)
        let ex = VideoEditExporter()
        AppPresence.start()
        exporter = ex
        exportProgress = 0
        // build 54: a long export keeps going for a while if Lahza goes to the background (then pauses until back)
        let bgTask = BackgroundTaskBox()
        bgTask.begin("lahza.video.export")
        video.pause()
        projector?.stop()
        ex.run(job, layers: layers, geom: geom, progress: { p in exportProgress = p }) { url in
            exporter = nil
            bgTask.end()
            guard let url else {
                // cancelled or failed: back to editing (build 54: a failure says so, it never crashes)
                exportProgress = nil
                saving = false
                video.resume()
                syncProjector()
                if !ex.isCancelled {
                    Feedback.shared.play(.button)
                    switch ex.failure {
                    case .memory: exportError = "Not enough free memory to save this video. Close other apps and try again."
                    case .disk: exportError = "Not enough free storage to save this video. Free up some space and try again."
                    default: exportError = "This video couldn't be saved. Please try again."
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { exportError = nil }
                }
                return
            }
            exportProgress = 1
            if let j = try? JSONEncoder().encode(r) { try? j.write(to: EditSidecar.recipeURL(roll, item.id)) }
            if LaunchArgs.has("--demo-export"), let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                let d = docs.appendingPathComponent("export_video.mp4")
                try? FileManager.default.removeItem(at: d)
                try? FileManager.default.copyItem(at: url, to: d)
            }
            // a developing clip starts milky white: its card shows it developed
            let thumb = r.develop == true ? (VideoEditPlayer.poster(url, at: VideoFX.developSeconds + 0.2, maxPx: 360) ?? Recorder.thumbnail(for: url))
                                          : Recorder.thumbnail(for: url)
            let framedPrint = withFrame
            _ = roll.replaceVideo(item.id, with: url, thumbnail: thumb, framed: framedPrint, frameSpec: r.frame ?? item.frameSpec,
                                  noFrame: framedPrint && r.frame == nil)
            let media = CapturedMedia(kind: .video, data: nil, fileURL: url, rawURL: nil, fileExtension: "mp4", lookID: item.lookID, thumbnail: thumb)
            PhotoSaver.save(media) { _ in
                DispatchQueue.main.async { try? FileManager.default.removeItem(at: url) }
            }
            finishSave()
        }
    }

    private func finishSave() {
        Feedback.shared.play(.chime)
        saved = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            saving = false
            close()
        }
    }
}


/// Build 54: a background task that is always ended, also when its time runs out (else the system ends the app).
final class BackgroundTaskBox {
    private var id = UIBackgroundTaskIdentifier.invalid
    func begin(_ name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in self?.end() }
    }
    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

enum StickerMath {
    static func clamped(_ p: CGPoint, _ st: PlacedSticker) -> CGPoint {
        let a = abs(st.angle) * .pi / 180
        let k = abs(cos(a)) + abs(sin(a))
        let hx = 0.1 * st.scale * CGFloat(k) * 1.04 + 0.015
        let hy = hx / PrintGeo.heightK
        func c(_ v: CGFloat, _ h: CGFloat) -> CGFloat { h >= 0.5 ? 0.5 : min(1 - h, max(h, v)) }
        return CGPoint(x: c(p.x, hx), y: c(p.y, hy))
    }
}
