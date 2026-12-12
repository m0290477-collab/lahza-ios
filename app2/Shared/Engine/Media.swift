import AVFoundation
import VideoToolbox
import CoreImage
import Photos
import QuartzCore
import UIKit

struct CapturedMedia {
    enum Kind { case photo, video }
    let kind: Kind
    let data: Data?
    let fileURL: URL?
    let rawURL: URL?
    let fileExtension: String
    let lookID: String
    let thumbnail: UIImage?
}

/// Saves into the user's library with add-only access (no reading of their photos).
enum PhotoSaver {
    static func save(_ media: CapturedMedia, completion: @escaping (String?) -> Void) {
        // UI tests count every add (one per shot); demo / simulator runs never touch the library
        if LaunchArgs.uiTesting { FeelProbe.shared.notePhotoAdd() }
        if LaunchArgs.demo { completion(nil); return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else { completion(nil); return }
            var placeholder: String?
            PHPhotoLibrary.shared().performChanges({
                let req = PHAssetCreationRequest.forAsset()
                switch media.kind {
                case .photo:
                    if let d = media.data {
                        req.addResource(with: .photo, data: d, options: nil)
                    }
                    if let raw = media.rawURL {
                        let o = PHAssetResourceCreationOptions()
                        o.shouldMoveFile = false
                        req.addResource(with: .alternatePhoto, fileURL: raw, options: o)
                    }
                case .video:
                    if let u = media.fileURL {
                        let o = PHAssetResourceCreationOptions()
                        o.shouldMoveFile = false
                        req.addResource(with: .video, fileURL: u, options: o)
                    }
                }
                placeholder = req.placeholderForCreatedAsset?.localIdentifier
            }, completionHandler: { ok, _ in
                if ok, let placeholder { LahzaAlbum.add(placeholder) }
                completion(ok ? placeholder : nil)
            })
        }
    }
}

extension PhotoSaver {
    /// A decorated print takes the place of its shot in Photos: the shot's asset gets the decorated picture as an
    /// edit (revertible in Photos), so each shot stays exactly one photo in the library. Editing needs library
    /// access; when it is not given, or the asset is gone, the decorated picture is added once instead.
    static func saveDecorated(_ media: CapturedMedia, replacing assetID: String?, completion: @escaping (String?) -> Void) {
        if LaunchArgs.uiTesting { FeelProbe.shared.notePhotoAdd() }
        if LaunchArgs.demo { completion(nil); return }
        guard let assetID, let data = media.data else { addOnly(media, completion); return }
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
            guard status == .authorized || status == .limited,
                  let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject,
                  asset.canPerform(.content) else { addOnly(media, completion); return }
            let opts = PHContentEditingInputRequestOptions()
            opts.isNetworkAccessAllowed = true
            asset.requestContentEditingInput(with: opts) { input, _ in
                guard let input else { addOnly(media, completion); return }
                let out = PHContentEditingOutput(contentEditingInput: input)
                out.adjustmentData = PHAdjustmentData(formatIdentifier: "com.irqus.lahza.decorate", formatVersion: "1",
                                                      data: Data("stickers".utf8))
                guard let img = UIImage(data: data), let jpg = img.jpegData(compressionQuality: 0.92),
                      (try? jpg.write(to: out.renderedContentURL)) != nil else { addOnly(media, completion); return }
                PHPhotoLibrary.shared().performChanges({
                    PHAssetChangeRequest(for: asset).contentEditingOutput = out
                }, completionHandler: { ok, _ in
                    if ok { completion(assetID) } else { addOnly(media, completion) }
                })
            }
        }
    }

    private static func addOnly(_ media: CapturedMedia, _ completion: @escaping (String?) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited, let d = media.data else { completion(nil); return }
            var placeholder: String?
            PHPhotoLibrary.shared().performChanges({
                let req = PHAssetCreationRequest.forAsset()
                req.addResource(with: .photo, data: d, options: nil)
                placeholder = req.placeholderForCreatedAsset?.localIdentifier
            }, completionHandler: { ok, _ in
                if ok, let placeholder { LahzaAlbum.add(placeholder) }
                completion(ok ? placeholder : nil)
            })
        }
    }
}

