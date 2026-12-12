import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class WinderTests: XCTestCase {
    func testOpensWound() {
        let w = Winder(auto: false)
        XCTAssertTrue(w.wound)
        XCTAssertNil(w.refusal)
    }

    func testFiringUnwindsAndRefuses() {
        let w = Winder(auto: false)
        w.fired()
        XCTAssertFalse(w.wound)
        XCTAssertEqual(w.refusal, "Wind on first.")
    }

    func testAStrokeWinds() {
        let w = Winder(auto: false)
        w.fired()
        XCTAssertFalse(w.wind(progress: 0.5))
        XCTAssertFalse(w.wound)
        XCTAssertTrue(w.wind(progress: 0.85))
        XCTAssertTrue(w.wound)
        XCTAssertNil(w.refusal)
    }

    func testAutoWindNeverRefuses() {
        let w = Winder(auto: true)
        w.fired()
        XCTAssertTrue(w.wound)
        XCTAssertNil(w.refusal)
        let byHand = Winder(auto: false)
        byHand.fired()
        byHand.auto = true                     // the setting turned on while unwound
        XCTAssertNil(byHand.refusal)
    }

    func testCameraControlPressRefusedWhileUnwound() {
        let spy = ControlsModelTests.Spy(), feels = ControlsModelTests.Feels()
        let m = ControlsModel(camera: spy, feel: feels, reduceMotion: { false })
        spy.onReadback?(CameraReadback(shutter: 1.0 / 60, iso: 100, aperture: 1.78, lensPosition: 0.5, kelvin: 5500, meterOffset: 0, isLocked: false))
        m.onFire = { .saved(frame: 1) }
        let w = Winder(auto: false)
        m.shootingRefusal = w.guarding { nil }
        m.lensRested(); m.lensLifted(fired: true)          // wound: the first shot is taken
        XCTAssertEqual(m.shots, 1)
        w.fired()
        m.lensRested(); m.lensLifted(fired: true)          // the Camera Control button's press and lift
        XCTAssertEqual(m.shots, 1)
        XCTAssertEqual(m.lensIsRefusing, "Wind on first.")
        _ = w.wind(progress: 1)
        m.lensRested(); m.lensLifted(fired: true)
        XCTAssertEqual(m.shots, 2)
    }

    func testTheScreensOwnRefusalComesFirst() {
        let w = Winder(auto: false)
        w.fired()
        XCTAssertEqual(w.guarding { "Storage is full." }(), "Storage is full.")
        XCTAssertEqual(w.guarding { nil }(), "Wind on first.")
    }
}
