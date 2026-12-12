import XCTest
@testable import Latitude2

final class PreferencesTests: XCTestCase {
    private var saved: UserDefaults!
    override func setUp() { saved = Preferences.defaults; Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)! }
    override func tearDown() { Preferences.defaults = saved }

    func testDefaults() {
        XCTAssertEqual(Preferences.hand, .right); XCTAssertTrue(Preferences.clicks)
        XCTAssertEqual(Preferences.size, .twelve)
        XCTAssertTrue(Preferences.quickPreview)
        XCTAssertTrue(Preferences.keepDepth)
        Preferences.keepDepth = false; XCTAssertFalse(Preferences.keepDepth)
    }
    func testHDROnScreenIsOnByDefault() {
        XCTAssertTrue(Preferences.hdrOnScreen)
    }
    func testHDROnScreenIsKept() {
        Preferences.hdrOnScreen = false; XCTAssertFalse(Preferences.hdrOnScreen)
        XCTAssertEqual(Preferences.defaults.object(forKey: "latitude2.hdrOnScreen") as? Bool, false)
        Preferences.hdrOnScreen = true; XCTAssertTrue(Preferences.hdrOnScreen)
    }
    func testRoundTrips() {
        Preferences.hand = .left; XCTAssertEqual(Preferences.hand, .left)
        Preferences.clicks = false; XCTAssertFalse(Preferences.clicks)
        Preferences.size = .full; XCTAssertEqual(Preferences.size, .full)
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
        Preferences.size = .full
        XCTAssertEqual(Preferences.defaults.string(forKey: "latitude2.size"), "48")
    }
    func testFormatDefaultsToRAWAndRoundTrips() {
        XCTAssertEqual(Preferences.format, .raw)
        for f in StillFormat.allCases { Preferences.format = f; XCTAssertEqual(Preferences.format, f) }
        Preferences.defaults.set("tiff", forKey: "latitude2.format")
        XCTAssertEqual(Preferences.format, .raw)
    }
    func testLensIsRememberedAndFallsBackToTheWide() {
        XCTAssertNil(Preferences.lens)
        XCTAssertEqual(Lens.chosen(id: Preferences.lens, in: Lens.synthetic)?.id, "synthetic.1")
        Preferences.lens = "synthetic.front"
        XCTAssertEqual(Lens.chosen(id: Preferences.lens, in: Lens.synthetic)?.front, true)
        Preferences.lens = "a lens this phone lacks"
        XCTAssertEqual(Lens.chosen(id: Preferences.lens, in: Lens.synthetic)?.id, "synthetic.1")
    }
    func testDesignDefaultsToClassicAndRoundTrips() {
        XCTAssertEqual(Preferences.design, .classic)
        for d in CameraDesign.offered {
            Preferences.design = d; XCTAssertEqual(Preferences.design, d)
            XCTAssertEqual(Preferences.defaults.string(forKey: "latitude2.design"), d.rawValue)
        }
    }
    func testUnofferedDesignIsClassic() {
        for d in CameraDesign.allCases where !CameraDesign.offered.contains(d) {
            Preferences.defaults.set(d.rawValue, forKey: "latitude2.design")
            XCTAssertEqual(Preferences.design, .classic)
        }
    }
    /// Bare and Edge & Island were offered and then dropped (2026-12-12): a phone that chose one opens on Classic.
    func testDroppedDesignsAreClassic() {
        for dropped in ["bare", "edge"] {
            Preferences.defaults.set(dropped, forKey: "latitude2.design")
            XCTAssertEqual(Preferences.design, .classic, dropped)
        }
    }
    func testUnknownDesignIsClassic() {
        Preferences.defaults.set("zebra", forKey: "latitude2.design")
        XCTAssertEqual(Preferences.design, .classic)
    }
    func testAutoWindOffByDefault() {
        XCTAssertFalse(Preferences.autoWind)
        Preferences.autoWind = true; XCTAssertTrue(Preferences.autoWind)
    }
    func testHintSeenOncePerDesign() {
        XCTAssertFalse(Preferences.hintSeen(.pop))
        Preferences.sawHint(.pop); Preferences.sawHint(.pop)
        XCTAssertTrue(Preferences.hintSeen(.pop)); XCTAssertFalse(Preferences.hintSeen(.loaded))
        XCTAssertEqual(Preferences.defaults.stringArray(forKey: "latitude2.hints"), ["pop"])
    }
}
