import AVFoundation
import SwiftUI
import UIKit

/// Photo fun: Dual shot. The back camera fills the print and the selfie camera sits in a small inset, both taken
/// at the same moment with AVCaptureMultiCamSession. Only offered on phones that support it (the mode is hidden
/// elsewhere). While Dual is on, the main camera session is paused and this session owns the cameras.
final class DualCamera: NSObject, ObservableObject {
    static var supported: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return AVCaptureMultiCamSession.isMultiCamSupported && !LaunchArgs.has("--demo")
        #endif
    }

    @Published private(set) var running = false
    @Published private(set) var failed = false

    let session = AVCaptureMultiCamSession()
    let backLayer = AVCaptureVideoPreviewLayer()
    let frontLayer = AVCaptureVideoPreviewLayer()
    private let backOut = AVCapturePhotoOutput()
    private let frontOut = AVCapturePhotoOutput()
    private let q = DispatchQueue(label: "lahza.dual", qos: .userInitiated)
    private var configured = false
    private var wanted = false
    private var pending: [Int64: DualPhotoDelegate] = [:]

    override init() {
        super.init()
        backLayer.setSessionWithNoConnection(session)
        frontLayer.setSessionWithNoConnection(session)
        backLayer.videoGravity = .resizeAspectFill
        frontLayer.videoGravity = .resizeAspectFill
    }

    func start() {
        wanted = true
        q.async {
            guard self.wanted else { return }
            if !self.configured { self.configured = self.configure() }
            guard self.configured else {
                DispatchQueue.main.async { self.failed = true; self.running = false }
                return
            }
            if !self.session.isRunning { self.session.startRunning() }
            let r = self.session.isRunning
            DispatchQueue.main.async { self.running = r }
        }
    }

    /// `done` runs on main once the multi-cam session has let go of the cameras (the main session starts after).
    func stop(_ done: (() -> Void)? = nil) {
        wanted = false
        q.async {
            if self.session.isRunning { self.session.stopRunning() }
            DispatchQueue.main.async { self.running = false; done?() }
        }
    }

    /// Both cameras at once; `done` gets (back, front) photo data on the main queue (nil when it failed).
    func capture(_ done: @escaping (Data?, Data?) -> Void) {
        q.async {
            guard self.session.isRunning else { DispatchQueue.main.async { done(nil, nil) }; return }
            let group = DispatchGroup()
            var back: Data?, front: Data?
            let lock = NSLock()
            for (out, isBack) in [(self.backOut, true), (self.frontOut, false)] {
                let s = AVCapturePhotoSettings()
                if out.supportedFlashModes.contains(.off) { s.flashMode = .off }
                let d = DualPhotoDelegate()
                group.enter()
                d.done = { data in
                    lock.lock()
                    if isBack { back = data } else { front = data }
                    lock.unlock()
                    group.leave()
                }
                self.pending[s.uniqueID] = d
                out.capturePhoto(with: s, delegate: d)
            }
            group.notify(queue: self.q) {
                self.pending.removeAll()
                let b = back, f = front
                DispatchQueue.main.async { done(b, f) }
            }
        }
    }

    // MARK: setup (multi-cam needs every connection made by hand)

    private func configure() -> Bool {
        guard Self.supported,
              let backDev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let frontDev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) else { return false }
        session.beginConfiguration()
        let ok = connect(backDev, frontDev)
        session.commitConfiguration()
        // too much for the hardware: give up (the mode then says it is not available right now)
        return ok && session.hardwareCost <= 1.0
    }

    private func connect(_ backDev: AVCaptureDevice, _ frontDev: AVCaptureDevice) -> Bool {
        for d in [backDev, frontDev] { Self.pickMultiCamFormat(d) }
        guard let bIn = try? AVCaptureDeviceInput(device: backDev), let fIn = try? AVCaptureDeviceInput(device: frontDev),
              session.canAddInput(bIn), session.canAddInput(fIn) else { return false }
        session.addInputWithNoConnections(bIn)
        session.addInputWithNoConnections(fIn)
        guard session.canAddOutput(backOut), session.canAddOutput(frontOut) else { return false }
        session.addOutputWithNoConnections(backOut)
        session.addOutputWithNoConnections(frontOut)
        guard let bPort = bIn.ports(for: .video, sourceDeviceType: backDev.deviceType, sourceDevicePosition: .back).first,
              let fPort = fIn.ports(for: .video, sourceDeviceType: frontDev.deviceType, sourceDevicePosition: .front).first else { return false }
        let bc = AVCaptureConnection(inputPorts: [bPort], output: backOut)
        let fc = AVCaptureConnection(inputPorts: [fPort], output: frontOut)
        guard session.canAddConnection(bc), session.canAddConnection(fc) else { return false }
        session.addConnection(bc)
        session.addConnection(fc)
        let bp = AVCaptureConnection(inputPort: bPort, videoPreviewLayer: backLayer)
        let fp = AVCaptureConnection(inputPort: fPort, videoPreviewLayer: frontLayer)
        guard session.canAddConnection(bp), session.canAddConnection(fp) else { return false }
        session.addConnection(bp)
        session.addConnection(fp)
        // portrait, and the selfie mirrored like the main camera's selfies
        for c in [bc, fc, bp, fp] where c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
        for c in [fc, fp] where c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = true
        }
        return true
    }

    /// Picks a multi-cam format no bigger than 1920 px wide when the current one can't run in a multi-cam session.
    private static func pickMultiCamFormat(_ d: AVCaptureDevice) {
        guard !d.activeFormat.isMultiCamSupported else { return }
        let ok = d.formats.filter { f in
            let dims = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            return f.isMultiCamSupported && dims.width <= 1920
        }
        guard let best = ok.max(by: { a, b in
            CMVideoFormatDescriptionGetDimensions(a.formatDescription).width < CMVideoFormatDescriptionGetDimensions(b.formatDescription).width
        }) else { return }
        if (try? d.lockForConfiguration()) != nil {
            d.activeFormat = best
            d.unlockForConfiguration()
        }
    }

    /// The print: back photo cropped square, the selfie in a rounded inset at the top right with a white border.
    static func compose(back: Data, front: Data?) -> Data? {
        guard let b = ImageTools.downsample(back, maxPixel: 3000) else { return nil }
        let side = min(b.size.width, b.size.height)
        let size = CGSize(width: side, height: side)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        let img = UIGraphicsImageRenderer(size: size, format: fmt).image { r in
            let c = r.cgContext
            b.draw(in: PrintExport.aspectFill(b.size, into: CGRect(origin: .zero, size: size)))
            guard let fd = front, let f = ImageTools.downsample(fd, maxPixel: 1200) else { return }
            let w = side * 0.3, h = w * 4 / 3
            let m = side * 0.045
            let box = CGRect(x: side - m - w, y: m, width: w, height: h)
            let radius = w * 0.1
            c.saveGState()
            c.setShadow(offset: CGSize(width: 0, height: side * 0.006), blur: side * 0.02, color: UIColor.black.withAlphaComponent(0.4).cgColor)
            UIColor.white.setFill()
            UIBezierPath(roundedRect: box.insetBy(dx: -side * 0.008, dy: -side * 0.008), cornerRadius: radius * 1.1).fill()
            c.restoreGState()
            c.saveGState()
            UIBezierPath(roundedRect: box, cornerRadius: radius).addClip()
            f.draw(in: PrintExport.aspectFill(f.size, into: box))
            c.restoreGState()
        }
        return img.jpegData(compressionQuality: 0.92)
    }
}

