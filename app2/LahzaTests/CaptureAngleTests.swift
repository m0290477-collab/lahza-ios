import XCTest
@testable import Lahza
import UIKit

/// Build 61 (owner, build 60: selfie sideways + "do it like VISTAMP"): the angle table VISTAMP verified on the
/// owner's iPhone 17 Pro Max. The simulator has no real camera, so the rotation logic itself is checked here
/// (CaptureAngle.swift is compiled into this target). Regression for builds 57-60, which delivered the selfie
/// camera at 90 and showed it lying sideways.
final class CaptureAngleTests: XCTestCase {
    func testDeliveryIsPerCamera() {
        XCTAssertEqual(CaptureAngle.delivery(front: false), 90)
        XCTAssertEqual(CaptureAngle.delivery(front: true), 0, "selfie camera stands upright at 0 (90 = sideways, builds 57-60)")
    }

    func testPortraitCaptureMatchesDelivery() {
        for front in [false, true] {
            XCTAssertEqual(CaptureAngle.capture(orientation: .portrait, front: front), CaptureAngle.delivery(front: front))
            XCTAssertEqual(CaptureAngle.capture(orientation: .faceUp, front: front), CaptureAngle.delivery(front: front))
            XCTAssertEqual(CaptureAngle.capture(orientation: .unknown, front: front), CaptureAngle.delivery(front: front))
        }
    }

    func testVistampTable() {
        // back camera
        XCTAssertEqual(CaptureAngle.capture(orientation: .portraitUpsideDown, front: false), 270)
        XCTAssertEqual(CaptureAngle.capture(orientation: .landscapeLeft, front: false), 0)
        XCTAssertEqual(CaptureAngle.capture(orientation: .landscapeRight, front: false), 180)
        // selfie camera, saved unmirrored (VISTAMP build 100 + 168, device-verified)
        XCTAssertEqual(CaptureAngle.capture(orientation: .portraitUpsideDown, front: true), 180)
        XCTAssertEqual(CaptureAngle.capture(orientation: .landscapeLeft, front: true), 90)
        XCTAssertEqual(CaptureAngle.capture(orientation: .landscapeRight, front: true), 270)
        // mirrored selfie: the sideways pair turns the other way; portrait unchanged
        XCTAssertEqual(CaptureAngle.capture(orientation: .landscapeLeft, front: true, mirrored: true), 270)
        XCTAssertEqual(CaptureAngle.capture(orientation: .portrait, front: true, mirrored: true), 0)
    }

    func testSidewaysStillDetection() {
        // back camera, portrait (90)
        XCTAssertFalse(CaptureAngle.isSideways(width: 4032, height: 3024, exifOrientation: 6, angle: 90))
        XCTAssertTrue(CaptureAngle.isSideways(width: 4032, height: 3024, exifOrientation: 1, angle: 90))
        XCTAssertFalse(CaptureAngle.isSideways(width: 3024, height: 4032, exifOrientation: 1, angle: 90))
        XCTAssertFalse(CaptureAngle.isSideways(width: 4032, height: 3024, exifOrientation: 1, angle: 0))
        XCTAssertFalse(CaptureAngle.isSideways(width: 2000, height: 2000, exifOrientation: 1, angle: 90))
        // selfie camera, portrait (0)
        XCTAssertFalse(CaptureAngle.isSideways(width: 3024, height: 4032, exifOrientation: 1, angle: 0, front: true))
        XCTAssertTrue(CaptureAngle.isSideways(width: 4032, height: 3024, exifOrientation: 1, angle: 0, front: true))
        XCTAssertFalse(CaptureAngle.isSideways(width: 4032, height: 3024, exifOrientation: 1, angle: 90, front: true))
        XCTAssertEqual(CaptureAngle.uprightTurn(angle: 90), .right)
        XCTAssertEqual(CaptureAngle.uprightTurn(angle: 270), .left)
    }
}
