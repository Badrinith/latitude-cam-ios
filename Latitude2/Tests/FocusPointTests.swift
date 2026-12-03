import XCTest
import CoreGraphics
@testable import Latitude2

/// A tap on the upright picture lands on the same spot of the sensor, which reads in its own landscape frame.
final class FocusPointTests: XCTestCase {
    func testThePictureCornersLandOnTheRightSensorCorners() {
        let topLeft = CGPoint(x: 0, y: 0)
        XCTAssertEqual(CameraFeed.devicePoint(topLeft, angle: 0), CGPoint(x: 0, y: 0))
        XCTAssertEqual(CameraFeed.devicePoint(topLeft, angle: 90), CGPoint(x: 0, y: 1))     // portrait: Apple's (y, 1 - x)
        XCTAssertEqual(CameraFeed.devicePoint(topLeft, angle: 180), CGPoint(x: 1, y: 1))
        XCTAssertEqual(CameraFeed.devicePoint(topLeft, angle: 270), CGPoint(x: 1, y: 0))
        XCTAssertEqual(CameraFeed.devicePoint(CGPoint(x: 0.25, y: 0.1), angle: 90), CGPoint(x: 0.1, y: 0.75))
    }
    func testTheCentreStaysTheCentreAndOddAnglesWrap() {
        for angle: CGFloat in [0, 90, 180, 270, -90, 450] {
            XCTAssertEqual(CameraFeed.devicePoint(CGPoint(x: 0.5, y: 0.5), angle: angle), CGPoint(x: 0.5, y: 0.5))
        }
        XCTAssertEqual(CameraFeed.devicePoint(.zero, angle: -90), CameraFeed.devicePoint(.zero, angle: 270))
        XCTAssertEqual(CameraFeed.devicePoint(.zero, angle: 450), CameraFeed.devicePoint(.zero, angle: 90))
    }
}