private final class DualPhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    var done: ((Data?) -> Void)?
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        done?(error == nil ? photo.fileDataRepresentation() : nil)
        done = nil
    }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        // a capture that ended without a photo still finishes the pair
        done?(nil)
        done = nil
    }
}

/// The live Dual preview on the glass: back camera full, selfie in the corner (matches the print).
struct DualPreview: UIViewRepresentable {
    let dual: DualCamera

    func makeUIView(context: Context) -> DualPreviewView {
        let v = DualPreviewView()
        v.backgroundColor = .black
        v.layer.addSublayer(dual.backLayer)
        v.layer.addSublayer(dual.frontLayer)
        v.dual = dual
        return v
    }

    func updateUIView(_ uiView: DualPreviewView, context: Context) { uiView.setNeedsLayout() }
}

final class DualPreviewView: UIView {
    weak var dual: DualCamera?
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let d = dual else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        d.backLayer.frame = bounds
        let side = min(bounds.width, bounds.height)
        let w = side * 0.3, h = w * 4 / 3, m = side * 0.06
        // the square print is the middle of the tall glass: keep the inset inside that square
        let sq = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        d.frontLayer.frame = CGRect(x: sq.maxX - m - w, y: sq.minY + m, width: w, height: h)
        d.frontLayer.cornerRadius = w * 0.1
        d.frontLayer.masksToBounds = true
        d.frontLayer.borderColor = UIColor.white.cgColor
        d.frontLayer.borderWidth = 2
        CATransaction.commit()
    }
}
