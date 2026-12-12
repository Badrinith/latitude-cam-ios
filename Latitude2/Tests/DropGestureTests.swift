import XCTest
import CoreGraphics
@testable import Latitude2

final class DropGestureTests: XCTestCase {
    private func kind(_ t: TimeInterval, _ dx: CGFloat, _ dy: CGFloat, speed: CGFloat = 0) -> DropGesture.Kind {
        let d = hypot(dx, dy)
        let v = d == 0 ? CGSize.zero : CGSize(width: dx / d * speed, height: dy / d * speed)
        return DropGesture.classify(duration: t, translation: CGSize(width: dx, height: dy), velocity: v)
    }

    /// A quick tap always shoots: lifted by 0.35 s, moved under 10 pt, however fast the finger wobbled.
    func testAQuickTapShoots() {
        XCTAssertEqual(kind(0.05, 0, 0), .tap)
        XCTAssertEqual(kind(0.35, 0, 0), .tap)
        XCTAssertEqual(kind(0.2, 9.9, 0), .tap)
        XCTAssertEqual(kind(0.2, 6, 7, speed: 2000), .tap)   // 9.2 pt: still a tap
    }

    /// Still past 0.35 s is a hold, never a shot.
    func testStillPastTheLimitIsAHold() {
        XCTAssertEqual(kind(0.351, 0, 0), .hold)
        XCTAssertEqual(kind(2, 9.9, 0), .hold)
    }

    /// A slow press that drifts never shoots: it moves the bead.
    func testASlowPressThatDriftsDoesNotShoot() {
        XCTAssertEqual(kind(0.6, 10, 0), .move)
        XCTAssertEqual(kind(0.2, 10, 0), .move)                 // quick but short and slow
        XCTAssertEqual(kind(0.2, 29.9, 0, speed: 5000), .move)  // under 30 pt is never a flick
        XCTAssertEqual(kind(0.2, 0, -80, speed: 599), .move)    // too slow
        XCTAssertEqual(kind(0.36, 0, -80, speed: 3000), .move)  // too late
    }

    /// A flick: lifted within 0.35 s, at least 30 pt, at least 600 pt/s; its way is the larger axis.
    func testAFlickTakesTheLargerAxis() {
        XCTAssertEqual(kind(0.35, 0, -30, speed: 600), .flick(.up))
        XCTAssertEqual(kind(0.1, 0, 60, speed: 1200), .flick(.down))
        XCTAssertEqual(kind(0.1, 60, -59, speed: 1200), .flick(.right))
        XCTAssertEqual(kind(0.1, -60, 20, speed: 1200), .flick(.left))
        XCTAssertEqual(kind(0.1, 40, -41, speed: 1200), .flick(.up))
    }

    /// Out of the still radius and back before the lift: the bead moved, so it is not a tap.
    func testOutAndBackIsNotATap() {
        XCTAssertEqual(DropGesture.classify(duration: 0.3, translation: CGSize(width: 3, height: 2), velocity: .zero, left: true), .move)
        XCTAssertEqual(DropGesture.classify(duration: 0.6, translation: .zero, velocity: .zero, left: true), .move)
        XCTAssertEqual(DropGesture.classify(duration: 0.3, translation: CGSize(width: 3, height: 2), velocity: .zero, left: false), .tap)
    }

    /// While the finger is down, 10 pt of movement ends any chance of a hold.
    func testMovingTenPointsEndsTheHold() {
        XCTAssertTrue(DropGesture.isStill(CGSize(width: 9.9, height: 0)))
        XCTAssertFalse(DropGesture.isStill(CGSize(width: 6, height: 8)))
    }
}
