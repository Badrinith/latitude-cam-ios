import XCTest
@testable import LatitudeKit

final class ExposurePlanTests: XCTestCase {
    let duo = ExposureAbilities(canLockISO: false, canSetShutterWithAutoISO: true, hasVariableAperture: true)
    let phone = ExposureAbilities(canLockISO: true, canSetShutterWithAutoISO: false, hasVariableAperture: false)
    func testEverythingAutomatic() {
        let p = ExposurePlan.resolve(shutter: nil, iso: nil, aperture: nil, abilities: phone)
        XCTAssertEqual(p.command, .automatic); XCTAssertEqual(p.marks, [.shutter: .auto, .iso: .auto, .aperture: .fixed])
    }
    func testTheDuoRefusesALockedISOAndSaysAuto() {
        let p = ExposurePlan.resolve(shutter: 1.0 / 125, iso: 400, aperture: nil, abilities: duo)
        XCTAssertEqual(p.command, .manual(shutter: 1.0 / 125, iso: nil, aperture: nil))
        XCTAssertEqual(p.marks, [.shutter: .none, .iso: .auto, .aperture: .auto])
    }
    func testTheDuoWithOnlyISOAskedStaysAutomatic() {
        XCTAssertEqual(ExposurePlan.resolve(shutter: nil, iso: 400, aperture: nil, abilities: duo).command, .automatic)
    }
    func testAPhoneWithASetShutterHoldsItsISO() {
        let p = ExposurePlan.resolve(shutter: 1.0 / 250, iso: nil, aperture: nil, abilities: phone)
        XCTAssertEqual(p.command, .manual(shutter: 1.0 / 250, iso: nil, aperture: nil)); XCTAssertEqual(p.marks[.iso], .held); XCTAssertEqual(p.marks[.shutter], KeyMark.none)
    }
    func testAPhoneWithASetISOHoldsItsShutter() {
        let p = ExposurePlan.resolve(shutter: nil, iso: 800, aperture: nil, abilities: phone)
        XCTAssertEqual(p.command, .manual(shutter: nil, iso: 800, aperture: nil)); XCTAssertEqual(p.marks[.shutter], .held); XCTAssertEqual(p.marks[.iso], KeyMark.none)
    }
    func testBothSetIsFullyManual() {
        let p = ExposurePlan.resolve(shutter: 1.0 / 60, iso: 100, aperture: 4, abilities: phone)
        XCTAssertEqual(p.command, .manual(shutter: 1.0 / 60, iso: 100, aperture: nil)); XCTAssertEqual(p.marks, [.shutter: .none, .iso: .none, .aperture: .fixed])
    }
    func testASetApertureOnAVariableLens() {
        let p = ExposurePlan.resolve(shutter: nil, iso: nil, aperture: 2.8, abilities: duo)
        XCTAssertEqual(p.command, .manual(shutter: nil, iso: nil, aperture: 2.8)); XCTAssertEqual(p.marks, [.shutter: .auto, .iso: .auto, .aperture: .none])
    }
}
