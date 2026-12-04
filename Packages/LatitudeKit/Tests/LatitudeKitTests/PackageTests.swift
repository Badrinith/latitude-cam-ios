import XCTest
@testable import LatitudeKit

final class PackageTests: XCTestCase {
    func testRecipeFormatVersionIsFour() {
        XCTAssertEqual(RecipeFormat.version, 4)
    }
    func testMissingFixtureSkips() {
        XCTAssertThrowsError(try fixture("no-such-file.dng")) { XCTAssertTrue($0 is XCTSkip) }
    }
}
