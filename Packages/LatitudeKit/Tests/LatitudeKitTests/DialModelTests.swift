import XCTest
@testable import LatitudeKit

final class DialModelTests: XCTestCase {
    private func model() -> DialModel {
        DialModel(ladders: [.shutter: .shutter(fastest: 1.0 / 8000, slowest: 1.0 / 30), .iso: .iso(lowest: 32, highest: 6400),
                            .aperture: .aperture(stops: [1.78]), .focus: .focus, .whiteBalance: .whiteBalance(coolest: 2000, warmest: 10000)])
    }
    func testEveryKeyStartsOnAuto() {
        let m = model()
        XCTAssertEqual(m.lit, .shutter); XCTAssertEqual(m.stop.label, "A")
        XCTAssertEqual(m.stop(for: .focus).label, "AF"); XCTAssertEqual(m.stop(for: .whiteBalance).label, "A"); XCTAssertEqual(m.stop(for: .aperture).label, "ƒ1.8")
    }
    func testDraggingOneStopTicksAndTwoWholeStopsFeelFirmer() {
        var m = model(); _ = m.beginDrag()
        XCTAssertEqual(m.drag(byDegrees: 6), [.fullStop]); XCTAssertEqual(m.stop.label, "1/30")       // 1/30 is a whole stop
        XCTAssertEqual(m.drag(byDegrees: 6), [.tick]); XCTAssertEqual(m.stop.label, "1/40")
        XCTAssertEqual(m.drag(byDegrees: 12), [.tick, .fullStop]); XCTAssertEqual(m.stop.label, "1/60")
        XCTAssertEqual(m.drag(byDegrees: 2), []); XCTAssertEqual(m.turn, 2, accuracy: 1e-9)
        XCTAssertEqual(m.rotation, -(4 * 6 + 2), accuracy: 1e-9)
    }
    func testComingBackToAutoGivesTheAutoFeel() {
        var m = model(); _ = m.beginDrag(); _ = m.drag(byDegrees: 6)
        XCTAssertEqual(m.drag(byDegrees: -6), [.autoStop]); XCTAssertEqual(m.stop.label, "A")
    }
    func testTheEndIsAWallFeltOnceAndTheTurnIsResisted() {
        var m = model(); _ = m.beginDrag()
        XCTAssertEqual(m.drag(byDegrees: -10), [.wall]); XCTAssertEqual(m.stop.label, "A")
        XCTAssertEqual(m.turn, -2.2, accuracy: 1e-9)
        XCTAssertEqual(m.drag(byDegrees: -100), []); XCTAssertGreaterThanOrEqual(m.turn, -3.0001)
        XCTAssertEqual(m.endDrag(velocity: 0, reduceMotion: false), []); XCTAssertEqual(m.turn, 0)
    }
    func testAFixedLensDoesNotTurn() {
        var m = model(); XCTAssertEqual(m.light(.aperture), [.keyClick]); _ = m.beginDrag()
        XCTAssertEqual(m.drag(byDegrees: 30), [.wall]); XCTAssertEqual(m.stop.label, "ƒ1.8"); XCTAssertEqual(m.drag(byDegrees: 30), [])
    }
    func testLightingTheLitKeyDoesNothing() { var m = model(); XCTAssertEqual(m.light(.shutter), []) }
    func testStopsTheCameraRefusesAreSkipped() {
        var m = model(); _ = m.light(.iso)
        XCTAssertEqual(m.setAllowed([0], for: .iso), [])                    // this camera takes only automatic ISO
        _ = m.beginDrag(); XCTAssertEqual(m.drag(byDegrees: 40), [.wall]); XCTAssertEqual(m.stop.label, "A")
    }
    func testAValueThatBecomesRefusedFallsBackToAutoAndSaysSo() {
        var m = model(); _ = m.light(.iso); _ = m.step(5); XCTAssertEqual(m.stop.label, "80")
        XCTAssertEqual(m.setAllowed([0, 1, 2], for: .iso), [.refused]); XCTAssertEqual(m.stop.label, "A")
    }
    func testASlowReleaseSettlesOnTheNearestStop() {
        var m = model(); _ = m.beginDrag(); _ = m.drag(byDegrees: 4)       // two thirds of the way to 1/30
        XCTAssertEqual(m.endDrag(velocity: 50, reduceMotion: false), [.fullStop]); XCTAssertEqual(m.stop.label, "1/30"); XCTAssertFalse(m.isCoasting)
    }
    func testAFlickKeepsTurningThenStopsAndReduceMotionNeverCoasts() {
        var m = model(); _ = m.beginDrag(); _ = m.drag(byDegrees: 6)
        XCTAssertEqual(m.endDrag(velocity: 900, reduceMotion: false), []); XCTAssertTrue(m.isCoasting)
        var feels: [ControlFeel] = []; var frames = 0
        while m.isCoasting && frames < 2000 { feels += m.coast(seconds: 1.0 / 60); frames += 1 }
        XCTAssertFalse(m.isCoasting); XCTAssertGreaterThan(feels.count, 3); XCTAssertEqual(m.turn, 0)
        var r = model(); _ = r.beginDrag(); _ = r.drag(byDegrees: 6)
        _ = r.endDrag(velocity: 900, reduceMotion: true); XCTAssertFalse(r.isCoasting)
    }
    func testAFlickIntoTheEndStopsWithAWall() {
        var m = model(); _ = m.beginDrag(); _ = m.drag(byDegrees: 6 * 24)
        _ = m.endDrag(velocity: 3000, reduceMotion: false)
        var feels: [ControlFeel] = []; var frames = 0
        while m.isCoasting && frames < 2000 { feels += m.coast(seconds: 1.0 / 60); frames += 1 }
        XCTAssertEqual(m.stop.label, "1/8000"); XCTAssertEqual(feels.last, .wall)
    }
    func testStepMovesWholeStopsAndClampsAtTheEnds() {
        var m = model()
        XCTAssertEqual(m.step(1), [.fullStop]); XCTAssertEqual(m.step(-5), [.autoStop, .wall]); XCTAssertEqual(m.stop.label, "A")
    }
    func testCancelMidDragLeavesTheValueAndIsSilent() {
        var m = model(); _ = m.beginDrag(); _ = m.drag(byDegrees: 8)
        XCTAssertEqual(m.cancel(), []); XCTAssertEqual(m.stop.label, "1/30"); XCTAssertEqual(m.turn, 0); XCTAssertFalse(m.isCoasting)
    }
    func testANewLadderKeepsTheNearestValue() {
        var m = model(); _ = m.step(4); XCTAssertEqual(m.stop.label, "1/60")
        XCTAssertEqual(m.setLadder(.shutter(fastest: 1.0 / 2000, slowest: 1.0 / 50)), []); XCTAssertEqual(m.stop.label, "1/60")
        XCTAssertEqual(m.setLadder(.shutter(fastest: 1.0 / 2000, slowest: 1.0 / 125)), []); XCTAssertEqual(m.stop.label, "1/125")
    }
}
