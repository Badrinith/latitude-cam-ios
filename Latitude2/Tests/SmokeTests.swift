import XCTest
import LatitudeKit
@testable import Latitude2

final class SmokeTests: XCTestCase {
    func testThePackageIsLinkedAndMetalIsThere() throws {
        XCTAssertEqual(RecipeFormat.version, 11)
        XCTAssertNoThrow(try GPU.shared())
    }
    func testTheSharedExposureRulesCompileIntoThisApp() {
        XCTAssertFalse(ShutterStop.ladder.isEmpty)
    }
}
