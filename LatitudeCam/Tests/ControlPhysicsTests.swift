import XCTest
@testable import LatitudeCam

final class ControlPhysicsTests: XCTestCase {
    func testRubberBand() {
        XCTAssertEqual(ControlPhysics.rubberBand(-10, lower: 0, upper: 8), -2.2, accuracy: 1e-9)
        XCTAssertEqual(ControlPhysics.rubberBand(4, lower: 0, upper: 8), 4)
        XCTAssertEqual(ControlPhysics.rubberBand(10, lower: 0, upper: 8), 8.44, accuracy: 1e-9)
    }

    func testLanding() { XCTAssertEqual(ControlPhysics.landing(position: 2, velocity: 10), 3.4, accuracy: 1e-9) }

    func testNearestSkipsRefused() {
        XCTAssertEqual(ControlPhysics.nearest(3.4, in: [0, 1, 6, 7]), 1)
        XCTAssertNil(ControlPhysics.nearest(2, in: []))
    }
}
