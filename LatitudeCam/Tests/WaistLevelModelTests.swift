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
    var longestSeconds = Double.infinity
    var recommendedStops: [Float] { isVariable ? [1.48, 2.8, 4.0] : [] }
    func supports(aperture: Float?, duration: CMTime?, iso: Float) -> Bool {
        (isVariable || aperture == nil) && (duration.map { $0.seconds <= longestSeconds } ?? true)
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

    private func model(_ roll: Roll? = nil, variable: Bool = false,
                       readout: ExposureReadout? = nil) -> WaistLevelModel {
        let store = RollStore(defaults: defaults)
        if let roll { store.load(roll) }
        let m = WaistLevelModel(rolls: store, readout: readout)
        m.capability = FakeCapability(isVariable: variable)
        m.events.sink { [unowned self] in self.events.append($0) }.store(in: &bag)
        return m
    }

    private func fire(_ m: WaistLevelModel, captured: Bool = true) {
        m.pressDown()
        m.release { captured }
    }

    func testReleaseIsDeadUntilWound() {
        let m = model()
        fire(m)
        XCTAssertEqual(m.roll.shot, 1)
        events = []
        fire(m)
        XCTAssertEqual(events, [.halfPress, .shutterLocked])
        XCTAssertEqual(m.roll.shot, 1)
    }

    func testFailedCaptureLeavesTheRollAlone() {
        let m = model()
        fire(m, captured: false)
        XCTAssertEqual(events, [.halfPress, .shutterLocked])
        XCTAssertEqual(m.roll.shot, 0)
        XCTAssertTrue(m.roll.cocked)
    }

    func testCancelDoesNotFire() {
        let m = model()
        m.pressDown()
        m.cancelRelease()
        XCTAssertFalse(m.halfPressed)
        XCTAssertEqual(m.roll.shot, 0)
        XCTAssertEqual(events, [.halfPress])
    }

    /// AE on A and AF hold from the half-press through the fire, and let go
    /// when the next frame is wound on.
    func testLockHoldsUntilTheWind() {
        let readout = ExposureReadout()
        readout.ingest(exposureDuration: 1.0 / 125, lensPosition: 0.4)
        let settled = expectation(description: "readout published")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { settled.fulfill() }
        wait(for: [settled], timeout: 2)
        let m = model(readout: readout)
        func current() -> RenderSettings { m.renderSettings(base: RenderSettings()) }

        XCTAssertNil(current().exposureRequest?.duration)
        m.pressDown()
        XCTAssertEqual(current().exposureRequest?.duration?.seconds ?? 0, 1.0 / 125, accuracy: 1e-6)
        XCTAssertFalse(current().autoFocus)
        XCTAssertEqual(current().lensPosition, 0.4, accuracy: 1e-6)
        XCTAssertEqual(m.shutterDenominator, 125)
        m.release { true }
        XCTAssertEqual(current().exposureRequest?.duration?.seconds ?? 0, 1.0 / 125, accuracy: 1e-6)
        XCTAssertFalse(current().autoFocus)
        m.turnCrank(byDegrees: 360)
        XCTAssertTrue(m.roll.cocked)
        XCTAssertNil(current().exposureRequest?.duration)
        XCTAssertTrue(current().autoFocus)
    }

    /// No wind follows the last frame or a rewind, so those let the lock go.
    func testLockLetsGoAtRollEndAndRewind() {
        let readout = ExposureReadout()
        readout.ingest(exposureDuration: 1.0 / 125, lensPosition: 0.4)
        let settled = expectation(description: "readout published")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { settled.fulfill() }
        wait(for: [settled], timeout: 2)
        let m = model(readout: readout)
        func locked() -> Bool { !m.renderSettings(base: RenderSettings()).autoFocus }

        for _ in 0..<(m.roll.length - 1) { fire(m); m.turnCrank(byDegrees: 360) }
        fire(m)
        XCTAssertTrue(m.roll.isFinished)
        XCTAssertFalse(locked())

        m.pressDown()   // dead release on a finished roll still half-presses
        m.turnRewind(byDegrees: 720)
        XCTAssertFalse(locked())
    }

    func testRealCapabilitySnapsAnUnlandableShutter() {
        let m = model()
        m.turnShutter(by: 1)
        XCTAssertEqual(m.shutter, .speed(denominator: 1))
        m.capability = FakeCapability(isVariable: false, longestSeconds: 1.0 / 30)
        XCTAssertEqual(m.shutter, .speed(denominator: 30))
        XCTAssertEqual(m.shutterDenominator, 30)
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
        var base = RenderSettings()
        base.ev = 1
        base.focusPeaking = true
        base.metering = "SPOT"
        base.pointOfInterest = CGPoint(x: 0.1, y: 0.9)
        base.zoomFactor = 3
        // On a virtual device zoom 1.0 is the ultra-wide; the main camera sits
        // wherever the camera reports its wide lens.
        let s = m.renderSettings(base: base, wideZoom: 2)
        XCTAssertEqual(s.ev, 0)
        XCTAssertFalse(s.focusPeaking)
        XCTAssertEqual(s.metering, "MATRIX")
        XCTAssertEqual(s.pointOfInterest, CGPoint(x: 0.5, y: 0.5))
        XCTAssertEqual(s.zoomFactor, 2)
        XCTAssertEqual(m.renderSettings(base: base).zoomFactor, 1, "no lens list yet")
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

    func testRewindJitterNeverAddsUp() {
        let m = model()
        let first = m.roll.id
        for _ in 0..<10 {
            m.turnRewind(byDegrees: 60)
            m.turnRewind(byDegrees: -60)
            m.endRewind()
        }
        for _ in 0..<13 {   // 780° in all, but never 720° in one gesture
            m.turnRewind(byDegrees: 60)
            m.endRewind()
        }
        XCTAssertFalse(events.contains(.rewindDone))
        XCTAssertEqual(m.roll.id, first)
    }

    // MARK: Entry points for the camera styles

    func testSetShutterSnapsToLandable() {
        let m = model()
        m.capability = FakeCapability(isVariable: false, longestSeconds: 1.0 / 30)
        m.setShutter(index: 1)   // 1 s is not landable
        XCTAssertEqual(m.shutter, .speed(denominator: 30))
    }

    func testSetShutterSameIndexIsSilent() {
        let m = model()
        m.setShutter(index: m.shutterIndex)
        XCTAssertEqual(events, [])
    }

    func testSetApertureSnapsAndIsSilentWhenUnchanged() {
        let m = model(variable: true)
        events = []
        m.setAperture(index: m.apertureIndex)
        XCTAssertEqual(events, [])
        m.setAperture(index: 99)
        XCTAssertEqual(m.apertureIndex, m.landableApertureIndices.last)
        XCTAssertEqual(events, [.wheelDetent])
    }

    func testTurnPastEndEmitsEndStop() {
        let m = model()
        m.turnShutter(by: -1)   // starts at A, index 0
        XCTAssertEqual(events, [.endStop])
    }

    func testSetFocusEvents() {
        let m = model()
        m.setFocus(.m3)
        XCTAssertEqual(events, [.afDetent])
        m.setFocus(.m0_9)
        XCTAssertEqual(events.last, .focusEndStop)
        m.setFocus(.m5)
        XCTAssertEqual(events.last, .focusTexture)
        m.setFocus(.auto)
        XCTAssertEqual(events.last, .afDetent)
        XCTAssertEqual(m.focus, .auto)
    }

    func testFocusStopNearest() {
        let m = model()
        m.setFocus(.m5)
        XCTAssertEqual(m.focusStop, .m5)
    }

    func testAbandonWindResetsPartialTurn() {
        let m = model()
        fire(m)
        m.turnCrank(byDegrees: 100)
        m.abandonWind()
        XCTAssertEqual(m.crankAngle, 0)
        XCTAssertEqual(events.last, .windAbandoned)
        m.turnCrank(byDegrees: 300)
        XCTAssertFalse(m.roll.cocked)   // progress really was discarded
    }

    func testAbandonWindAfterRefusalIsSilent() {
        let m = model()
        m.abandonWind()   // still cocked
        XCTAssertEqual(events, [])
    }

    func testStyleSwitchCancelsGestures() {
        let m = model(); fire(m); m.turnCrank(byDegrees: 100); m.pressDown(); m.setLoupe(true)
        m.interruptGestures()
        XCTAssertFalse(m.halfPressed); XCTAssertEqual(m.crankAngle, 0); XCTAssertFalse(m.loupe)
        XCTAssertEqual(m.roll.shot, 1)            // nothing fired
    }

    func testFilmChangesOnlyWhileTheRollIsBlank() {
        let m = model()
        let first = m.roll.stockID
        XCTAssertTrue(m.changeStock(by: 1))
        XCTAssertNotEqual(m.roll.stockID, first)
        XCTAssertEqual(m.roll.shot, 0)
        XCTAssertTrue(m.changeStock(by: -1))
        XCTAssertEqual(m.roll.stockID, first)
        fire(m)
        events = []
        XCTAssertFalse(m.changeStock(by: 1))
        XCTAssertEqual(m.roll.stockID, first)
        XCTAssertEqual(events, [.endStop])
    }
}
