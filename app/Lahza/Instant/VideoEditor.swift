import AVFoundation
import CoreImage
import ImageIO
import os
import VideoToolbox
import SwiftUI
import UIKit

// Build 41 (owner): videos recorded in Lahza get the same editor as photos: Templates | Frames | Filters | Adjust |
// Stickers, Auto, Undo / Redo / Revert, "With frame" / "Video only" and Save, which burns every edit into an MP4
// (audio kept) for the album and Photos. The preview plays the clip in a loop with the colour edits applied by
// AVFoundation's own Core Image pass (off the main thread); the frame and stickers are ordinary views above it.
// The export reads the original frames with AVAssetReader, so its orientation never depends on a player.

// MARK: - orientation

/// A video track's upright geometry, from its natural size and preferred transform.
struct VideoGeom {
    let natural: CGSize
    let orientation: CGImagePropertyOrientation
    /// The upright size (what a player shows).
    let size: CGSize

    init(natural: CGSize, transform t: CGAffineTransform) {
        self.natural = natural
        let a = t.a.rounded(), b = t.b.rounded(), c = t.c.rounded(), d = t.d.rounded()
        let o: CGImagePropertyOrientation
        switch (a, b, c, d) {
        case (0, 1, -1, 0): o = .right
        case (0, -1, 1, 0): o = .left
        case (-1, 0, 0, -1): o = .down
        case (-1, 0, 0, 1): o = .upMirrored
        case (1, 0, 0, -1): o = .downMirrored
        case (0, 1, 1, 0): o = .leftMirrored
        case (0, -1, -1, 0): o = .rightMirrored
        default: o = .up
        }
        orientation = o
        size = VideoGeom.swaps(o) ? CGSize(width: natural.height, height: natural.width) : natural
    }

    static func swaps(_ o: CGImagePropertyOrientation) -> Bool {
        [.left, .right, .leftMirrored, .rightMirrored].contains(o)
    }

    /// A raw frame (as stored in the file) turned upright, origin at zero.
    func upright(raw img: CIImage) -> CIImage {
        let r = orientation == .up ? img : img.oriented(orientation)
        return r.transformed(by: CGAffineTransform(translationX: -r.extent.minX, y: -r.extent.minY))
    }

    /// A frame handed over by a Core Image video composition: AVFoundation already turns frames upright for those
    /// (its render size respects the preferred transform); turn it only when it plainly still lies on its side.
    func uprightComposited(_ img: CIImage) -> CIImage {
        let e = img.extent
        let lying = VideoGeom.swaps(orientation) && abs(e.width - natural.width) < 2 && abs(e.height - natural.height) < 2
            && abs(natural.width - natural.height) > 2
        let r = lying ? img.oriented(orientation) : img
        return r.transformed(by: CGAffineTransform(translationX: -r.extent.minX, y: -r.extent.minY))
    }
}

/// The edit recipe, readable from AVFoundation's render thread while the editor changes it.
final class VideoRecipeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var r = EditRecipe()
    var recipe: EditRecipe {
        get { lock.lock(); defer { lock.unlock() }; return r }
        set { lock.lock(); r = newValue; lock.unlock() }
    }
}

// MARK: - preview player

/// Plays the clip in a loop (muted by default) with the recipe's colour edits.
final class VideoEditPlayer: ObservableObject {
    let player = AVPlayer()
    let box = VideoRecipeBox()
    @Published private(set) var ready = false
    @Published private(set) var geom: VideoGeom?
    @Published private(set) var duration: Double = 0
    @Published var muted = true { didSet { player.isMuted = muted } }
    private var endObserver: NSObjectProtocol?
    private var loadedURL: URL?
    /// The clip being edited and its geometry (the preview may be playing a boomerang proxy instead).
    private(set) var sourceURL: URL?
    @Published private(set) var sourceGeom: VideoGeom?
    @Published private(set) var preparing = false
    private var boomURL: URL?
    private var boomExporter: VideoEditExporter?

    func load(_ url: URL) {
        guard sourceURL == nil else { return }
        sourceURL = url
        play(url)
    }

