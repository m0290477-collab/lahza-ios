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
    weak var view: MTKView?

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
                self.view?.draw()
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
        renderer.view = v
        return v
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        renderer.view = uiView
    }
}
