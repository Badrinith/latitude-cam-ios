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
        XCTAssertEqual(p.command, .manual(shutter: .value(1.0 / 125), iso: .automatic, aperture: .automatic))
        XCTAssertEqual(p.marks, [.shutter: .none, .iso: .auto, .aperture: .auto])
    }
    func testTheDuoWithOnlyISOAskedStaysAutomatic() {
        XCTAssertEqual(ExposurePlan.resolve(shutter: nil, iso: 400, aperture: nil, abilities: duo).command, .automatic)
    }
    func testAPhoneWithASetShutterHoldsItsISO() {
        let p = ExposurePlan.resolve(shutter: 1.0 / 250, iso: nil, aperture: nil, abilities: phone)
        XCTAssertEqual(p.command, .manual(shutter: .value(1.0 / 250), iso: .held, aperture: .held)); XCTAssertEqual(p.marks[.iso], .held); XCTAssertEqual(p.marks[.shutter], KeyMark.none)
    }
    func testAPhoneWithASetISOHoldsItsShutter() {
        let p = ExposurePlan.resolve(shutter: nil, iso: 800, aperture: nil, abilities: phone)
        XCTAssertEqual(p.command, .manual(shutter: .held, iso: .value(800), aperture: .held)); XCTAssertEqual(p.marks[.shutter], .held); XCTAssertEqual(p.marks[.iso], KeyMark.none)
    }
    func testBothSetIsFullyManual() {
        let p = ExposurePlan.resolve(shutter: 1.0 / 60, iso: 100, aperture: 4, abilities: phone)
        XCTAssertEqual(p.command, .manual(shutter: .value(1.0 / 60), iso: .value(100), aperture: .held)); XCTAssertEqual(p.marks, [.shutter: .none, .iso: .none, .aperture: .fixed])
    }
    func testASetApertureOnAVariableLens() {
        let p = ExposurePlan.resolve(shutter: nil, iso: nil, aperture: 2.8, abilities: duo)
        XCTAssertEqual(p.command, .manual(shutter: .automatic, iso: .automatic, aperture: .value(2.8))); XCTAssertEqual(p.marks, [.shutter: .auto, .iso: .auto, .aperture: .none])
    }

    func testACameraThatCannotLockISONeverHoldsIt() {
        let a = ExposureAbilities(canLockISO: false, canSetShutterWithAutoISO: false, hasVariableAperture: false)
        let p = ExposurePlan.resolve(shutter: 1.0 / 125, iso: nil, aperture: nil, abilities: a)
        XCTAssertEqual(p.command, .manual(shutter: .value(1.0 / 125), iso: .automatic, aperture: .held)); XCTAssertEqual(p.marks[.iso], .auto)
    }
    func testAVariableLensPhoneWithOnlyApertureHoldsShutterAndISO() {
        let a = ExposureAbilities(canLockISO: true, canSetShutterWithAutoISO: false, hasVariableAperture: true)
        let p = ExposurePlan.resolve(shutter: nil, iso: nil, aperture: 2, abilities: a)
        XCTAssertEqual(p.command, .manual(shutter: .held, iso: .held, aperture: .value(2)))
        XCTAssertEqual(p.marks, [.shutter: .held, .iso: .held, .aperture: KeyMark.none])
    }
    func testUnusableValuesCountAsAutomatic() {
        for bad in [Double.nan, 0, -1, .infinity] {
            XCTAssertEqual(ExposurePlan.resolve(shutter: bad, iso: bad, aperture: bad, abilities: duo).command, .automatic)
            XCTAssertEqual(ExposurePlan.resolve(shutter: bad, iso: nil, aperture: nil, abilities: phone).command, .automatic)
        }
    }
    func testEveryCombinationKeepsMarksAndCommandInStep() {
        func mark(_ x: ExposureSetting) -> KeyMark { switch x { case .value: return .none; case .automatic: return .auto; case .held: return .held } }
        for bits in 0..<8 {
            let ab = ExposureAbilities(canLockISO: bits & 1 != 0, canSetShutterWithAutoISO: bits & 2 != 0, hasVariableAperture: bits & 4 != 0)
            for s in [nil, 1.0 / 60] as [Double?] { for i in [nil, 400.0] as [Double?] { for a in [nil, 2.8] as [Double?] {
                let p = ExposurePlan.resolve(shutter: s, iso: i, aperture: a, abilities: ab)
                let fixedLens = !ab.hasVariableAperture
                switch p.command {
                case .automatic:
                    XCTAssertEqual(p.marks[.shutter], .auto); XCTAssertEqual(p.marks[.iso], .auto)
                    XCTAssertEqual(p.marks[.aperture], fixedLens ? .fixed : .auto)
                case let .manual(sh, io, ap):
                    XCTAssertEqual(p.marks[.shutter], mark(sh)); XCTAssertEqual(p.marks[.iso], mark(io))
                    XCTAssertEqual(p.marks[.aperture], fixedLens ? .fixed : mark(ap))
                    if fixedLens { XCTAssertEqual(ap, .held) }
                    if !ab.canLockISO { XCTAssertNotEqual(io, .held); if case .value = io { XCTFail("locked ISO") } }
                    if case .value = sh { XCTAssertNotNil(s) }
                    if case .value = io { XCTAssertNotNil(i) }
                }
                if case .automatic = p.command { XCTAssertTrue(a == nil || fixedLens); XCTAssertTrue(s == nil); XCTAssertTrue(i == nil || !ab.canLockISO) }
            } } }
        }
    }
}