    private func play(_ url: URL) {
        guard loadedURL != url else { return }
        loadedURL = url
        let box = self.box
        Task { [weak self] in
            let asset = AVURLAsset(url: url)
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let nt = try? await track.load(.naturalSize, .preferredTransform) else { return }
            let nat = nt.0, t = nt.1
            let dur = (try? await asset.load(.duration))?.seconds ?? 0
            let g = VideoGeom(natural: nat, transform: t)
            guard let comp = try? await AVMutableVideoComposition.videoComposition(with: asset, applyingCIFiltersWithHandler: { req in
                let src = g.uprightComposited(req.sourceImage)
                let rs = req.renderSize
                var img = src
                let k = min(rs.width / max(1, src.extent.width), rs.height / max(1, src.extent.height))
                if abs(k - 1) > 0.01 { img = img.transformed(by: CGAffineTransform(scaleX: k, y: k)) }
                let r = box.recipe
                if r.hasColourEdit { img = EditFilters.apply(img, r) }
                if r.hasTimeFX { img = VideoFX.apply(img.cropped(to: CGRect(origin: .zero, size: rs)), r, t: req.compositionTime.seconds) }
                req.finish(with: img.cropped(to: CGRect(origin: .zero, size: rs)), context: nil)
            }) else { return }
            // the preview never needs more than about three screen points per pixel of the print window
            let long = max(g.size.width, g.size.height)
            let k = min(1, 1280 / max(1, long))
            comp.renderSize = CGSize(width: (g.size.width * k / 2).rounded() * 2, height: (g.size.height * k / 2).rounded() * 2)
            let item = AVPlayerItem(asset: asset)
            item.videoComposition = comp
            await MainActor.run {
                guard let self, self.loadedURL == url else { return }
                self.geom = g
                if url == self.sourceURL { self.sourceGeom = g; self.duration = dur }
                self.player.isMuted = self.muted
                self.player.actionAtItemEnd = .none
                self.player.replaceCurrentItem(with: item)
                if let o = self.endObserver { NotificationCenter.default.removeObserver(o) }
                self.endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                    guard let self else { return }
                    self.player.seek(to: .zero)
                    self.applySpeed()
                }
                self.player.play()
                self.ready = true
                self.applySpeed()
            }
        }
    }

    func setRecipe(_ r: EditRecipe) {
        box.recipe = r
        if r.speedMode != speed { speed = r.speedMode; applySpeed() }
    }

    // build 42: the preview plays at the chosen speed. A boomerang plays a small forward-and-back proxy of the
    // clip's first stretch, made once in the background (players do not bounce smoothly in reverse).
    private var speed: VideoSpeed = .normal

    private func applySpeed() {
        guard let src = sourceURL else { return }
        if speed == .boomerang {
            if let b = boomURL {
                if loadedURL != b { play(b); return }
            } else {
                makeBoomerang(src)
            }
        } else if loadedURL != src {
            play(src)
            return
        }
        guard ready else { return }
        player.isMuted = muted || speed != .normal
        switch speed {
        case .normal, .boomerang: player.rate = 1
        case .slow: player.rate = 0.5
        case .fast: player.rate = (player.currentItem?.canPlayFastForward ?? false) ? 4 : 2
        }
    }

    private func makeBoomerang(_ src: URL) {
        guard boomExporter == nil, let g = sourceGeom else { return }
        preparing = true
        var r = EditRecipe()
        r.frame = nil
        r.speed = VideoSpeed.boomerang.rawValue
        let long = max(g.size.width, g.size.height)
        let k = min(1, 720 / max(1, long))
        let out = CGSize(width: (g.size.width * k / 2).rounded() * 2, height: (g.size.height * k / 2).rounded() * 2)
        let layers = VideoEditExporter.Layers(background: nil, overlay: nil, out: out, window: CGRect(origin: .zero, size: out))
        let ex = VideoEditExporter()
        boomExporter = ex
        ex.run(VideoEditExporter.Job(source: src, recipe: r, withFrame: false), layers: layers, geom: g, progress: { _ in }) { [weak self] url in
            guard let self else { return }
            self.boomExporter = nil
            self.preparing = false
            guard let url else { return }
            self.boomURL = url
            if self.speed == .boomerang { self.applySpeed() }
        }
    }

    func pause() { player.pause() }
    func resume() { if ready { player.play(); applySpeed() } }

    func stop() {
        boomExporter?.cancel()
        if let b = boomURL { try? FileManager.default.removeItem(at: b); boomURL = nil }
        player.pause()
        player.replaceCurrentItem(with: nil)
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
        endObserver = nil
    }

    deinit { if let o = endObserver { NotificationCenter.default.removeObserver(o) } }

    /// The upright frame at `seconds` (for thumbnails and Auto).
    static func poster(_ url: URL, at seconds: Double = 0.4, maxPx: CGFloat = 1600) -> UIImage? {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: maxPx, height: maxPx)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.3, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.3, preferredTimescale: 600)
        if let cg = try? gen.copyCGImage(at: CMTime(seconds: seconds, preferredTimescale: 600), actualTime: nil) {
            return UIImage(cgImage: cg)
        }
        if let cg = try? gen.copyCGImage(at: .zero, actualTime: nil) { return UIImage(cgImage: cg) }
        return nil
    }
}

/// An AVPlayerLayer as a view (aspect fill).
struct VideoLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PlayerView {
        let v = PlayerView()
        v.playerLayer.videoGravity = .resizeAspectFill
        v.playerLayer.player = player
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        return v
    }

    func updateUIView(_ v: PlayerView, context: Context) {
        if v.playerLayer.player !== player { v.playerLayer.player = player }
    }
}

// MARK: - export

/// Build 54: whether Lahza is in the background (video exports pause there; the GPU may not be used).
final class AppPresence: @unchecked Sendable {
    static let shared = AppPresence()
    private let lock = NSLock()
    private var bg = false
    var inBackground: Bool { lock.lock(); defer { lock.unlock() }; return bg }
    private var tokens: [NSObjectProtocol] = []
    private init() {
        let nc = NotificationCenter.default
        tokens.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in self?.set(true) })
        tokens.append(nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil) { [weak self] _ in self?.set(false) })
    }
    private func set(_ v: Bool) { lock.lock(); bg = v; lock.unlock() }
    /// Starts listening (call on the main thread before an export).
    static func start() { _ = shared }
}

/// Burns a recipe into an MP4: frame, colour edits and stickers, audio kept, upright.
final class VideoEditExporter: @unchecked Sendable {
    struct Job {
        let source: URL
        let recipe: EditRecipe
        /// true: the whole print (frame or the no-frame print); false: the clip only, at its own shape.
        let withFrame: Bool
    }

