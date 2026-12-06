import XCTest
@testable import Latitude2

final class TiltTests: XCTestCase {
    func testNearerLayersMoveMoreAndThePictureDoesNot() {
        XCTAssertEqual(Tilt.offset(roll: 0.35, pitch: 0, depth: 0), .zero)
        XCTAssertEqual(Tilt.offset(roll: 0.35, pitch: 0, depth: 100).width, 9, accuracy: 1e-9)
        XCTAssertEqual(Tilt.offset(roll: 0.35, pitch: -0.175, depth: 190).height, -8.55, accuracy: 1e-9)
    }
    func testItIsClampedAndSafeForNonsense() {
        XCTAssertEqual(Tilt.offset(roll: 9, pitch: -9, depth: 100), CGSize(width: 9, height: -9))
        XCTAssertEqual(Tilt.offset(roll: .nan, pitch: .infinity, depth: 100), .zero)
    }
}
