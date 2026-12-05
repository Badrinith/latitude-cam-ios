import XCTest
@testable import Latitude2

final class PreferencesTests: XCTestCase {
    private var saved: UserDefaults!
    override func setUp() { saved = Preferences.defaults; Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)! }
    override func tearDown() { Preferences.defaults = saved }

    func testDefaults() {
        XCTAssertEqual(Preferences.hand, .right); XCTAssertTrue(Preferences.clicks)
        XCTAssertTrue(Preferences.tilt); XCTAssertEqual(Preferences.size, .sensor12)
        XCTAssertTrue(Preferences.quickPreview)
    }
    func testRoundTrips() {
        Preferences.hand = .left; XCTAssertEqual(Preferences.hand, .left)
        Preferences.clicks = false; XCTAssertFalse(Preferences.clicks)
        Preferences.tilt = false; XCTAssertFalse(Preferences.tilt)
        Preferences.size = .proRAW48; XCTAssertEqual(Preferences.size, .proRAW48)
        Preferences.quickPreview = false; XCTAssertFalse(Preferences.quickPreview)
        XCTAssertEqual(Preferences.defaults.object(forKey: "latitude2.quickPreview") as? Bool, false)
        Preferences.quickPreview = true; XCTAssertTrue(Preferences.quickPreview)
    }
    func testMeterLimitPersistsAndLiveMeterFallsBackTo2_4() {
        XCTAssertNil(Preferences.meterLimit); XCTAssertEqual(LiveMeter.limit, 2.4)
        Preferences.meterLimit = 3.1
        XCTAssertEqual(Preferences.meterLimit, 3.1); XCTAssertEqual(LiveMeter.limit, 3.1)
    }
    func testFirstRunDefaultsToNotDone() {
        XCTAssertFalse(Preferences.firstRunDone)
        Preferences.firstRunDone = true; XCTAssertTrue(Preferences.firstRunDone)
        XCTAssertTrue(Preferences.defaults.bool(forKey: "latitude2.firstRun"))
    }
    func testUnknownHandReadsRight() {
        Preferences.defaults.set("sideways", forKey: "latitude2.hand")
        XCTAssertEqual(Preferences.hand, .right)
    }
    func testSizeIsStoredUnderTheExistingKey() {
        Preferences.size = .proRAW48
        XCTAssertEqual(Preferences.defaults.string(forKey: "latitude2.size"), "48")
    }
}
