import CoreImage
import QuartzCore
import ImageIO
import Metal
import UIKit

/// One Metal device + one Core Image context for the whole app (preview, histogram, recording, thumbnails).
/// Contexts are expensive; making more than one per frame path doubles GPU caches and work.
enum SharedCI {
    static let device: MTLDevice? = MTLCreateSystemDefaultDevice()
    static let context: CIContext = {
        if let d = device { return CIContext(mtlDevice: d, options: [.cacheIntermediates: false, .name: "lahza.shared"]) }
        return CIContext(options: [.cacheIntermediates: false])
    }()
}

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
    /// Thermal state serious or worse: no zebra / peaking, histogram at 1 Hz.
    var lowPower = false
    var demoExposure: Float = 0
    var onHistogram: (([Float]) -> Void)?
    /// Mean frame brightness (0...1, linear light), for the analog light-meter needle.
    var onMeter: ((Float) -> Void)?

    private var filter: CIFilter?
    private var frame = 0
    private var lastMeasure: CFTimeInterval = 0

    init() {
        context = SharedCI.context
        stillContext = SharedCI.context // one Metal-backed context for preview and stills (CIContext is thread-safe)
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
        // The histogram needs a GPU -> CPU read-back, so it runs only when it is shown, at most 4 times a second
        // (1 Hz when the phone is hot). Publishing it re-renders SwiftUI, so this also keeps the UI quiet.
        if histogramOn {
            let now = CACurrentMediaTime()
            if now - lastMeasure >= (lowPower ? 1.0 : 0.25) {
                lastMeasure = now
                measure(looked)
            }
        }
        var out = looked
        if peaking && !lowPower { out = addPeaking(out) }
        if zebra && !lowPower { out = addZebra(out) }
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
        // build 55 (owner: Apple-camera quality): Natural keeps the photo exactly as the camera made it (no decode,
        // no 8-bit re-encode: full resolution, 10-bit HEIF and the HDR gain map stay intact)
        if lookID == "natural" || LookLibrary.shared.makeFilter(for: lookID) == nil { return nil }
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

    /// Build 58 (selfie sideways): a still meant to stand upright that would still display landscape (the
    /// connection reported the rotation but did not apply it) is turned upright and saved with orientation 1.
    /// Returns nil when the still is already right (the usual case: the camera's file is kept untouched).
    static func uprightStill(data: Data, angle: CGFloat, front: Bool = false, context: CIContext) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(src),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any] else { return nil }
        let w = props[kCGImagePropertyPixelWidth as String] as? Int ?? 0
        let h = props[kCGImagePropertyPixelHeight as String] as? Int ?? 0
        let o = props[kCGImagePropertyOrientation as String] as? Int ?? 1
        guard CaptureAngle.isSideways(width: w, height: h, exifOrientation: o, angle: angle, front: front),
              let shown = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return nil }
        var img = shown.oriented(CaptureAngle.uprightTurn(angle: angle, front: front))
        img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
        let cs = shown.colorSpace ?? CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        guard let cg = context.createCGImage(img, from: img.extent, format: .RGBA8, colorSpace: cs) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, type, 1, nil) else { return nil }
        var p = props
        p[kCGImagePropertyOrientation as String] = 1
        p[kCGImagePropertyPixelWidth as String] = cg.width
        p[kCGImagePropertyPixelHeight as String] = cg.height
        if var tiff = p[kCGImagePropertyTIFFDictionary as String] as? [String: Any] {
            tiff[kCGImagePropertyTIFFOrientation as String] = 1
            p[kCGImagePropertyTIFFDictionary as String] = tiff
        }
        p[kCGImageDestinationLossyCompressionQuality as String] = 0.95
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
