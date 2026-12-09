import CoreImage
import ImageIO
import Metal
import UIKit

/// Applies the live look and the viewfinder aids (zebra, focus peaking) and measures the histogram.
/// Runs on the camera data queue. Flags are set from the main thread (plain stores, read per frame).
final class FrameProcessor {
    let context: CIContext
    let stillContext: CIContext

    var lookID: String = "natural" {
        didSet { if lookID != oldValue { filter = LookLibrary.shared.makeFilter(for: lookID) } }
    }
    var zebra = false
    var peaking = false
    var histogramOn = true
    var demoExposure: Float = 0
    var onHistogram: (([Float]) -> Void)?
    /// Mean frame brightness (0...1, display-referred), for the analog light-meter needle.
    var onMeter: ((Float) -> Void)?

    private var filter: CIFilter?
    private var frame = 0

    init() {
        if let dev = MTLCreateSystemDefaultDevice() {
            context = CIContext(mtlDevice: dev, options: [.cacheIntermediates: false])
        } else {
            context = CIContext()
        }
        stillContext = CIContext(options: [.cacheIntermediates: false])
        filter = LookLibrary.shared.makeFilter(for: lookID)
    }

    func applyLook(_ image: CIImage) -> CIImage {
        var img = image
        if demoExposure != 0 {
            img = img.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: demoExposure])
        }
        guard let f = filter else { return img }
        f.setValue(img, forKey: kCIInputImageKey)
        return f.outputImage ?? img
    }

    /// Preview = looked frame + aids. Also feeds the histogram every few frames.
    func preview(from looked: CIImage) -> CIImage {
        frame &+= 1
        if frame % 4 == 0 { measure(looked) }  // also feeds the light meter
        var out = looked
        if peaking { out = addPeaking(out) }
        if zebra { out = addZebra(out) }
        return out
    }

    private func addZebra(_ image: CIImage) -> CIImage {
        let ext = image.extent
        let gray = image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
        let mask = gray.applyingFilter("CIColorThreshold", parameters: ["inputThreshold": 0.94])
        let shift = CGFloat(frame % 24)
        let stripes = CIFilter(name: "CIStripesGenerator", parameters: [
            "inputColor0": CIColor(red: 1, green: 1, blue: 1, alpha: 0.85),
            "inputColor1": CIColor(red: 0, green: 0, blue: 0, alpha: 0.55),
            "inputWidth": 7.0,
            "inputSharpness": 1.0,
        ])?.outputImage?
            .transformed(by: CGAffineTransform(translationX: shift, y: 0).rotated(by: .pi / 4))
            .cropped(to: ext)
        guard let s = stripes else { return image }
        return s.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: image,
            kCIInputMaskImageKey: mask,
        ]).cropped(to: ext)
    }

    private func addPeaking(_ image: CIImage) -> CIImage {
        let ext = image.extent
        let half = CGAffineTransform(scaleX: 0.5, y: 0.5)
        let edges = image
            .transformed(by: half)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
            .applyingFilter("CIEdges", parameters: [kCIInputIntensityKey: 5.0])
            .applyingFilter("CIColorThreshold", parameters: ["inputThreshold": 0.3])
            .transformed(by: half.inverted())
            .cropped(to: ext)
        let color = CIImage(color: CIColor(red: 1.0, green: 0.78, blue: 0.25)).cropped(to: ext)
        return color.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: image,
            kCIInputMaskImageKey: edges,
        ]).cropped(to: ext)
    }

    private func measure(_ image: CIImage) {
        let small = image.transformed(by: CGAffineTransform(scaleX: 0.12, y: 0.12))
        guard let f = CIFilter(name: "CIAreaHistogram", parameters: [
            kCIInputImageKey: small,
            kCIInputExtentKey: CIVector(cgRect: small.extent),
            "inputCount": 64,
            "inputScale": 1.0,
        ]), let out = f.outputImage else { return }
        var bins = [Float](repeating: 0, count: 64 * 4)
        bins.withUnsafeMutableBytes { raw in
            if let base = raw.baseAddress {
                context.render(out, toBitmap: base, rowBytes: 64 * 16,
                               bounds: CGRect(x: 0, y: 0, width: 64, height: 1),
                               format: .RGBAf, colorSpace: nil)
            }
        }
        var lum = [Float](repeating: 0, count: 64)
        var peak: Float = 0.000001
        for i in 0..<64 {
            let v = 0.2126 * bins[i * 4] + 0.7152 * bins[i * 4 + 1] + 0.0722 * bins[i * 4 + 2]
            lum[i] = v
            peak = max(peak, v)
        }
        let norm = lum.map { min(1, sqrt($0 / peak)) }
        onHistogram?(norm)
        var sum: Float = 0, weighted: Float = 0
        for i in 0..<64 { sum += lum[i]; weighted += lum[i] * (Float(i) + 0.5) / 64 }
        if sum > 0, weighted.isFinite { onMeter?(weighted / sum) }
    }

    /// Bakes the look into a captured still, keeping its metadata. Returns nil to keep the original.
    func renderStill(data: Data, lookID: String, heif: Bool) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
              let input = CIImage(data: data) else { return nil }
        let looked = LookLibrary.shared.apply(input, lookID: lookID)
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        guard let cg = stillContext.createCGImage(looked, from: input.extent, format: .RGBA8, colorSpace: cs) else { return nil }
        let out = NSMutableData()
        let type = (heif ? "public.heic" : "public.jpeg") as CFString
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, type, 1, nil) else { return nil }
        var p = props
        p[kCGImageDestinationLossyCompressionQuality as String] = 0.92
        CGImageDestinationAddImage(dest, cg, p as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    static func thumbnail(from data: Data, maxPixel: Int = 360) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}
