import XCTest
@testable import Latitude2

final class LensViewTests: XCTestCase {
    func testAFingerNearTheLensIsRestingAndFarAwayHasSlidOff() {
        let lens = CGRect(x: 169, y: 762, width: 64, height: 64)
        XCTAssertEqual(LensTouch.phase(start: CGPoint(x: 201, y: 794), now: CGPoint(x: 210, y: 800), lens: lens), .resting)
        XCTAssertEqual(LensTouch.phase(start: CGPoint(x: 201, y: 794), now: CGPoint(x: 150, y: 794), lens: lens), .resting)     // within 24 pt of the edge
        XCTAssertEqual(LensTouch.phase(start: CGPoint(x: 201, y: 794), now: CGPoint(x: 120, y: 794), lens: lens), .slidOff)
    }
}