    private let queue = DispatchQueue(label: "lahza.video.export", qos: .userInitiated)
    private var reader: AVAssetReader?
    private var writer: AVAssetWriter?
    private var cancelled = false
    private let lock = NSLock()

    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }

    /// Build 54: only raises the flag. The frame loop checks it before every frame and the export's own queue then
    /// cancels the writer, so the writer is never cancelled underneath an append on another thread (an exception).
    func cancel() {
        lock.lock(); cancelled = true; lock.unlock()
    }

    /// Output size of the print export: 1080 wide (1080 x 1242), smaller for a small clip.
    /// UI tests on CI simulators render on the CPU: a small export keeps them short.
    static var testScale: CGFloat { LaunchArgs.has("--small-export") ? 0.35 : 1 }

    /// Build 54 (owner: Camera-app quality): no 1080 cap any more. The print keeps every pixel of the clip's
    /// square in its window (a 1080 clip gives a 1228 x 1412 print); a 4K clip's print is 2160 x 2484 (its window
    /// 1900 px: the phone's video encoder is only sure up to about 4K-sized frames).
    static let maxPrintWidth: CGFloat = 2160
    static func printSize(for video: CGSize) -> CGSize {
        let minSide = min(video.width, video.height)
        let w = (max(540, min(maxPrintWidth, (minSide / PrintGeo.windowK / 2).rounded() * 2)) * testScale / 2).rounded() * 2
        return CGSize(width: w, height: (w * PrintGeo.heightK / 2).rounded() * 2)
    }

    /// "Video only": the clip's own centred square (the print's shape), at the clip's own resolution.
    static func clipSize(for video: CGSize) -> CGSize {
        let side = (min(video.width, video.height) * testScale / 2).rounded(.down) * 2
        return CGSize(width: max(2, side), height: max(2, side))
    }

    /// The still layers (frame card, stickers), drawn once on the main thread before the frames run.
    struct Layers {
        var background: CIImage?
        var overlay: CIImage?
        var out: CGSize
        /// Where the clip goes, in Core Image coordinates (origin bottom-left) of the output.
        var window: CGRect
    }

    @MainActor static func layers(_ job: Job, video: CGSize) -> Layers {
        let r = job.recipe
        let list = r.stickers.map { st -> PlacedSticker in var c = st; c.pos = StickerMath.clamped(st.pos, st); return c }
        if job.withFrame {
            let out = printSize(for: video)
            let w = out.width
            var bg: CIImage?
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1
            fmt.opaque = true
            let card = UIGraphicsImageRenderer(size: out, format: fmt).image { ctx in
                let c = ctx.cgContext
                if let f = r.frame {
                    UIColor.white.setFill()
                    c.fill(CGRect(origin: .zero, size: out))
                    PrintFrameArt.draw(f, in: c, size: out)
                } else {
                    UIColor.black.setFill()
                    c.fill(CGRect(origin: .zero, size: out))
                }
            }
            if let cg = card.cgImage { bg = CIImage(cgImage: cg) }
            let pr = r.photoRect
            let win = CGRect(x: pr.minX * w, y: pr.minY * w, width: pr.width * w, height: pr.height * w)
            let ciWin = CGRect(x: win.minX, y: out.height - win.maxY, width: win.width, height: win.height).integral
                .intersection(CGRect(origin: .zero, size: out))
            var ov: CIImage?
            if !list.isEmpty {
                let v = ZStack {
                    ForEach(list) { st in
                        StickerArt(kind: st.kind, s: w * 0.2)
                            .scaleEffect(st.scale)
                            .rotationEffect(.degrees(st.angle))
                            .position(x: st.pos.x * w, y: st.pos.y * out.height)
                    }
                }
                .frame(width: out.width, height: out.height)
                .environment(\.layoutDirection, .leftToRight)
                let ir = ImageRenderer(content: v)
                ir.scale = 1
                ir.isOpaque = false
                if let cg = ir.cgImage { ov = CIImage(cgImage: cg) }
            }
            return Layers(background: bg, overlay: ov, out: out, window: ciWin)
        }
        // the clip only: stickers that sit on the picture move with it, those on the frame margin stay off.
        // build 54: the clip is its centred square (the print's shape); compose() aspect-fills it into `out`
        let out = clipSize(for: video)
        let video = CGSize(width: min(video.width, video.height), height: min(video.width, video.height))
        let area = r.photoRect
        let k = max(area.width / max(1, video.width), area.height / max(1, video.height))
        let ox = area.minX + (area.width - video.width * k) / 2, oy = area.minY + (area.height - video.height * k) / 2
        let s = out.width / max(1, video.width)
        var placed: [(PlacedSticker, CGPoint)] = []
        for st in list {
            let p = CGPoint(x: st.pos.x, y: st.pos.y * PrintGeo.heightK)
            guard area.contains(p) else { continue }
            let vx = (p.x - ox) / k * s, vy = (p.y - oy) / k * s
            placed.append((st, CGPoint(x: vx, y: vy)))
        }
        var ov: CIImage?
        if !placed.isEmpty {
            let base = 0.2 / k * s
            let v = ZStack {
                ForEach(placed, id: \.0.id) { st, p in
                    StickerArt(kind: st.kind, s: base)
                        .scaleEffect(st.scale)
                        .rotationEffect(.degrees(st.angle))
                        .position(x: p.x, y: p.y)
                }
            }
            .frame(width: out.width, height: out.height)
            .environment(\.layoutDirection, .leftToRight)
            let ir = ImageRenderer(content: v)
            ir.scale = 1
            ir.isOpaque = false
            if let cg = ir.cgImage { ov = CIImage(cgImage: cg) }
        }
        return Layers(background: nil, overlay: ov, out: out, window: CGRect(origin: .zero, size: out))
    }

    /// One output frame from an upright source frame.
    static func compose(_ src: CIImage, recipe r: EditRecipe, layers L: Layers, t: Double = 0) -> CIImage {
        let win = L.window
        let k = max(win.width / max(1, src.extent.width), win.height / max(1, src.extent.height))
        let w = src.extent.width * k, h = src.extent.height * k
        var img = src.transformed(by: CGAffineTransform(scaleX: k, y: k))
        img = img.transformed(by: CGAffineTransform(translationX: win.midX - w / 2 - img.extent.minX, y: win.midY - h / 2 - img.extent.minY))
        img = img.cropped(to: win)
        if r.hasColourEdit { img = EditFilters.apply(img, r) }
        if r.hasTimeFX { img = VideoFX.apply(img, r, t: t) }
        if let bg = L.background { img = img.composited(over: bg) }
        if let ov = L.overlay { img = ov.composited(over: img) }
        if let m = r.motionKind { img = MotionStickers.composite(m, t: t, over: img, size: L.out) }
        return img.cropped(to: CGRect(origin: .zero, size: L.out))
    }

    /// Why an export stopped without a file (nil while it runs or when it finished).
    enum Failure: String { case cancelled, unreadable, writer, memory, disk }
    private var failureReason: Failure?
    var failure: Failure? { lock.lock(); defer { lock.unlock() }; return failureReason }
    private func fail(_ f: Failure) { lock.lock(); if failureReason == nil { failureReason = f }; lock.unlock() }

    /// QA bench only: export with the build 47-53 loop instead (before / after on the same clip). Never set by the app.
    static var useLegacy = false

    /// Headroom the export keeps: below this much free memory it stops cleanly (friendly error) instead of being
    /// killed by the system. 0 on the simulator (no limit reported), so the check is off there.
    static let memoryFloor: Int = 160 * 1_048_576

    /// Runs the export off the main thread. `progress` and `done` arrive on the main queue.
    /// Build 42: speed modes (slow-mo stretches time, time-lapse keeps every few frames, a boomerang plays the
    /// first stretch forward and back twice), time effects at output time, the projector's sound.
    /// Build 54 (owner crash while saving a Slow-mo + Snow + Developing clip): the frame loop is streaming. Every frame
    /// (read, compose, render, append) runs inside its own autorelease pool so no decoded frame outlives its turn;
    /// the GPU render is waited for before the buffer goes to the encoder; the writer's status is checked before
    /// every append (appending to a failed writer raises an exception: a crash) and every failure ends in `done(nil)`
    /// with `failure` set, never a crash.
    func run(_ job: Job, layers: Layers, geom: VideoGeom, progress: @escaping (Double) -> Void, done: @escaping (URL?) -> Void) {
        if Self.useLegacy { runLegacy(job, layers: layers, geom: geom, progress: progress, done: done); return }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("lahza-edit-\(UUID().uuidString).mp4")
        queue.async { [self] in
            let finish: (URL?) -> Void = { [self] u in
                if u == nil {
                    if isCancelled { fail(.cancelled) }
                    try? FileManager.default.removeItem(at: out)
                }
                DispatchQueue.main.async { done(u) }
            }
            let asset = AVURLAsset(url: job.source)
            let sem = DispatchSemaphore(value: 0)
            var vTrack: AVAssetTrack?, aTrack: AVAssetTrack?, duration = CMTime.zero
            var aFormat: CMFormatDescription?, vFormat: CMFormatDescription?
            var srcRate: Float = 0, srcFPS: Float = 30, srcSize = CGSize.zero
            Task {
                vTrack = try? await asset.loadTracks(withMediaType: .video).first
                aTrack = try? await asset.loadTracks(withMediaType: .audio).first
                duration = (try? await asset.load(.duration)) ?? .zero
                if let a = aTrack { aFormat = (try? await a.load(.formatDescriptions))?.first }
                if let v = vTrack {
                    vFormat = (try? await v.load(.formatDescriptions))?.first
                    srcRate = (try? await v.load(.estimatedDataRate)) ?? 0
                    srcFPS = (try? await v.load(.nominalFrameRate)) ?? 30
                    srcSize = (try? await v.load(.naturalSize)) ?? .zero
                }
                sem.signal()
            }
            sem.wait()
            let r = job.recipe
            let speed = r.speedMode
            let projector = r.isEightMM && r.projector == true
            guard let vt = vTrack, !isCancelled,
                  let rd = try? AVAssetReader(asset: asset),
                  let wr = try? AVAssetWriter(outputURL: out, fileType: .mp4) else { fail(.unreadable); finish(nil); return }
            reader = rd
            writer = wr
            // build 54 (owner: Camera-app quality): HDR clips (HLG / PQ) stay HDR: 10-bit frames in, 10-bit HEVC out
            // with the same colour tags; everything else is HEVC 8-bit. The bit rate follows the source's own.
            let transfer = vFormat.flatMap { CMFormatDescriptionGetExtension($0, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String }
            let hlg = transfer == (kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String)
            let pq = transfer == (kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String)
            let hdr = hlg || pq
            let pixFormat = hdr ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_32BGRA
            let vOut = AVAssetReaderTrackOutput(track: vt, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: pixFormat])
            vOut.alwaysCopiesSampleData = false
            guard rd.canAdd(vOut) else { fail(.unreadable); finish(nil); return }
            rd.add(vOut)
            let size = layers.out
            guard size.width >= 2, size.height >= 2 else { fail(.unreadable); finish(nil); return }
            let outPx = Double(size.width * size.height)
            let fps = Double(srcFPS > 1 ? srcFPS : 30)
            let srcPx = Double(max(1, srcSize.width * srcSize.height))
            // the source's bits per pixel carried over (+25 % for a second generation), never below a high floor
            // (~0.1 bit per pixel per frame, Camera's own HEVC is about that), at most 160 Mbit/s
            let fromSource = Double(srcRate) * outPx / srcPx * 1.25
            let bitRate = Int(min(160_000_000, max(8_000_000, fromSource, outPx * fps * 0.1)))
            var compression: [String: Any] = [AVVideoAverageBitRateKey: bitRate, AVVideoExpectedSourceFrameRateKey: Int(fps.rounded())]
            var vSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.hevc,
                AVVideoWidthKey: Int(size.width),
                AVVideoHeightKey: Int(size.height),
            ]
            var renderSpace = CGColorSpace(name: CGColorSpace.sRGB)
            if hdr {
                compression[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String
                vSettings[AVVideoColorPropertiesKey] = [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                    AVVideoTransferFunctionKey: hlg ? AVVideoTransferFunction_ITU_R_2100_HLG : AVVideoTransferFunction_SMPTE_ST_2084_PQ,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
                ]
                renderSpace = CGColorSpace(name: hlg ? CGColorSpace.itur_2100_HLG : CGColorSpace.itur_2100_PQ)
            } else {
                vSettings[AVVideoColorPropertiesKey] = [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
                ]
            }
            vSettings[AVVideoCompressionPropertiesKey] = compression
            // an encoder that cannot take HEVC (some simulators): H.264 High at the same size and rate
            if !wr.canApply(outputSettings: vSettings, forMediaType: .video) {
                vSettings[AVVideoCodecKey] = AVVideoCodecType.h264
                vSettings[AVVideoColorPropertiesKey] = nil
                vSettings[AVVideoCompressionPropertiesKey] = [AVVideoAverageBitRateKey: bitRate, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel]
            }
            let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: vSettings)
            vIn.expectsMediaDataInRealTime = false
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vIn, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: pixFormat,
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height),
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            ])
            guard wr.canAdd(vIn) else { fail(.writer); finish(nil); return }
            wr.add(vIn)
            let srcDur = max(0.1, duration.seconds.isFinite ? duration.seconds : 0.1)
            let span = min(VideoSpeed.boomerangSpan, srcDur)
            let outDur: Double = speed == .boomerang ? span * 4 : srcDur * speed.stretch
            // storage: the file this makes (video + sound) and a margin must fit, else a clear message, not a failed file
            let need = Int64(Double(bitRate + 256_000) / 8 * outDur * 1.1) + 150 * 1_048_576
            if Recorder.freeBytes() < need { fail(.disk); finish(nil); return }
            // audio: the clip's own sound at normal speed, the projector's clatter mixed in or, when the clip's sound is
            // off (other speeds) or missing, on its own. Build 54: an AAC track with nothing mixed in is copied as it is
            // (no second encode); otherwise AAC again at the clip's own rate and channels, 128 / 256 kbit/s.
            var aOut: AVAssetReaderTrackOutput?, aIn: AVAssetWriterInput?
            var aRate = 44_100.0, aCh = 1
            let keepSound = speed == .normal && aTrack != nil
            if keepSound, let at = aTrack, let fd = aFormat, let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fd)?.pointee {
                aCh = max(1, min(2, Int(asbd.mChannelsPerFrame)))
                aRate = asbd.mSampleRate > 0 ? asbd.mSampleRate : 44_100
                if !projector && asbd.mFormatID == kAudioFormatMPEG4AAC {
                    let o = AVAssetReaderTrackOutput(track: at, outputSettings: nil)
                    let i = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: fd)
                    i.expectsMediaDataInRealTime = false
                    if rd.canAdd(o), wr.canAdd(i) { rd.add(o); wr.add(i); aOut = o; aIn = i }
                }
                if aIn == nil {
                    let o = AVAssetReaderTrackOutput(track: at, outputSettings: [
                        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
                        AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
                        AVNumberOfChannelsKey: aCh, AVSampleRateKey: aRate,
                    ])
                    let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                        AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: aCh, AVSampleRateKey: aRate,
                        AVEncoderBitRateKey: aCh == 1 ? 128_000 : 256_000,
                    ])
                    i.expectsMediaDataInRealTime = false
                    if rd.canAdd(o), wr.canAdd(i) { rd.add(o); wr.add(i); aOut = o; aIn = i }
                }
            } else if projector {
                let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 1, AVSampleRateKey: 44_100, AVEncoderBitRateKey: 96_000,
                ])
                i.expectsMediaDataInRealTime = false
                if wr.canAdd(i) { wr.add(i); aIn = i }
            }
            let projLoop: [Int16] = projector ? ProjectorSound.samples(rate: aRate, seconds: 2) : []
            guard rd.startReading() else { fail(.unreadable); finish(nil); return }
            let ctx = SharedCI.context
            let cs = renderSpace
            let jpegSpace = CGColorSpace(name: CGColorSpace.sRGB)
            /// Renders `img` into `pb` and waits for the GPU, so nothing of the frame is still in flight afterwards.
            func render(_ img: CIImage, into pb: CVPixelBuffer) -> Bool {
                let dest = CIRenderDestination(pixelBuffer: pb)
                if let cs { dest.colorSpace = cs }
                guard let task = try? ctx.startTask(toRender: img, from: CGRect(origin: .zero, size: CGSize(width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb))),
                                                    to: dest, at: .zero) else { return false }
                return (try? task.waitUntilCompleted()) != nil
            }
            func lowMemory() -> Bool {
                let avail = os_proc_available_memory()
                return avail > 0 && avail < Self.memoryFloor
            }
            // boomerang: the first stretch, upright and scaled to the window, kept as JPEG in memory (small)
            var stored: [Data] = []
            var storedStep = 1.0 / 30
            if speed == .boomerang {
                var times: [Double] = []
                let maxSide = max(layers.window.width, layers.window.height)
                var reading = true
                while reading, !isCancelled {
                    autoreleasepool {
                        guard let sb = vOut.copyNextSampleBuffer() else { reading = false; return }
                        let t = CMSampleBufferGetPresentationTimeStamp(sb).seconds
                        if times.isEmpty == false, t - times[0] > span { reading = false; return }
                        guard let px = CMSampleBufferGetImageBuffer(sb) else { return }
                        var img = geom.upright(raw: CIImage(cvPixelBuffer: px))
                        let k = min(1, maxSide / max(img.extent.width, img.extent.height) * 1.05)
                        if k < 0.999 { img = img.transformed(by: CGAffineTransform(scaleX: k, y: k)) }
                        if let cs = jpegSpace, let d = ctx.jpegRepresentation(of: img, colorSpace: cs,
                                                                   options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.9]) {
                            stored.append(d)
                            times.append(t)
                            let frac = (t - times[0]) / span
                            DispatchQueue.main.async { progress(min(0.25, frac * 0.25)) }
                        }
                    }
                }
                rd.cancelReading()
                if times.count > 1 { storedStep = max(1.0 / 60, (times.last! - times.first!) / Double(times.count - 1)) }
                guard stored.count > 1, !isCancelled else { fail(.unreadable); finish(nil); return }
            }
            // the first frame decides where the output starts: a clip's first frame need not be at zero
            var first: CMSampleBuffer?
            if speed != .boomerang {
                while !isCancelled, let sb = vOut.copyNextSampleBuffer() {
                    if CMSampleBufferGetImageBuffer(sb) != nil { first = sb; break }
                }
                guard first != nil else { fail(.unreadable); finish(nil); return }
            }
            let firstPTS = first.map { CMSampleBufferGetPresentationTimeStamp($0) } ?? .zero
            let t0 = firstPTS.isNumeric ? firstPTS.seconds : 0
            guard wr.startWriting() else { fail(.writer); finish(nil); return }
            // normal speed keeps the clip's own times (its sound stays in sync), from the first frame; others start at zero
            wr.startSession(atSourceTime: speed == .normal && firstPTS.isNumeric ? firstPTS : .zero)
            guard adaptor.pixelBufferPool != nil else { wr.cancelWriting(); fail(.writer); finish(nil); return }
            // the frame source: (upright picture, output time) or nil at the end
            var order: [Int] = []
            if speed == .boomerang {
                let n = stored.count
                let fwd = Array(0..<n), back = n > 2 ? Array((1..<(n - 1)).reversed()) : []
                order = fwd + back + fwd + back + [0]
            }
            var cursor = 0
            var lastOut = -1.0
            let next: () -> (CIImage, Double)? = { [self] in
                if speed == .boomerang {
                    guard cursor < order.count, let img = CIImage(data: stored[order[cursor]]) else { return nil }
                    let t = Double(cursor) * storedStep
                    cursor += 1
                    return (img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY)), t)
                }
                while !isCancelled {
                    let sb: CMSampleBuffer
                    if let f = first { sb = f; first = nil } else {
                        guard let s = vOut.copyNextSampleBuffer() else { return nil }
                        sb = s
                    }
                    guard let px = CMSampleBufferGetImageBuffer(sb) else { continue }
                    let pts = CMSampleBufferGetPresentationTimeStamp(sb)
                    guard pts.isNumeric else { continue }
                    let t = speed == .normal ? pts.seconds : (pts.seconds - t0) * speed.stretch
                    if speed == .fast, t < lastOut + 1.0 / 30 - 0.001 { continue }
                    // strictly rising times only (equal or older times make the writer fail)
                    if t <= lastOut + 0.0005 { continue }
                    lastOut = t
                    return (geom.upright(raw: CIImage(cvPixelBuffer: px)), t)
                }
                return nil
            }
            let total = max(0.1, outDur)
            let tBase = speed == .normal ? t0 : 0
            let base0 = speed == .boomerang ? 0.25 : 0.0
            let group = DispatchGroup()
            var lastReport = -1.0
            group.enter()
            let vq = DispatchQueue(label: "lahza.video.export.v", qos: .userInitiated)
            var vDone = false
            let endVideo: () -> Void = {
                guard !vDone else { return }
                vDone = true
                if wr.status == .writing { vIn.markAsFinished() }
                group.leave()
            }
            vIn.requestMediaDataWhenReady(on: vq) { [self] in
                while !vDone && vIn.isReadyForMoreMediaData {
                    if isCancelled { endVideo(); return }
                    if wr.status != .writing { fail(.writer); endVideo(); return }
                    if lowMemory() { fail(.memory); endVideo(); return }
                    // build 54: in the background the GPU is off limits: wait (the file stays open) until Lahza is back
                    while AppPresence.shared.inBackground && !isCancelled { usleep(200_000) }
                    if isCancelled { endVideo(); return }
                    // one frame per pool: the decoded frame, its Core Image graph and the output buffer all go here
                    let step: Bool = autoreleasepool {
                        guard let nx = next() else { return false }
                        let t = nx.1
                        let frame = VideoEditExporter.compose(nx.0, recipe: r, layers: layers, t: t)
                        var made: CVPixelBuffer?
                        guard let pool = adaptor.pixelBufferPool,
                              CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess, let ob = made else { fail(.writer); return false }
                        guard render(frame, into: ob) else { fail(.writer); return false }
                        guard wr.status == .writing, adaptor.append(ob, withPresentationTime: CMTime(seconds: t, preferredTimescale: 60_000)) else {
                            fail(.writer); return false
                        }
                        let p = base0 + (1 - base0) * min(1, max(0, t - tBase) / total)
                        if p - lastReport > 0.02 { lastReport = p; DispatchQueue.main.async { progress(p) } }
                        return true
                    }
                    if !step { endVideo(); return }
                }
            }
            if let aIn {
                group.enter()
                let aq = DispatchQueue(label: "lahza.video.export.a", qos: .userInitiated)
                var aDone = false
                var genFrame = 0
                let genTotal = Int(outDur * 44_100)
                let endAudio: () -> Void = {
                    guard !aDone else { return }
                    aDone = true
                    if wr.status == .writing { aIn.markAsFinished() }
                    group.leave()
                }
                aIn.requestMediaDataWhenReady(on: aq) { [self] in
                    while !aDone && aIn.isReadyForMoreMediaData {
                        if isCancelled || wr.status != .writing { endAudio(); return }
                        let more: Bool = autoreleasepool {
                            if let aOut {
                                guard let sb = aOut.copyNextSampleBuffer() else { return false }
                                if projector { ProjectorSound.mix(into: sb, loop: projLoop, rate: aRate, channels: aCh) }
                                return aIn.append(sb)
                            }
                            // the projector on its own, in 4096-frame buffers
                            guard genFrame < genTotal else { return false }
                            let n = min(4096, genTotal - genFrame)
                            var chunk = [Int16](repeating: 0, count: n)
                            for k in 0..<n { chunk[k] = projLoop.isEmpty ? 0 : projLoop[(genFrame + k) % projLoop.count] }
                            genFrame += n
                            if let sb = ProjectorSound.buffer(chunk, rate: 44_100, at: CMTime(value: CMTimeValue(genFrame - n), timescale: 44_100)) {
                                return aIn.append(sb)
                            }
                            return true
                        }
                        if !more { endAudio(); return }
                    }
                }
            }
            group.notify(queue: queue) { [self] in
                let readFailed = speed != .boomerang && rd.status == .failed
                if readFailed { fail(.unreadable) }
                if isCancelled || failure != nil || wr.status != .writing {
                    if wr.status == .writing { wr.cancelWriting() }
                    if failure == nil { fail(isCancelled ? .cancelled : .writer) }
                    if rd.status == .reading { rd.cancelReading() }
                    finish(nil)
                    return
                }
                if rd.status == .reading { rd.cancelReading() }
                wr.finishWriting { [self] in
                    if wr.status != .completed { fail(.writer) }
                    finish(wr.status == .completed ? out : nil)
                }
            }
        }
    }

    /// QA bench only (build 54 crash measurement): the build 47-53 export loop, kept to measure before / after.
    func runLegacy(_ job: Job, layers: Layers, geom: VideoGeom, progress: @escaping (Double) -> Void, done: @escaping (URL?) -> Void) {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("lahza-edit-\(UUID().uuidString).mp4")
        queue.async { [self] in
            let finish: (URL?) -> Void = { u in DispatchQueue.main.async { done(u) } }
            let asset = AVURLAsset(url: job.source)
            let sem = DispatchSemaphore(value: 0)
            var vTrack: AVAssetTrack?, aTrack: AVAssetTrack?, duration = CMTime.zero
            var aFormat: CMFormatDescription?
            Task {
                vTrack = try? await asset.loadTracks(withMediaType: .video).first
                aTrack = try? await asset.loadTracks(withMediaType: .audio).first
                duration = (try? await asset.load(.duration)) ?? .zero
                if let a = aTrack { aFormat = (try? await a.load(.formatDescriptions))?.first }
                sem.signal()
            }
            sem.wait()
            let r = job.recipe
            let speed = r.speedMode
            let projector = r.isEightMM && r.projector == true
            guard let vt = vTrack, !isCancelled,
                  let rd = try? AVAssetReader(asset: asset),
                  let wr = try? AVAssetWriter(outputURL: out, fileType: .mp4) else { finish(nil); return }
            reader = rd
            writer = wr
            let vOut = AVAssetReaderTrackOutput(track: vt, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            vOut.alwaysCopiesSampleData = false
            guard rd.canAdd(vOut) else { finish(nil); return }
            rd.add(vOut)
            let size = layers.out
            let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: Int(size.width),
                AVVideoHeightKey: Int(size.height),
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: max(6_000_000, Int(size.width * size.height * 7)),
                                                  AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
            ])
            vIn.expectsMediaDataInRealTime = false
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vIn, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height),
            ])
            guard wr.canAdd(vIn) else { finish(nil); return }
            wr.add(vIn)
            let srcDur = max(0.1, duration.seconds)
            let span = min(VideoSpeed.boomerangSpan, srcDur)
            let outDur: Double = speed == .boomerang ? span * 4 : srcDur * speed.stretch
            // audio: the clip's own sound at normal speed (decoded, AAC again: an MP4 takes AAC), the projector's
            // clatter mixed in or, when the clip's sound is off (other speeds) or missing, on its own
            var aOut: AVAssetReaderTrackOutput?, aIn: AVAssetWriterInput?
            var aRate = 44_100.0, aCh = 1
            let keepSound = speed == .normal && aTrack != nil
            if keepSound, let at = aTrack, let fd = aFormat, let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fd)?.pointee {
                aCh = max(1, min(2, Int(asbd.mChannelsPerFrame)))
                aRate = asbd.mSampleRate > 0 ? asbd.mSampleRate : 44_100
                let o = AVAssetReaderTrackOutput(track: at, outputSettings: [
                    AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
                    AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
                    AVNumberOfChannelsKey: aCh, AVSampleRateKey: aRate,
                ])
                let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: aCh, AVSampleRateKey: aRate,
                    AVEncoderBitRateKey: aCh == 1 ? 96_000 : 160_000,
                ])
                i.expectsMediaDataInRealTime = false
                if rd.canAdd(o), wr.canAdd(i) { rd.add(o); wr.add(i); aOut = o; aIn = i }
            } else if projector {
                let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 1, AVSampleRateKey: 44_100, AVEncoderBitRateKey: 96_000,
                ])
                i.expectsMediaDataInRealTime = false
                if wr.canAdd(i) { wr.add(i); aIn = i }
            }
            let projLoop: [Int16] = projector ? ProjectorSound.samples(rate: aRate, seconds: 2) : []
            guard rd.startReading() else { finish(nil); return }
            // boomerang: the first stretch, upright and scaled to the window, kept as JPEG in memory (small)
            var stored: [Data] = []
            var storedStep = 1.0 / 30
            let ctx = SharedCI.context
            let cs = CGColorSpace(name: CGColorSpace.sRGB)
            if speed == .boomerang {
                var times: [Double] = []
                let maxSide = max(layers.window.width, layers.window.height)
                while !isCancelled, let sb = vOut.copyNextSampleBuffer() {
                    let t = CMSampleBufferGetPresentationTimeStamp(sb).seconds
                    if t > span { break }
                    guard let px = CMSampleBufferGetImageBuffer(sb) else { continue }
                    autoreleasepool {
                        var img = geom.upright(raw: CIImage(cvPixelBuffer: px))
                        let k = min(1, maxSide / max(img.extent.width, img.extent.height) * 1.05)
                        if k < 0.999 { img = img.transformed(by: CGAffineTransform(scaleX: k, y: k)) }
                        if let cs, let d = ctx.jpegRepresentation(of: img, colorSpace: cs,
                                                                   options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.9]) {
                            stored.append(d)
                            times.append(t)
                        }
                    }
                    DispatchQueue.main.async { progress(min(0.25, t / span * 0.25)) }
                }
                rd.cancelReading()
                if times.count > 1 { storedStep = max(1.0 / 60, (times.last! - times.first!) / Double(times.count - 1)) }
                guard stored.count > 1, !isCancelled else { finish(nil); return }
            }
            guard wr.startWriting() else { finish(nil); return }
            wr.startSession(atSourceTime: .zero)
            // the frame source: (upright picture, output time) or nil at the end
            var order: [Int] = []
            if speed == .boomerang {
                let n = stored.count
                let fwd = Array(0..<n), back = Array((1..<(n - 1)).reversed())
                order = fwd + back + fwd + back + [0]
            }
            var cursor = 0
            var lastOut = -1.0
            var startPTS: Double?
            let next: () -> (CIImage, Double)? = { [self] in
                if speed == .boomerang {
                    guard cursor < order.count, let img = CIImage(data: stored[order[cursor]]) else { return nil }
                    let t = Double(cursor) * storedStep
                    cursor += 1
                    return (img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY)), t)
                }
                while !isCancelled, let sb = vOut.copyNextSampleBuffer() {
                    guard let px = CMSampleBufferGetImageBuffer(sb) else { continue }
                    let pts = CMSampleBufferGetPresentationTimeStamp(sb).seconds
                    // normal speed keeps the clip's own times (so its sound stays in sync); others start at zero
                    let base = speed == .normal ? 0 : (startPTS ?? pts)
                    if startPTS == nil { startPTS = pts }
                    let t = (pts - base) * speed.stretch
                    if speed == .fast, t < lastOut + 1.0 / 30 - 0.001 { continue }
                    if t <= lastOut { continue }
                    lastOut = t
                    return (geom.upright(raw: CIImage(cvPixelBuffer: px)), t)
                }
                return nil
            }
            let total = max(0.1, outDur)
            let base0 = speed == .boomerang ? 0.25 : 0.0
            let group = DispatchGroup()
            var lastReport = -1.0
            group.enter()
            let vq = DispatchQueue(label: "lahza.video.export.v", qos: .userInitiated)
            var vDone = false
            vIn.requestMediaDataWhenReady(on: vq) { [self] in
                while vIn.isReadyForMoreMediaData && !vDone {
                    if isCancelled { vDone = true; vIn.markAsFinished(); group.leave(); return }
                    guard let nx = next() else { vDone = true; vIn.markAsFinished(); group.leave(); return }
                    let src = nx.0, t = nx.1
                    autoreleasepool {
                        let frame = VideoEditExporter.compose(src, recipe: r, layers: layers, t: t)
                        var ob: CVPixelBuffer?
                        if let pool = adaptor.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &ob) }
                        if let ob {
                            ctx.render(frame, to: ob, bounds: CGRect(origin: .zero, size: size), colorSpace: cs)
                            adaptor.append(ob, withPresentationTime: CMTime(seconds: t, preferredTimescale: 6000))
                        }
                    }
                    let p = base0 + (1 - base0) * min(1, t / total)
                    if p - lastReport > 0.02 { lastReport = p; DispatchQueue.main.async { progress(p) } }
                }
            }
            if let aIn {
                group.enter()
                let aq = DispatchQueue(label: "lahza.video.export.a", qos: .userInitiated)
                var aDone = false
                var genFrame = 0
                let genTotal = Int(outDur * 44_100)
                aIn.requestMediaDataWhenReady(on: aq) { [self] in
                    while aIn.isReadyForMoreMediaData && !aDone {
                        if isCancelled { aDone = true; aIn.markAsFinished(); group.leave(); return }
                        if let aOut {
                            guard let sb = aOut.copyNextSampleBuffer() else { aDone = true; aIn.markAsFinished(); group.leave(); return }
                            if projector { ProjectorSound.mix(into: sb, loop: projLoop, rate: aRate, channels: aCh) }
                            aIn.append(sb)
                        } else {
                            // the projector on its own, in 4096-frame buffers
                            guard genFrame < genTotal else { aDone = true; aIn.markAsFinished(); group.leave(); return }
                            let n = min(4096, genTotal - genFrame)
                            var chunk = [Int16](repeating: 0, count: n)
                            for k in 0..<n { chunk[k] = projLoop.isEmpty ? 0 : projLoop[(genFrame + k) % projLoop.count] }
                            if let sb = ProjectorSound.buffer(chunk, rate: 44_100, at: CMTime(value: CMTimeValue(genFrame), timescale: 44_100)) {
                                aIn.append(sb)
                            }
                            genFrame += n
                        }
                    }
                }
            }
            group.notify(queue: queue) { [self] in
                if isCancelled || (speed != .boomerang && rd.status == .failed) {
                    wr.cancelWriting()
                    try? FileManager.default.removeItem(at: out)
                    finish(nil)
                    return
                }
                if speed != .normal { rd.cancelReading() }
                wr.finishWriting {
                    finish(wr.status == .completed ? out : nil)
                }
            }
        }
    }
}

