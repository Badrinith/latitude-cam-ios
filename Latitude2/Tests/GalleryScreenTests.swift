import XCTest
@testable import Latitude2

final class GalleryScreenTests: XCTestCase {
    func testFourColumnsOnAPhoneSixOnTheOpenDuo() {
        XCTAssertEqual(GalleryScreen.columns(width: 390), 4)
        XCTAssertEqual(GalleryScreen.columns(width: 599), 4)
        XCTAssertEqual(GalleryScreen.columns(width: 600), 6)
        XCTAssertEqual(GalleryScreen.columns(width: 951), 6)
    }

    func testLongEdgeIsPixelsRoundedUpTo64() {
        XCTAssertEqual(GalleryStyle.longEdge(points: 115, scale: 3), 384)    // 345 px
        XCTAssertEqual(GalleryStyle.longEdge(points: 128, scale: 2), 256)    // exact
        XCTAssertEqual(GalleryStyle.longEdge(points: 0, scale: 3), 0)        // not laid out yet
    }
}
