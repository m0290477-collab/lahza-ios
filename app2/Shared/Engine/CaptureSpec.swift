import AVFoundation
import CoreGraphics

// Build 62 (owner, build 61 on his iPhone 17 Pro Max, screen recording 19:39 PST: "video has zoom, selfie has
// zoom, and the same black for seconds"). The ZERO-ZOOM contract of the camera, in one place, as pure values the
// UI test target compiles and locks (the simulator has no camera, so the rules are tested, not the hardware).
//
// Why video and the selfie were zoomed (builds 55-61):
//  - VIDEO used the 16:9 session preset (hd1920x1080 / 4K). A 16:9 format cuts the 4:3 sensor; held upright the
//    picture loses a quarter of its WIDTH, so the square print / viewfinder looked 1.33x zoomed.
//  - On top of that build 55 switched the video connection to .cinematicExtended stabilization (the steadiest
//    mode), which crops a further ~20-35 % margin for stabilization and adds ~1 s of latency before the first
//    frame (part of the long cover / black on switches in video mode).
//  - The selfie camera got the same 16:9 preset + cinematic stabilization in video, so it zoomed even more.
// Now both modes and both cameras run the SAME full-field 4:3 format (the widest field of view the camera has,
// like Apple's Camera at 1x and VISTAMP), session preset .inputPriority (the format is ours, no preset crop),
// stabilization OFF (no crop margin, no latency) and zoom factor exactly 1 for the "1" lens.
enum CaptureSpec {
    /// Every mode, every camera: the session never picks a cropped preset format.
    static let preset: AVCaptureSession.Preset = .inputPriority
    /// RAW stills need the photo preset (ProRAW formats); it is a full-field 4:3 format too.
    static let rawPreset: AVCaptureSession.Preset = .photo
    static func preset(video: Bool, raw: Bool) -> AVCaptureSession.Preset { (!video && raw) ? rawPreset : preset }

    /// No stabilization crop, in photo AND video (cinematic / cinematicExtended crop the field and add latency).
    static let stabilization: AVCaptureVideoStabilizationMode = .off

    /// The "1" lens: the plain wide camera at zoom factor 1 (= Apple Camera 1x). The selfie: the front wide
    /// camera at zoom 1 (full sensor framing).
    static let backOneX: AVCaptureDevice.DeviceType = .builtInWideAngleCamera
    static let front: AVCaptureDevice.DeviceType = .builtInWideAngleCamera
    static let oneXZoom: CGFloat = 1
    /// Center Stage (auto-framing crop on the selfie camera) stays off: the selfie is the full sensor framing.
    static let centerStage = false

    /// The zoom factor written to the device for a lens choice (never below 1, never a stale factor).
    static func zoom(lensZoom: CGFloat, macro: Bool, maxZoom: CGFloat) -> CGFloat {
        let want = macro ? 2 : lensZoom
        guard want.isFinite, maxZoom.isFinite else { return 1 }
        return max(1, min(want, max(1, maxZoom)))
    }

    /// Frames of the new camera dropped after a switch (0: the first frame is shown; the connection already has
    /// its angle + mirroring inside the configuration).
    static let skipFramesAfterSwitch = 0
    /// The cover over a switch never stays longer than this (then the live layer shows, the watchdog guards it).
    static let maxCoverSeconds: Double = 0.9
    /// The native layer shows the new camera a moment after the first data frame.
    static let nativeLag: Double = 0.05

    /// What the format chooser needs to know about a device format (built from AVCaptureDevice.Format on the
    /// phone, synthetic in tests).
    struct FormatInfo: Equatable {
        var width: Int
        var height: Int
        /// AVCaptureDevice.Format.videoFieldOfView (horizontal degrees of the format's native picture).
        var fov: Float
        var maxFps: Double
        /// Largest supported photo (pixels).
        var photoPixels: Int
        /// 420YpCbCr8BiPlanarFullRange.
        var fullRange: Bool
        var binned: Bool = false
    }

    static func isFourByThree(_ f: FormatInfo) -> Bool {
        let w = max(f.width, f.height), h = min(f.width, f.height)
        return h > 0 && abs(Double(w) / Double(h) - 4.0 / 3.0) < 0.02
    }

    /// The full-field format: among 4:3 formats running >= 30 fps whose field of view is the camera's widest
    /// (within 0.5 degrees; a narrower 4:3 format is a sensor crop = zoom), the largest still photo, then a light
    /// stream (short side 1080-1512, closest to 1440; with `large` the biggest short side up to 3024), then full
    /// range YUV, then unbinned. VIDEO ranks the light stream before the photo size (the clip is encoded from it).
    /// Every candidate has the same widest field, so photo and video frame alike. Returns the index into `formats`.
    static func pickFullField(_ formats: [FormatInfo], video: Bool = false, large: Bool = false) -> Int? {
        let candidates = formats.indices.filter { i in
            let f = formats[i]
            return isFourByThree(f) && f.maxFps >= 29.9 && f.fov > 0
        }
        guard let widest = candidates.map({ formats[$0].fov }).max() else { return nil }
        let full = candidates.filter { formats[$0].fov >= widest - 0.5 }
        func light(_ f: FormatInfo) -> Int {
            let s = min(f.width, f.height)
            if large { return s <= 3024 ? s : -s }
            if s >= 1080 && s <= 1512 { return 10_000 - abs(s - 1440) }
            return s < 1080 ? s - 10_000 : -s
        }
        return full.max { a, b in
            let fa = formats[a], fb = formats[b]
            if video, light(fa) != light(fb) { return light(fa) < light(fb) }
            if fa.photoPixels != fb.photoPixels { return fa.photoPixels < fb.photoPixels }
            if light(fa) != light(fb) { return light(fa) < light(fb) }
            if fa.fullRange != fb.fullRange { return !fa.fullRange }
            if fa.binned != fb.binned { return fa.binned }
            return a > b // stable: the earlier format wins a tie
        }
    }

    /// One lens button: which physical camera and which zoom factor (the "1" button is the wide camera at 1).
    struct LensPlan: Equatable {
        let id: String
        let label: String
        let deviceType: AVCaptureDevice.DeviceType
        let position: AVCaptureDevice.Position
        let zoom: CGFloat
    }

    /// The lens buttons for what the phone has. Pure, so the zero-zoom contract of "1" and the selfie is tested.
    static func lensPlan(ultraWide: Bool, wide: Bool, teleFactor: CGFloat?, tele: Bool, front: Bool) -> [LensPlan] {
        var out: [LensPlan] = []
        if ultraWide { out.append(LensPlan(id: "uw", label: "0.5", deviceType: .builtInUltraWideCamera, position: .back, zoom: 1)) }
        if wide {
            out.append(LensPlan(id: "w", label: "1", deviceType: backOneX, position: .back, zoom: oneXZoom))
            if teleFactor == nil || (teleFactor ?? 0) > 2.5 {
                out.append(LensPlan(id: "w2", label: "2", deviceType: backOneX, position: .back, zoom: 2))
            }
        }
        if tele, let f = teleFactor {
            let label = f == f.rounded() ? String(Int(f)) : String(format: "%.1f", Double(f))
            out.append(LensPlan(id: "tele", label: label, deviceType: .builtInTelephotoCamera, position: .back, zoom: 1))
        }
        if front { out.append(LensPlan(id: "front", label: "F", deviceType: Self.front, position: .front, zoom: oneXZoom)) }
        return out
    }
}