// MARK: - demo clip (simulator / UI tests: no camera)

enum DemoVideo {
    /// A 1.2 s clip of the bundled demo scene, stored on its side with a 90° transform (as a phone stores a turned
    /// clip), so the editor's orientation handling is exercised. A white ball moves across so it visibly plays.
    static func make(_ done: @escaping (URL?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("lahza-demo-\(UUID().uuidString).mov")
            guard let src = Bundle.main.url(forResource: "demo_scene", withExtension: "jpg").flatMap({ CIImage(contentsOf: $0) }),
                  let w = try? AVAssetWriter(outputURL: url, fileType: .mov) else { DispatchQueue.main.async { done(nil) }; return }
            let uw: CGFloat = 720, uh: CGFloat = 1280   // upright
            let k = max(uw / src.extent.width, uh / src.extent.height)
            var up = src.transformed(by: CGAffineTransform(scaleX: k, y: k))
            up = up.transformed(by: CGAffineTransform(translationX: -up.extent.minX - (up.extent.width - uw) / 2, y: -up.extent.minY - (up.extent.height - uh) / 2))
                .cropped(to: CGRect(x: 0, y: 0, width: uw, height: uh))
            let vin = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(uh), AVVideoHeightKey: Int(uw),
            ])
            vin.transform = CGAffineTransform(rotationAngle: .pi / 2)
            let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vin, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(uh), kCVPixelBufferHeightKey as String: Int(uw),
            ])
            w.add(vin)
            guard w.startWriting() else { DispatchQueue.main.async { done(nil) }; return }
            w.startSession(atSourceTime: .zero)
            let ctx = SharedCI.context
            for i in 0..<36 {
                while !vin.isReadyForMoreMediaData { usleep(2000) }
                let x = 80 + CGFloat(i) / 35 * (uw - 160)
                let dot = CIFilter(name: "CIRadialGradient", parameters: [
                    "inputCenter": CIVector(x: x, y: uh * 0.78), "inputRadius0": 36, "inputRadius1": 40,
                    "inputColor0": CIColor(red: 1, green: 1, blue: 1, alpha: 1), "inputColor1": CIColor(red: 1, green: 1, blue: 1, alpha: 0),
                ])?.outputImage?.cropped(to: CGRect(x: 0, y: 0, width: uw, height: uh))
                var frame = up
                if let dot { frame = dot.composited(over: frame) }
                // stored on its side: the transform turns it upright again
                let raw = frame.oriented(.left)
                let r = raw.transformed(by: CGAffineTransform(translationX: -raw.extent.minX, y: -raw.extent.minY))
                var pb: CVPixelBuffer?
                if let pool = ad.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) }
                guard let pb else { continue }
                ctx.render(r, to: pb, bounds: CGRect(x: 0, y: 0, width: uh, height: uw), colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
                ad.append(pb, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30))
            }
            vin.markAsFinished()
            w.finishWriting { DispatchQueue.main.async { done(w.status == .completed ? url : nil) } }
        }
    }
}
