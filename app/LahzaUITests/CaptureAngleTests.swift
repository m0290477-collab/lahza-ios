import XCTest
import UIKit

/// Build 58: selfie held upright came out sideways (viewfinder and photo). The simulator has no real front camera,
/// so the rotation logic itself is checked here (CaptureAngle.swift is compiled into this target).
final class CaptureAngleTests: XCTestCase {
    func testUprightIsPortraitForBothCameras() {
        for front in [false, true] {
            // whatever the coordinator says (it gave a landscape angle for the selfie camera held upright)
            for coord: CGFloat? in [nil, 0, 90, 180, 270, 45] {
                XCTAssertEqual(CaptureAngle.capture(coordinator: coord, orientation: .portrait, front: front), 90)
                XCTAssertEqual(CaptureAngle.capture(coordinator: coord, orientation: .portraitUpsideDown, front: front), 270)
            }
        }
    }

    func testSidewaysTrustsCoordinatorElseTable() {
        XCTAssertEqual(CaptureAngle.capture(coordinator: 180, orientation: .landscapeLeft, front: false), 180)
        XCTAssertEqual(CaptureAngle.capture(coordinator: 90, orientation: .landscapeLeft, front: false), 0)
        XCTAssertEqual(CaptureAngle.capture(coordinator: nil, orientation: .landscapeLeft, front: true), 180)
        XCTAssertEqual(CaptureAngle.capture(coordinator: nil, orientation: .landscapeRight, front: false), 180)
        XCTAssertEqual(CaptureAngle.capture(coordinator: nil, orientation: .landscapeRight, front: true), 0)
    }

    func testFlatKeepsCoordinatorElsePortrait() {
        XCTAssertEqual(CaptureAngle.capture(coordinator: 0, orientation: .faceUp, front: true), 0)
        XCTAssertEqual(CaptureAngle.capture(coordinator: -90, orientation: .faceDown, front: false), 270)
        XCTAssertEqual(CaptureAngle.capture(coordinator: nil, orientation: .unknown, front: true), 90)
    }

    func testSidewaysStillDetection() {
        // sensor-native 4032x3024 with orientation 6 (right) displays portrait: fine
        XCTAssertFalse(CaptureAngle.isSideways(width: 4032, height: 3024, exifOrientation: 6, angle: 90))
        XCTAssertFalse(CaptureAngle.isSideways(width: 4032, height: 3024, exifOrientation: 5, angle: 90)) // mirrored selfie
        // rotation reported but not applied: orientation 1 or 2 displays landscape
        XCTAssertTrue(CaptureAngle.isSideways(width: 4032, height: 3024, exifOrientation: 1, angle: 90))
        XCTAssertTrue(CaptureAngle.isSideways(width: 4032, height: 3024, exifOrientation: 2, angle: 90))
        // already rotated pixels
        XCTAssertFalse(CaptureAngle.isSideways(width: 3024, height: 4032, exifOrientation: 1, angle: 90))
        // a landscape shot is meant to be wide
        XCTAssertFalse(CaptureAngle.isSideways(width: 4032, height: 3024, exifOrientation: 1, angle: 0))
        XCTAssertFalse(CaptureAngle.isSideways(width: 2000, height: 2000, exifOrientation: 1, angle: 90))
        XCTAssertEqual(CaptureAngle.uprightTurn(angle: 90), .right)
        XCTAssertEqual(CaptureAngle.uprightTurn(angle: 270), .left)
    }

    /// Build 60: the live frame turn behind the selfie viewfinder (drawn from the checked frames).
    func testFrameTurn() {
        XCTAssertEqual(CaptureAngle.frameTurn(preview: 90, connection: 90, width: 1080, height: 1920), 0)
        XCTAssertEqual(CaptureAngle.frameTurn(preview: 90, connection: 0, width: 1920, height: 1080), 90)
        XCTAssertNil(CaptureAngle.frameTurn(preview: 90, connection: 90, width: 1920, height: 1080)) // claimed, not done
        XCTAssertEqual(CaptureAngle.frameTurn(preview: 270, connection: 90, width: 1080, height: 1920), 180)
        XCTAssertEqual(CaptureAngle.frameTurn(preview: 0, connection: 0, width: 1920, height: 1080), 0)
        XCTAssertEqual(CaptureAngle.frameTurn(preview: 90, connection: 180, width: 1080, height: 1920), 270)
    }
}
