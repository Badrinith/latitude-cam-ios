import XCTest
@testable import LatitudeKit

final class PackageTests: XCTestCase {
    func testRecipeFormatVersionIsSeven() {
        XCTAssertEqual(RecipeFormat.version, 7)
    }
    func testMissingFixtureSkips() {
        XCTAssertThrowsError(try fixture("no-such-file.dng")) { XCTAssertTrue($0 is XCTSkip) }
    }
}
