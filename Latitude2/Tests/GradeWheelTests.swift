import XCTest
@testable import Latitude2

final class GradeWheelTests: XCTestCase {
    func testPointAndValueRoundTrip() {
        for hue in [0.0, 90, 200, 359] {
            for amount in [0.25, 1] {
                let p = GradeWheelMath.point(hue: hue, amount: amount, radius: 50)
                let v = GradeWheelMath.value(at: p, radius: 50, previousHue: 0)
                XCTAssertEqual(v.hue, hue, accuracy: 0.01)
                XCTAssertEqual(v.amount, amount, accuracy: 1e-6)
            }
        }
    }

    func testUpIsNinetyDegrees() {
        let p = GradeWheelMath.point(hue: 90, amount: 1, radius: 50)
        XCTAssertEqual(p.x, 0, accuracy: 1e-9)
        XCTAssertEqual(p.y, -50, accuracy: 1e-9)
    }

    func testPastTheRimClampsAmount() {
        let v = GradeWheelMath.value(at: CGPoint(x: 0, y: -500), radius: 50, previousHue: 0)
        XCTAssertEqual(v.hue, 90, accuracy: 1e-6)
        XCTAssertEqual(v.amount, 1, accuracy: 1e-9)
    }

    func testCentreKeepsThePreviousHue() {
        let v = GradeWheelMath.value(at: .zero, radius: 50, previousHue: 200)
        XCTAssertEqual(v.hue, 200)
        XCTAssertEqual(v.amount, 0)
    }

    func testHueWrapsAcrossZero() {
        XCTAssertEqual(GradeWheelMath.wrapped(350 + 15), 5, accuracy: 1e-9)
        XCTAssertEqual(GradeWheelMath.wrapped(5 - 15), 350, accuracy: 1e-9)
        XCTAssertEqual(GradeWheelMath.wrapped(360), 0)
        XCTAssertEqual(GradeWheelMath.wrapped((359.96 * 10).rounded() / 10), 0)   // rounds to 360, stores 0
    }

    func testTheReadingUnderTheWheel() {
        XCTAssertEqual(GradeWheelView.shortValue(hue: 205, amount: 0.14), "205\u{00B0}  14%")
        XCTAssertEqual(GradeWheelView.shortValue(hue: -10, amount: 2), "350\u{00B0}  100%")
        XCTAssertEqual(GradeWheelView.shortValue(hue: 1e19, amount: -1).hasSuffix("  0%"), true)   // huge values from a file do not trap
    }
}
