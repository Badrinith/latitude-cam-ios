import XCTest
@testable import Latitude2

final class PreferencesTests: XCTestCase {
    private var saved: UserDefaults!
    override func setUp() { saved = Preferences.defaults; Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)! }
    override func tearDown() { Preferences.defaults = saved }

    func testDefaults() {
        XCTAssertEqual(Preferences.hand, .right); XCTAssertTrue(Preferences.clicks)
        XCTAssertEqual(Preferences.size, .twelve)
        XCTAssertFalse(Preferences.histogram); XCTAssertTrue(Preferences.edgePrint)
        XCTAssertFalse(Preferences.mirrorSelfies)
        Preferences.mirrorSelfies = true; XCTAssertTrue(Preferences.mirrorSelfies)
        XCTAssertFalse(Preferences.keepDepth)
        Preferences.keepDepth = true; XCTAssertTrue(Preferences.keepDepth)
    }
    func testHDROnScreenIsOffByDefaultSoThePhotoLooksAsTheViewfinderDid() {
        XCTAssertFalse(Preferences.hdrOnScreen)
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
        Preferences.histogram = true; XCTAssertTrue(Preferences.histogram); Preferences.edgePrint = false; XCTAssertFalse(Preferences.edgePrint)
    }
    func testMeterLimitPersistsAndLiveMeterFallsBackTo2_4() {
        XCTAssertNil(Preferences.meterLimit); XCTAssertEqual(LiveMeter.limit, 2.4)
        Preferences.meterLimit = 3.1
        XCTAssertEqual(Preferences.meterLimit, 3.1); XCTAssertEqual(LiveMeter.limit, 3.1)
    }
    func testFirstRunDefaultsToNotDone() {
        XCTAssertFalse(Preferences.firstRunDone)
        Preferences.defaults.set(true, forKey: "latitude2.firstRun"); XCTAssertFalse(Preferences.firstRunDone, "version 1's tour is not this one")
        Preferences.firstRunDone = true; XCTAssertTrue(Preferences.firstRunDone)
        XCTAssertTrue(Preferences.defaults.bool(forKey: "latitude2.tour2"))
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
    /// The app must not open with a light on.
    func testTheFlashIsKeptAndASteadyLightIsNot() {
        XCTAssertEqual(Preferences.flash, .off); Preferences.flash = .on; Preferences.flash = .full; XCTAssertEqual(Preferences.flash, .on)
    }
    func testTheShootingOptions() {
        XCTAssertEqual(Preferences.timer, 0); XCTAssertEqual(Preferences.bracket, 0)
        XCTAssertFalse(Preferences.peaking); XCTAssertFalse(Preferences.grid); XCTAssertFalse(Preferences.warnClipping)
        Preferences.timer = 10; Preferences.bracket = 2; Preferences.peaking = true
        XCTAssertEqual(Preferences.timer, 10); XCTAssertEqual(Preferences.bracket, 2); XCTAssertTrue(Preferences.peaking)
    }
}
