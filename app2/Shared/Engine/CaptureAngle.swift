import CoreGraphics
import ImageIO
import UIKit

// Owner (2026-12-11, build 57): selfie held upright came out sideways, in the live viewfinder and in the saved
// photo. The capture angle came only from AVCaptureDevice.RotationCoordinator (made off the main thread with no
// preview layer), and a selfie connection is known to report a rotation it did not apply. Now the angle follows
// how the phone is actually held, and a still that still lands sideways is turned upright before it is saved.
// Pure logic, no capture objects, so the UI test target compiles it and checks it on the simulator.
enum CaptureAngle {
    /// Build 61 (owner, build 60: "the camera doesn't work" - selfie sideways, black gaps; "do it like VISTAMP"):
    /// the angle table VISTAMP verified on the owner's own iPhone 17 Pro Max (VISTAMP builds 88-100 + 168). The
    /// selfie camera stands upright at 0 in portrait, not 90: at 90 its picture lies a quarter turn sideways
    /// (what Lahza builds 57-60 showed). The back camera is 90 in portrait.
    /// The portrait angle every live picture is delivered at (preview layer + frame feed), per camera.
    static func delivery(front: Bool) -> CGFloat { front ? 0 : 90 }

    /// The rotation angle (degrees, AVCaptureConnection.videoRotationAngle) for a capture, from how the phone is
    /// held (VISTAMP's table, keyed by the device orientation). `mirrored`: the front picture is mirrored
    /// (preview-like selfie photos, Lahza's videos), which turns the sideways pair the other way.
    /// Flat / unknown = portrait (the interface is locked to portrait).
    static func capture(orientation: UIDeviceOrientation, front: Bool, mirrored: Bool = false) -> CGFloat {
        switch (front, orientation) {
        case (false, .portraitUpsideDown): return 270
        case (false, .landscapeLeft): return 0
        case (false, .landscapeRight): return 180
        case (false, _): return 90
        case (true, .portraitUpsideDown): return 180
        case (true, .landscapeLeft): return mirrored ? 270 : 90
        case (true, .landscapeRight): return mirrored ? 90 : 270
        case (true, _): return 0
        }
    }

    /// True when a captured still meant to stand upright (angle 90 or 270) would display landscape:
    /// EXIF orientations 5...8 swap width and height.
    static func isSideways(width: Int, height: Int, exifOrientation: Int, angle: CGFloat, front: Bool = false) -> Bool {
        let a = ((Int(angle.rounded()) % 360) + 360) % 360
        // build 61: the upright angles are 90 / 270 for the back camera and 0 / 180 for the selfie camera
        guard front ? (a == 0 || a == 180) : (a == 90 || a == 270), width > 0, height > 0, width != height else { return false }
        let swaps = (5...8).contains(exifOrientation)
        let shownWide = swaps ? height > width : width > height
        return shownWide
    }

    /// The turn that stands a sideways still upright: the rotation the connection should have applied.
    static func uprightTurn(angle: CGFloat, front: Bool = false) -> CGImagePropertyOrientation {
        let a = ((Int(angle.rounded()) % 360) + 360) % 360
        if front { return a == 180 ? .left : .right }
        return a == 270 ? .left : .right
    }
}
