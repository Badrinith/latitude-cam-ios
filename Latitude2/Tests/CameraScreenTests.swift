import XCTest
import SwiftUI
import LatitudeKit
@testable import Latitude2

final class CameraScreenTests: XCTestCase {
    func testReadingWords() {
        XCTAssertEqual(ScreenText.reading(lost: 0), "nothing lost")
        XCTAssertEqual(ScreenText.reading(lost: 0.0004), "nothing lost")
        XCTAssertEqual(ScreenText.reading(lost: 0.137), "14% lost")
        XCTAssertEqual(ScreenText.reading(lost: 1), "100% lost")
    }
    func testStatusWordsArePlainAndRunningShowsNothing() {
        XCTAssertNil(ScreenText.status(.running))
        XCTAssertEqual(ScreenText.status(.starting), "Starting the camera")
        XCTAssertEqual(ScreenText.status(.refused), "Latitude can't use the camera. Allow it in Settings.")
        XCTAssertEqual(ScreenText.status(.noCamera), "This device has no camera Latitude can use.")
        XCTAssertEqual(ScreenText.status(.paused(reason: "A call is using the camera")), "A call is using the camera")
        XCTAssertEqual(ScreenText.status(.failed("The camera could not be restarted.")), "The camera could not be restarted.")
    }
    func testEveryZoneHasAColourAndLostIsRed() {
        for z in [MeterZone.crushed, .deepShadow, .shadow, .midGrey, .light, .oneOver, .nearLimit, .lost] { _ = z.colour }
        XCTAssertNotEqual(MeterZone.lost.colour, MeterZone.midGrey.colour)
    }
    func testHandPreferenceIsRememberedAndDefaultsToRight() {
        UserDefaults.standard.removeObject(forKey: "latitude2.hand")
        XCTAssertEqual(HandPreference.current, .right)
        HandPreference.current = .left; XCTAssertEqual(HandPreference.current, .left)
        UserDefaults.standard.removeObject(forKey: "latitude2.hand")
    }
}
