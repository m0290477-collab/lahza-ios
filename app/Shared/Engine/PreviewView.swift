import CoreImage
import MetalKit
import SwiftUI

/// Draws the newest processed frame into an MTKView (aspect fill), on demand.
final class PreviewRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice?
    private let queue: MTLCommandQueue?
    private let context: CIContext
    private let lock = NSLock()
    private var latest: CIImage?
    private var pending = false
    private let inFlight = DispatchSemaphore(value: 2)
    private var longSide: CGFloat = 1200
    /// Main thread. Owner (2026-12-11, after Customize -> Done): the viewfinder went black for good. There was one
    /// weak `view`; when the camera body was rebuilt (a body change in Customize, real <-> drawn body, an animated
    /// theme change) SwiftUI made the new Metal view and then updated the outgoing one, which took `view` back; when
    /// it went away `view` was nil and no frame was drawn again. Every live surface is tracked and frames go to the
    /// newest one that is on screen.
    private var surfaces: [WeakView] = []
    private struct WeakView { weak var v: MTKView? }
    weak var view: MTKView?

    /// Main: a surface was made or updated.
    func attach(_ v: MTKView) {
        surfaces.removeAll { $0.v == nil || $0.v === v }
        surfaces.append(WeakView(v: v))
        if view == nil || view?.window == nil || view === v { view = v }
    }

    /// Main: a surface is going away.
    func detach(_ v: MTKView) {
        surfaces.removeAll { $0.v == nil || $0.v === v }
        if view === v { view = nil }
        _ = target()
    }

    /// Main: the surface frames are drawn into (the current one while on screen, else the newest on screen).
    @discardableResult
    func target() -> MTKView? {
        if let v = view, v.window != nil { return v }
        if let alt = surfaces.last(where: { $0.v?.window != nil })?.v { view = alt; return alt }
        return view ?? surfaces.last(where: { $0.v != nil })?.v
    }

    /// Main, UI tests: live surfaces.
    var surfaceCount: Int { surfaces.filter { $0.v != nil }.count }

    override init() {
        device = SharedCI.device
        queue = device?.makeCommandQueue()
        context = SharedCI.context
        super.init()
    }

    /// Long side of the drawable in pixels: frames are scaled to this before the look is applied
    /// (the camera delivers far more pixels than the small viewfinder shows).
    var targetLongSide: CGFloat {
        lock.lock(); defer { lock.unlock() }
        return longSide
    }

    private var frozen = false

    /// Frozen: new frames are ignored and the last one stays on the glass (camera switches, restarts).
    func setFrozen(_ f: Bool) {
        lock.lock(); frozen = f; lock.unlock()
    }

    /// Frames that reached the glass (not dropped while frozen).
    private(set) var shown = 0

    /// Newest frame (any thread). False when the viewfinder is frozen and the frame was dropped.
    @discardableResult
    func push(_ image: CIImage) -> Bool {
        lock.lock()
        if frozen { lock.unlock(); return false }
        shown &+= 1
        latest = image
        let schedule = !pending
        pending = true
        lock.unlock()
        if schedule {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.lock.lock(); self.pending = false; self.lock.unlock()
                self.target()?.draw()
            }
        }
        return true
    }

    func snapshot() -> CIImage? {
        lock.lock(); defer { lock.unlock() }
        return latest
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        let l = max(size.width, size.height)
        guard l.isFinite, l > 64 else { return }
        lock.lock(); longSide = l; lock.unlock()
    }

    func draw(in view: MTKView) {
        guard let image = snapshot() else { return }
        let size = view.drawableSize
        guard size.width > 0, size.height > 0, image.extent.width > 0, image.extent.height > 0,
              image.extent.width.isFinite, image.extent.height.isFinite else { return }
        guard inFlight.wait(timeout: .now()) == .success else { return }
        guard let drawable = view.currentDrawable, let cb = queue?.makeCommandBuffer() else {
            inFlight.signal()
            return
        }
        let sem = inFlight
        cb.addCompletedHandler { _ in sem.signal() }
        let scale = max(size.width / image.extent.width, size.height / image.extent.height)
        var img = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        img = img.transformed(by: CGAffineTransform(
            translationX: (size.width - img.extent.width) / 2 - img.extent.origin.x,
            y: (size.height - img.extent.height) / 2 - img.extent.origin.y))
        let dest = CIRenderDestination(width: Int(size.width), height: Int(size.height),
                                       pixelFormat: view.colorPixelFormat, commandBuffer: cb,
                                       mtlTextureProvider: { drawable.texture })
        _ = try? context.startTask(toClear: dest)
        _ = try? context.startTask(toRender: img, to: dest)
        cb.present(drawable)
        cb.commit()
    }
}

struct PreviewSurface: UIViewRepresentable {
    let renderer: PreviewRenderer

    func makeUIView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: renderer.device)
        v.framebufferOnly = false
        v.colorPixelFormat = .bgra8Unorm
        v.isPaused = true
        v.enableSetNeedsDisplay = false
        v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        v.backgroundColor = .black
        v.delegate = renderer
        v.isUserInteractionEnabled = false
        // the viewfinder is small: 2x pixels is plenty and saves a third of the GPU fill on 3x phones
        v.contentScaleFactor = min(UIScreen.main.scale, 2)
        v.autoResizeDrawable = true
        renderer.attach(v)
        return v
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        renderer.attach(uiView)
    }

    static func dismantleUIView(_ uiView: MTKView, coordinator: ()) {
        (uiView.delegate as? PreviewRenderer)?.detach(uiView)
    }
}
