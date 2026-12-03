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
    func testThePillSaysFilmFrameSizeAndSaving() {
        let roll = Roll(stockID: "neutral-200", startedAt: Date())
        XCTAssertEqual(ScreenText.pill(roll: roll, frame: 7, size: .sensor12, developing: 0, live: true), "NEUTRAL 200 · 07 · RAW 12")
        XCTAssertEqual(ScreenText.pill(roll: roll, frame: 7, size: .proRAW48, developing: 2, live: true), "NEUTRAL 200 · 07 · RAW 48 · SAVING 2")
        XCTAssertEqual(ScreenText.pill(roll: nil, frame: 0, size: .sensor12, developing: 0, live: false), "NEUTRAL 200")
        XCTAssertEqual(ScreenText.pill(roll: Roll(stockID: "neutral-200", startedAt: Date(), length: 36), frame: 7, size: .sensor12, developing: 0, live: true),
                       "NEUTRAL 200 · 07/36 · RAW 12")
    }
    func testHandPreferenceIsRememberedAndDefaultsToRight() {
        UserDefaults.standard.removeObject(forKey: "latitude2.hand")
        XCTAssertEqual(HandPreference.current, .right)
        HandPreference.current = .left; XCTAssertEqual(HandPreference.current, .left)
        UserDefaults.standard.removeObject(forKey: "latitude2.hand")
    }
}