/// Writes looked video frames (the same look as the viewfinder) plus microphone audio.
final class Recorder {
    let url: URL
    private let context: CIContext
    private let transform: CGAffineTransform
    private let audioSettings: [String: Any]?
    private var writer: AVAssetWriter?
    private var videoIn: AVAssetWriterInput?
    private var audioIn: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var started = false
    private var finished = false
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)

    init(context: CIContext, transform: CGAffineTransform, audioSettings: [String: Any]?) {
        self.context = context
        self.transform = transform
        self.audioSettings = audioSettings
        url = FileManager.default.temporaryDirectory.appendingPathComponent("lahza-\(UUID().uuidString).mov")
    }

    private func setup(width: Int, height: Int) {
        guard let w = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return }
        let codec: AVVideoCodecType = .hevc
        let settings: [String: Any] = [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: max(4_000_000, width * height * 6),
                                              AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main_AutoLevel as String,
                                              AVVideoExpectedSourceFrameRateKey: 30],
            // frames are rendered in sRGB (Rec. 709 primaries): tag the file so Photos and players show the
            // same colours as the viewfinder (untagged clips can look washed out or too contrasty on some players)
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        ]
        let vin = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        vin.expectsMediaDataInRealTime = true
        vin.transform = transform
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ]
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vin, sourcePixelBufferAttributes: attrs)
        if w.canAdd(vin) { w.add(vin) }
        if let a = audioSettings {
            let ain = AVAssetWriterInput(mediaType: .audio, outputSettings: a)
            ain.expectsMediaDataInRealTime = true
            if w.canAdd(ain) { w.add(ain); audioIn = ain }
        }
        writer = w
        videoIn = vin
        adaptor = ad
    }

    // build 54 (owner): a recorded clip has the print's shape. The print window (and so every photo print) is square,
    // so every frame is cropped to its centred square here, in the writer, before it is drawn (the capture session is
    // untouched). A square also means a third fewer pixels to draw and encode.
    /// Why a recording stopped by itself (shown to the user; the clip so far is kept).
    enum StopReason: String { case lowDisk, writerFailed }
    /// Set once the recorder stops taking frames by itself; read by the engine's owner to end the recording.
    private(set) var stopReason: StopReason?
    /// Posted on the main queue after a recording ended by itself (userInfo "reason": StopReason raw value).
    static let autoStopped = Notification.Name("lahza.recording.autoStopped")
    /// Called once (on the data queue) when the recorder stops by itself.
    var onAutoStop: ((StopReason, Bool) -> Void)?
    private var lastSpaceCheck: CFTimeInterval = 0
    private var frameIndex = 0
    /// Below this much free storage a recording does not start, and a running one ends cleanly.
    static let minFreeBytes: Int64 = 300 * 1_048_576

    /// Free storage for new files (what the system would make room for, "important" usage).
    static func freeBytes() -> Int64 {
        let url = FileManager.default.temporaryDirectory
        if let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage, v > 0 {
            return v
        }
        if let a = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()), let n = a[.systemFreeSize] as? NSNumber {
            return n.int64Value
        }
        return Int64.max
    }

    /// The centred square of a frame, origin at zero.
    static func squareCrop(_ image: CIImage) -> CIImage {
        let e = image.extent
        let side = (min(e.width, e.height) / 2).rounded(.down) * 2
        let r = CGRect(x: e.midX - side / 2, y: e.midY - side / 2, width: side, height: side).integral
        let c = image.cropped(to: r)
        return c.transformed(by: CGAffineTransform(translationX: -c.extent.minX, y: -c.extent.minY))
    }

    private func autoStop(_ r: StopReason) {
        guard stopReason == nil else { return }
        stopReason = r
        onAutoStop?(r, started)
    }

    func appendVideo(_ full: CIImage, time: CMTime) {
        guard !finished, stopReason == nil else { return }
        let image = Self.squareCrop(full)
        frameIndex &+= 1
        // storage: checked before the first frame and every 2 s (a long clip grows ~10 MB a second)
        let now = CACurrentMediaTime()
        if writer == nil || now - lastSpaceCheck > 2 {
            lastSpaceCheck = now
            if Self.freeBytes() < Self.minFreeBytes { autoStop(.lowDisk); return }
        }
        // very hot: half the frames (15 fps) rather than cooking the phone; the clip keeps going
        if ProcessInfo.processInfo.thermalState == .critical, frameIndex % 2 == 1, writer != nil { return }
        if writer == nil {
            let ew = image.extent.width, eh = image.extent.height
            guard ew.isFinite, eh.isFinite, ew >= 16, eh >= 16 else { return }
            setup(width: Int(ew) / 2 * 2, height: Int(eh) / 2 * 2)
        }
        if let w = writer, started, w.status == .failed { autoStop(.writerFailed); return }
        guard let w = writer, let vin = videoIn, let ad = adaptor, w.inputs.contains(vin) else { return }
        if !started {
            guard w.startWriting() else { return }
            w.startSession(atSourceTime: time)
            started = true
        }
        // Appending to a writer that is no longer .writing raises an Objective-C exception (a crash).
        guard w.status == .writing, vin.isReadyForMoreMediaData, let pool = ad.pixelBufferPool else { return }
        var pb: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
        guard let buf = pb else { return }
        let img = image.transformed(by: CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y))
        context.render(img, to: buf, bounds: CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(buf), height: CVPixelBufferGetHeight(buf)), colorSpace: colorSpace)
        ad.append(buf, withPresentationTime: time)
    }

    func appendAudio(_ sample: CMSampleBuffer) {
        guard started, !finished, let w = writer, w.status == .writing,
              let a = audioIn, a.isReadyForMoreMediaData else { return }
        a.append(sample)
    }

    func finish(_ done: @escaping (URL?) -> Void) {
        finished = true
        guard let w = writer, started, w.status == .writing else { done(nil); return }
        videoIn?.markAsFinished()
        audioIn?.markAsFinished()
        let out = url
        // build 54: a long clip can still be closing when the app goes to the background: finish it anyway
        // (performExpiringActivity: this file is shared with the Lock Screen extension, which has no UIApplication)
        let hold = DispatchSemaphore(value: 0)
        ProcessInfo.processInfo.performExpiringActivity(withReason: "lahza.recording.finish") { expired in
            if !expired { _ = hold.wait(timeout: .now() + 25) }
        }
        w.finishWriting {
            done(w.status == .completed ? out : nil)
            hold.signal()
        }
    }

    static func thumbnail(for url: URL) -> UIImage? {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 360, height: 360)
        guard let cg = try? gen.copyCGImage(at: .zero, actualTime: nil) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Simulator / --demo frames: a slow drift over a bundled original scene, so every control works without a camera.
