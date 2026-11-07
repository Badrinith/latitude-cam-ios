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

    func testStepsCountTheCurrentAllowedList() {
        XCTAssertEqual(ControlPhysics.steps(from: 2, to: 4, allowed: [0, 1, 2, 3, 4, 5]), 2)
        let shrunk = [0, 1, 4, 5]   // 2 and 3 refused mid-drag
        XCTAssertEqual(ControlPhysics.steps(from: 2, to: 5, allowed: shrunk), 2)
        XCTAssertEqual(ControlPhysics.steps(from: 4, to: 1, allowed: shrunk), -1)
        XCTAssertEqual(ControlPhysics.steps(from: 3, to: 3, allowed: shrunk), 0)
    }

    func testLeverDegreesClampsThrow() {
        XCTAssertEqual(ControlPhysics.leverDegrees(throwFraction: 1.4), 360)
        XCTAssertEqual(ControlPhysics.leverDegrees(throwFraction: 0.25), 90)
    }
}
