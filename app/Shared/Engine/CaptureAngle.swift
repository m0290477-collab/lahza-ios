import CoreGraphics
import ImageIO
import UIKit

// Owner (2026-12-11, build 57): selfie held upright came out sideways, in the live viewfinder and in the saved
// photo. The capture angle came only from AVCaptureDevice.RotationCoordinator (made off the main thread with no
// preview layer), and a selfie connection is known to report a rotation it did not apply. Now the angle follows
// how the phone is actually held, and a still that still lands sideways is turned upright before it is saved.
// Pure logic, no capture objects, so the UI test target compiles it and checks it on the simulator.
enum CaptureAngle {
    /// The rotation angle (degrees, AVCaptureConnection.videoRotationAngle) for a capture.
    /// Upright and upside down are certain from the device orientation for both cameras (90 / 270); sideways
    /// trusts the coordinator when it gives a right angle, else a fixed table; flat or unknown keeps the
    /// coordinator, else portrait (the interface is locked to portrait).
    static func capture(coordinator: CGFloat?, orientation: UIDeviceOrientation, front: Bool) -> CGFloat {
        let coord = coordinator.flatMap { a -> CGFloat? in
            let n = ((Int(a.rounded()) % 360) + 360) % 360
            return n % 90 == 0 ? CGFloat(n) : nil
        }
        switch orientation {
        case .portrait: return 90
        case .portraitUpsideDown: return 270
        case .landscapeLeft:
            if let c = coord, c == 0 || c == 180 { return c }
            return front ? 180 : 0
        case .landscapeRight:
            if let c = coord, c == 0 || c == 180 { return c }
            return front ? 0 : 180
        default:
            return coord ?? 90
        }
    }

    /// True when a captured still meant to stand upright (angle 90 or 270) would display landscape:
    /// EXIF orientations 5...8 swap width and height.
    static func isSideways(width: Int, height: Int, exifOrientation: Int, angle: CGFloat) -> Bool {
        let a = ((Int(angle.rounded()) % 360) + 360) % 360
        guard a == 90 || a == 270, width > 0, height > 0, width != height else { return false }
        let swaps = (5...8).contains(exifOrientation)
        let shownWide = swaps ? height > width : width > height
        return shownWide
    }

    /// The turn that stands a sideways still upright: the rotation the connection should have applied.
    static func uprightTurn(angle: CGFloat) -> CGImagePropertyOrientation {
        let a = ((Int(angle.rounded()) % 360) + 360) % 360
        return a == 270 ? .left : .right
    }

    /// Build 60: degrees (clockwise) a live frame still needs to stand upright on the portrait screen, from the
    /// angle the preview wants, the angle its connection reports and the frame's own shape. nil = a landscape
    /// frame whose connection claims it was turned (seen with the selfie camera): the caller drops a few such
    /// frames, then turns them 90.
    static func frameTurn(preview: CGFloat, connection: CGFloat, width: CGFloat, height: CGFloat) -> Int? {
        let missing = ((Int((preview - connection).rounded()) % 360) + 360) % 360
        if missing == 0, Int(preview.rounded()) == 90, width > height { return nil }
        return missing
    }
}
