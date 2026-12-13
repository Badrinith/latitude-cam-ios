import XCTest
import LatitudeKit
@testable import Latitude2

final class SmokeTests: XCTestCase {
    func testThePackageIsLinkedAndMetalIsThere() throws {
        XCTAssertEqual(RecipeFormat.version, 10)
        XCTAssertNoThrow(try GPU.shared())
    }
    func testTheSharedExposureRulesCompileIntoThisApp() {
        XCTAssertFalse(ShutterStop.ladder.isEmpty)
    }
}
