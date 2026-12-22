import LatitudeKit
import XCTest
@testable import Latitude2

final class DrawerTests: XCTestCase {
    /// It goes home when pulled past a third or flicked, stays for a nudge, and barely gives the other way.
    func testAPulledDrawerClosesOrComesBack() {
        XCTAssertTrue(Drawer<Never>.closes(140, predicted: 140)); XCTAssertTrue(Drawer<Never>.closes(30, predicted: 400))
        XCTAssertFalse(Drawer<Never>.closes(40, predicted: 90)); XCTAssertFalse(Drawer<Never>.closes(-60, predicted: 400))
        XCTAssertEqual(Drawer<Never>.give(50), 50); XCTAssertEqual(Drawer<Never>.give(-50), -6)
    }
}