final class DemoSource {
    private let base: CIImage
    private var timer: DispatchSourceTimer?
    private var t: Double = 0
    var portraitVideo = false

    init?() {
        guard let url = Bundle.main.url(forResource: "demo_scene", withExtension: "jpg"),
              let img = CIImage(contentsOf: url) else { return nil }
        base = img
    }

    func start(on queue: DispatchQueue, handler: @escaping (CIImage, CMTime) -> Void) {
        let tm = DispatchSource.makeTimerSource(queue: queue)
        tm.schedule(deadline: .now(), repeating: 1.0 / 30.0)
        tm.setEventHandler { [weak self] in
            guard let self else { return }
            self.t += 1.0 / 30.0
            handler(self.frame(), CMTime(seconds: self.t, preferredTimescale: 600))
        }
        tm.resume()
        timer = tm
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    func frame() -> CIImage {
        let ext = base.extent
        let aspect: CGFloat = portraitVideo ? 9.0 / 16.0 : 3.0 / 4.0
        var cw = ext.width / 1.08
        var ch = cw / aspect
        if ch > ext.height / 1.02 { ch = ext.height / 1.02; cw = ch * aspect }
        let dx = (ext.width - cw) / 2 + CGFloat(sin(t * 0.35)) * (ext.width - cw) * 0.45
        let dy = (ext.height - ch) / 2 + CGFloat(cos(t * 0.27)) * (ext.height - ch) * 0.35
        let crop = CGRect(x: ext.minX + dx, y: ext.minY + dy, width: cw, height: ch)
        let targetW: CGFloat = portraitVideo ? 1080 : 1080
        let s = targetW / cw
        return base.cropped(to: crop)
            .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
            .transformed(by: CGAffineTransform(scaleX: s, y: s))
    }

    /// Full-size JPEG of the scene (used as a capture in demo mode).
    func stillJPEG(context: CIContext) -> Data? {
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return context.jpegRepresentation(of: base, colorSpace: cs, options: [:])
    }
}
