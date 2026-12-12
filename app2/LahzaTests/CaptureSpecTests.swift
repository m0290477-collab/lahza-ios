import AVFoundation
import XCTest
@testable import Lahza

/// Build 62 (owner, build 61 on his iPhone 17 Pro Max: "video has zoom, selfie has zoom"). He has reported a
/// zoomed camera many times; these lock the zero-zoom contract so it cannot come back unnoticed:
/// device type, session preset, format field of view, stabilization mode and zoom factor.
/// The simulator has no camera, so the rules (CaptureSpec.swift, compiled into this target) are checked here.
final class CaptureSpecTests: XCTestCase {
    typealias F = CaptureSpec.FormatInfo

    /// An iPhone-17-Pro-like back wide camera: 16:9 video formats (narrower: the 4:3 sensor cut to 16:9),
    /// 4:3 formats at the full field, and one cropped 4:3 format (a sensor crop = zoom).
    let backFormats: [F] = [
        F(width: 1920, height: 1080, fov: 69.6, maxFps: 60, photoPixels: 12_192_768, fullRange: true),     // 0 16:9
        F(width: 3840, height: 2160, fov: 69.6, maxFps: 60, photoPixels: 12_192_768, fullRange: true),     // 1 16:9 4K
        F(width: 1920, height: 1440, fov: 73.4, maxFps: 60, photoPixels: 48_771_072, fullRange: true),     // 2 4:3 full field
        F(width: 1920, height: 1440, fov: 73.4, maxFps: 60, photoPixels: 48_771_072, fullRange: false),    // 3 video range
        F(width: 4032, height: 3024, fov: 73.4, maxFps: 30, photoPixels: 48_771_072, fullRange: true),     // 4 4:3 heavy
        F(width: 2016, height: 1512, fov: 55.0, maxFps: 60, photoPixels: 48_771_072, fullRange: true),     // 5 4:3 CROP (zoom)
        F(width: 1280, height: 960, fov: 73.4, maxFps: 120, photoPixels: 3_000_000, fullRange: true, binned: true), // 6
    ]

    /// A selfie camera: a cropped 4:3 portrait format and the full-sensor 4:3 format.
    let frontFormats: [F] = [
        F(width: 1920, height: 1080, fov: 60.0, maxFps: 60, photoPixels: 12_000_000, fullRange: true),     // 0 16:9
        F(width: 1920, height: 1440, fov: 52.0, maxFps: 30, photoPixels: 12_000_000, fullRange: true),     // 1 4:3 cropped
        F(width: 1920, height: 1440, fov: 78.0, maxFps: 30, photoPixels: 18_000_000, fullRange: true),     // 2 4:3 full sensor
    ]

    func testPhotoAndVideoUseTheSameFullFieldFormat() {
        let photo = CaptureSpec.pickFullField(backFormats, video: false)
        let video = CaptureSpec.pickFullField(backFormats, video: true)
        XCTAssertEqual(photo, 2, "photo: full-field 4:3, light stream, full range")
        XCTAssertEqual(video, 2, "video: the SAME full-field 4:3 format as photo (16:9 cut the width = zoom, builds 55-61)")
    }

    func testNeverPicksA16x9OrCroppedFormat() {
        for video in [false, true] {
            for large in [false, true] {
                guard let i = CaptureSpec.pickFullField(backFormats, video: video, large: large) else { return XCTFail("no format") }
                let f = backFormats[i]
                XCTAssertTrue(CaptureSpec.isFourByThree(f), "picked \(f.width)x\(f.height)")
                XCTAssertEqual(f.fov, 73.4, accuracy: 0.01, "picked a narrower (zoomed) field: \(f)")
            }
        }
    }

    func testLargeVideoStaysFullField() {
        XCTAssertEqual(CaptureSpec.pickFullField(backFormats, video: true, large: true), 4)
    }

    func testSelfieIsFullSensor() {
        for video in [false, true] {
            guard let i = CaptureSpec.pickFullField(frontFormats, video: video) else { return XCTFail("no format") }
            XCTAssertEqual(frontFormats[i].fov, 78.0, accuracy: 0.01, "selfie must be the full sensor framing (video=\(video))")
        }
        XCTAssertFalse(CaptureSpec.centerStage, "Center Stage crops and zooms the selfie: it stays off")
    }

    func testNoStabilizationCropAndInputPriority() {
        XCTAssertEqual(CaptureSpec.stabilization, .off, "cinematic / cinematicExtended crop the field (= zoom) and delay frames")
        XCTAssertEqual(CaptureSpec.preset, .inputPriority)
        XCTAssertEqual(CaptureSpec.preset(video: true, raw: false), .inputPriority, "video never uses a 16:9 preset")
        XCTAssertEqual(CaptureSpec.preset(video: false, raw: false), .inputPriority)
        XCTAssertEqual(CaptureSpec.preset(video: true, raw: true), .inputPriority)
        XCTAssertEqual(CaptureSpec.preset(video: false, raw: true), .photo, "RAW stills only: the full-field photo preset")
    }

    func testOneXIsTheWideCameraAtZoomOne() {
        let plan = CaptureSpec.lensPlan(ultraWide: true, wide: true, teleFactor: 4, tele: true, front: true)
        let one = plan.first { $0.label == "1" }
        XCTAssertEqual(one?.deviceType, .builtInWideAngleCamera)
        XCTAssertEqual(one?.position, .back)
        XCTAssertEqual(one?.zoom, 1)
        let selfie = plan.first { $0.position == .front }
        XCTAssertEqual(selfie?.deviceType, .builtInWideAngleCamera)
        XCTAssertEqual(selfie?.zoom, 1, "selfie opens at zoom 1 (no crop)")
        XCTAssertEqual(CaptureSpec.zoom(lensZoom: 1, macro: false, maxZoom: 100), 1)
        XCTAssertEqual(CaptureSpec.zoom(lensZoom: 0.5, macro: false, maxZoom: 100), 1, "never below 1")
        XCTAssertEqual(CaptureSpec.zoom(lensZoom: .nan, macro: false, maxZoom: 100), 1)
        XCTAssertEqual(CaptureSpec.zoom(lensZoom: 1, macro: true, maxZoom: 100), 2)
    }

    func testSwitchesAreFast() {
        XCTAssertEqual(CaptureSpec.skipFramesAfterSwitch, 0, "the first upright frame is shown")
        XCTAssertLessThanOrEqual(CaptureSpec.maxCoverSeconds, 0.9, "no long blur cover")
        XCTAssertLessThanOrEqual(CaptureSpec.nativeLag, 0.1)
    }
}
