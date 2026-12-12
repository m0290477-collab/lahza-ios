import AVFoundation
import CoreImage
import SwiftUI
import UIKit

// Build 55 (owner-approved, 2026-12-11): the live viewfinder is Apple's own AVCaptureVideoPreviewLayer (the
// hardware path, coolest and cheapest). Over it Lahza draws a light approximation of the selected look (a soft-light
// tint and, for black-and-white looks, a saturation layer), composited by the system at screen resolution with no
// per-frame work in the app. The full film look is still baked into every captured photo and video, unchanged.
// The framing is the same as before: aspect-fill into the same 3:4 (photo) / 9:16 (video) window, so the
// viewfinder crop matches the print.

/// A cheap stand-in for a look: measured once per look by running its LUT on a few colour patches.
struct LookOverlayTint: Equatable {
    /// The look's mid grey: drawn with .softLight (a neutral grey leaves the picture unchanged).
    let mid: Color
    /// 0 = keep colour, 1 = black and white.
    let desaturate: Double
    /// Extra contrast as an overlay strength (0 = none).
    let contrast: Double

    static let none = LookOverlayTint(mid: Color(white: 0.5), desaturate: 0, contrast: 0)

    private static var cache: [String: LookOverlayTint] = [:]
    private static let lock = NSLock()

    /// Build 62: the measured tint if it is ready (never loads a LUT).
    static func cachedValue(_ lookID: String) -> LookOverlayTint? {
        if lookID == "natural" { return LookOverlayTint.none }
        lock.lock(); defer { lock.unlock() }
        return cache[lookID]
    }

    static func of(_ lookID: String) -> LookOverlayTint {
        lock.lock(); if let t = cache[lookID] { lock.unlock(); return t }; lock.unlock()
        let t = measure(lookID)
        lock.lock(); cache[lookID] = t; lock.unlock()
        return t
    }

