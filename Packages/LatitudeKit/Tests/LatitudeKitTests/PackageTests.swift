import XCTest
@testable import LatitudeKit

final class PackageTests: XCTestCase {
    func testRecipeFormatVersionIsOne() {
        XCTAssertEqual(LatitudeKit.recipeFormatVersion, 1)
    }
    func testMissingFixtureSkips() {
        XCTAssertThrowsError(try fixture("no-such-file.dng")) { XCTAssertTrue($0 is XCTSkip) }
    }
}
