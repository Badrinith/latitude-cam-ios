import XCTest
@testable import LatitudeKit

final class PackageTests: XCTestCase {
    func testRecipeFormatVersionIsTwo() {
        XCTAssertEqual(RecipeFormat.version, 2)
    }
    func testMissingFixtureSkips() {
        XCTAssertThrowsError(try fixture("no-such-file.dng")) { XCTAssertTrue($0 is XCTSkip) }
    }
}