    private static func measure(_ id: String) -> LookOverlayTint {
        guard id != "natural", LookLibrary.shared.makeFilter(for: id) != nil else { return .none }
        // patches: dark grey, mid grey, light grey, a saturated red, a saturated blue
        let patches: [(CGFloat, CGFloat, CGFloat)] = [(0.25, 0.25, 0.25), (0.5, 0.5, 0.5), (0.75, 0.75, 0.75), (0.8, 0.25, 0.2), (0.2, 0.35, 0.8)]
        var img = CIImage.empty()
        for (i, p) in patches.enumerated() {
            let c = CIImage(color: CIColor(red: p.0, green: p.1, blue: p.2, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!)
                .cropped(to: CGRect(x: i, y: 0, width: 1, height: 1))
            img = c.composited(over: img)
        }
        let out = LookLibrary.shared.apply(img, lookID: id)
        var px = [UInt8](repeating: 0, count: 4 * patches.count)
        SharedCI.context.render(out, toBitmap: &px, rowBytes: 4 * patches.count, bounds: CGRect(x: 0, y: 0, width: patches.count, height: 1),
                                format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        func rgb(_ i: Int) -> (Double, Double, Double) { (Double(px[4 * i]) / 255, Double(px[4 * i + 1]) / 255, Double(px[4 * i + 2]) / 255) }
        func luma(_ c: (Double, Double, Double)) -> Double { 0.2126 * c.0 + 0.7152 * c.1 + 0.0722 * c.2 }
        func chroma(_ c: (Double, Double, Double)) -> Double { max(c.0, c.1, c.2) - min(c.0, c.1, c.2) }
        let m = rgb(1)
        let inChroma = (0.6 + 0.6) / 2
        let outChroma = (chroma(rgb(3)) + chroma(rgb(4))) / 2
        let sat = min(1, outChroma / inChroma)
        let slope = (luma(rgb(2)) - luma(rgb(0))) / 0.5
        return LookOverlayTint(mid: Color(.sRGB, red: m.0, green: m.1, blue: m.2, opacity: 1),
                        desaturate: sat < 0.35 ? min(1, (0.35 - sat) / 0.35 + 0.5) : 0,
                        contrast: max(0, min(0.35, (slope - 1) * 0.8)))
    }
}

/// The look approximation drawn over the native preview (no per-frame work in the app).
/// Build 55 fix: the layers blend straight onto the preview beneath. (They were wrapped in .compositingGroup(), which
/// blended them only with each other, so the group was drawn as an opaque grey/tinted sheet over the picture.)
/// Natural draws nothing.
struct LookTintOverlay: View {
    let tint: LookOverlayTint
    var body: some View {
        if tint != .none {
            ZStack {
                if tint.desaturate > 0 {
                    Color(white: 0.5).opacity(tint.desaturate).blendMode(.saturation)
                }
                tint.mid.blendMode(.softLight)
                if tint.contrast > 0 {
                    Color(white: 0.5).opacity(tint.contrast).blendMode(.overlay)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Build 62 (fast launch): the look's tint is measured off the main thread (it loads the look's LUT), so the
/// first camera frame never waits for it; a look already measured shows at once.
struct AsyncLookTint: View {
    let lookID: String
    @State private var tint: LookOverlayTint
    init(lookID: String) {
        self.lookID = lookID
        _tint = State(initialValue: LookOverlayTint.cachedValue(lookID) ?? LookOverlayTint.none)
    }
    var body: some View {
        LookTintOverlay(tint: tint)
            .task(id: lookID) {
                if let c = LookOverlayTint.cachedValue(lookID) { tint = c; return }
                let id = lookID
                let t = await Task.detached(priority: .utility) { LookOverlayTint.of(id) }.value
                if !Task.isCancelled { tint = t }
            }
    }
}

/// Hosts the session's AVCaptureVideoPreviewLayer.
final class NativePreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    weak var engine: CameraEngine?

    /// Build 61 (VISTAMP's camera system): the layer's connection carries the camera's own portrait angle
    /// (selfie 0, back 90; VISTAMP's device-verified table) and is mirrored for the selfie camera only. The
    /// engine writes it inside each camera configuration; here it is re-asserted when the layer attaches, when
    /// its connection is replaced (a camera switch) and whenever the connection's angle drifts (KVO, as VISTAMP
    /// build 168). `force` is kept for the callers; writes are guarded no-ops when already right.
    func applyRotation(force: Bool = false) {
        guard let e = engine else { return }
        if layerObs == nil {
            layerObs = previewLayer.observe(\.connection, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.applyRotation() }
            }
        }
        // build 63: the connection is read and turned on the engine's preview queue, never on main (a connection
        // call waits while the session starts, stops or reconfigures: the main thread froze behind it)
        e.turnLayer(previewLayer) { [weak self] c in self?.watch(c) }
    }

    /// Any thread: guarded writes of a preview connection's angle + mirroring.
    static func turn(_ c: AVCaptureConnection?, angle: CGFloat, mirrored: Bool) {
        guard let c else { return }
        if c.isVideoMirroringSupported {
            if c.automaticallyAdjustsVideoMirroring { c.automaticallyAdjustsVideoMirroring = false }
            if c.isVideoMirrored != mirrored { c.isVideoMirrored = mirrored }
        }
        if c.isVideoRotationAngleSupported(angle), c.videoRotationAngle != angle { c.videoRotationAngle = angle }
    }

    private var layerObs: NSKeyValueObservation?
    private var angleObs: NSKeyValueObservation?
    private weak var watched: AVCaptureConnection?

    /// Main: follow the layer's connection's angle (the connection itself is replaced on a camera switch).
    private func watch(_ c: AVCaptureConnection?) {
        guard let c, c !== watched else { return }
        watched = c
        angleObs = c.observe(\.videoRotationAngle, options: [.new]) { [weak self] _, _ in
            // build 63: re-assert on the preview queue (it reads the connection), coalesced per layer
            DispatchQueue.main.async {
                guard let self, let e = self.engine else { return }
                e.turnLayer(self.previewLayer)
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        applyRotation()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        engine?.nativeLayerMoved(self)
    }
}

struct NativePreview: UIViewRepresentable {
    let engine: CameraEngine

    func makeUIView(context: Context) -> NativePreviewUIView {
        let v = NativePreviewUIView()
        v.engine = engine
        v.backgroundColor = .clear
        v.previewLayer.videoGravity = .resizeAspectFill
        v.previewLayer.session = engine.session
        v.isUserInteractionEnabled = false
        engine.nativeLayerMoved(v)
        return v
    }

    func updateUIView(_ uiView: NativePreviewUIView, context: Context) { uiView.applyRotation() }

    static func dismantleUIView(_ uiView: NativePreviewUIView, coordinator: ()) {
        uiView.previewLayer.session = nil
        uiView.engine?.nativeLayerMoved(uiView)
    }
}
