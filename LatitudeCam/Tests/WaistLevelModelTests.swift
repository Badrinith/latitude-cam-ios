//
//  WaistLevelModelTests.swift
//  LatitudeCam
//
//  The mechanism behind the Waist Level controls: crank, release, wheels,
//  focus and rewind. Events fire only when a value actually changes.
//

import XCTest
import Combine
import CoreMedia
@testable import LatitudeCam

private struct FakeCapability: ApertureCapability {
    let isVariable: Bool
    var recommendedStops: [Float] { isVariable ? [1.48, 2.8, 4.0] : [] }
    func supports(aperture: Float?, duration: CMTime?, iso: Float) -> Bool {
        isVariable || aperture == nil
    }
}

@MainActor
final class WaistLevelModelTests: XCTestCase {
    private var defaults: UserDefaults!
    private var bag: Set<AnyCancellable> = []
    private var events: [MechanismEvent] = []

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "WaistLevelModelTests")!
        defaults.removePersistentDomain(forName: "WaistLevelModelTests")
        events = []
        bag = []
    }

    private func model(_ roll: Roll? = nil, variable: Bool = false) -> WaistLevelModel {
        let store = RollStore(defaults: defaults)
        if let roll { store.load(roll) }
        let m = WaistLevelModel(rolls: store)
        m.capability = FakeCapability(isVariable: variable)
        m.events.sink { [unowned self] in self.events.append($0) }.store(in: &bag)
        return m
    }

    private func fire(_ m: WaistLevelModel) -> Bool {
        m.pressDown()
        return m.release(inside: true)
    }

    func testReleaseIsDeadUntilWound() {
        let m = model()
        XCTAssertTrue(fire(m))
        events = []
        XCTAssertFalse(fire(m))
        XCTAssertEqual(events, [.halfPress, .shutterLocked])
        XCTAssertEqual(m.roll.shot, 1)
    }

    func testCrankWindsOnlyAfterAFullClockwiseTurn() {
        let m = model()
        _ = fire(m)
        events = []
        m.turnCrank(byDegrees: -90)
        XCTAssertEqual(events, [])
        m.turnCrank(byDegrees: 330)
        XCTAssertEqual(events, Array(repeating: .ratchet, count: 11))
        XCTAssertFalse(m.roll.cocked)
        events = []
        m.turnCrank(byDegrees: 30)
        XCTAssertEqual(events, [.crankStop])
        XCTAssertTrue(m.roll.cocked)
        events = []
        m.turnCrank(byDegrees: 90)   // inert while cocked
        XCTAssertEqual(events, [])
    }

    func testWheelOnAutoMeansAperturePriority() {
        let m = model(variable: true)
        m.turnAperture(by: 1)
        XCTAssertEqual(events, [.wheelDetent])
        let r = m.renderSettings(base: RenderSettings()).exposureRequest
        XCTAssertNil(r?.duration)
        XCTAssertEqual(r?.lensAperture, 2.8)
    }

    func testSimulatedApertureNeverReachesDevice() {
        let m = model()
        XCTAssertNil(m.renderSettings(base: RenderSettings()).exposureRequest?.lensAperture)
        XCTAssertFalse(m.renderSettings(base: RenderSettings()).portrait)   // defaults to f/16
        for _ in 0..<5 { m.turnAperture(by: -1) }
        let s = m.renderSettings(base: RenderSettings())
        XCTAssertNil(s.exposureRequest?.lensAperture)
        XCTAssertEqual(s.aperture, 2.8)
        XCTAssertTrue(s.portrait)
        for _ in 0..<5 { m.turnAperture(by: 1) }
        XCTAssertFalse(m.renderSettings(base: RenderSettings()).portrait)
    }

    func testFocusPastInfinitySnapsToAF() {
        let m = model()
        m.turnFocus(byDegrees: -1)            // out of AF
        XCTAssertEqual(m.focus, .manual(1))
        events = []
        m.turnFocus(byDegrees: 20)
        XCTAssertEqual(m.focus, .auto)
        XCTAssertEqual(events, [.afDetent])
        events = []
        m.turnFocus(byDegrees: 30)
        XCTAssertEqual(events, [])
    }

    func testRenderSettingsCarryTheRoll() {
        let ledger = FilmPreset.all.first { $0.id == "ledger" }!
        let m = model(Roll(stock: ledger, push: 0))
        let s = m.renderSettings(base: RenderSettings())
        XCTAssertEqual(s.iso, 500)
        XCTAssertEqual(s.kelvin, 3200)
        XCTAssertTrue(s.lockDaylightWhiteBalance)
        XCTAssertEqual(s.filmID, "ledger")
    }

    func testWaistLevelSavesSquare() {
        XCTAssertEqual(model().renderSettings(base: RenderSettings()).cropHeightOverWidth, 1)
        XCTAssertNil(RenderSettings().cropHeightOverWidth)
    }

    func testCentreCropToSquare() {
        let full = CGRect(x: 0, y: 0, width: 4032, height: 3024)
        XCTAssertEqual(CameraManager.centreCrop(full, heightOverWidth: 1),
                       CGRect(x: 504, y: 0, width: 3024, height: 3024))
        let portrait = CGRect(x: 0, y: 0, width: 3024, height: 4032)
        XCTAssertEqual(CameraManager.centreCrop(portrait, heightOverWidth: 1),
                       CGRect(x: 0, y: 504, width: 3024, height: 3024))
        XCTAssertEqual(CameraManager.centreCrop(full, heightOverWidth: nil), full)
        XCTAssertEqual(CameraManager.centreCrop(full, heightOverWidth: 0), full)
        XCTAssertEqual(CameraManager.centreCrop(full, heightOverWidth: -1), full)
    }

    func testNoRollLoadsNeutral() {
        let m = model()
        XCTAssertEqual(m.roll.stockID, "neutral")
        XCTAssertEqual(m.roll.length, 12)
        XCTAssertEqual(m.rolls.current, m.roll)
    }

    func testRewindNeedsTwoTurns() {
        let m = model()
        _ = fire(m)
        let first = m.roll.id
        events = []
        m.turnRewind(byDegrees: 700)
        XCTAssertFalse(events.contains(.rewindDone))
        XCTAssertEqual(events.filter { $0 == .rewindDrag }.count, 15)
        XCTAssertEqual(m.roll.id, first)
        events = []
        m.turnRewind(byDegrees: 20)
        XCTAssertEqual(events, [.rewindDone])
        XCTAssertEqual(m.rolls.history.first?.id, first)
        XCTAssertNotEqual(m.roll.id, first)
        XCTAssertEqual(m.roll.stockID, "neutral")
    }
}
