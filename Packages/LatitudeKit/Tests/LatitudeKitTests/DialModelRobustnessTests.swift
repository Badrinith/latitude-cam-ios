import XCTest
@testable import LatitudeKit

final class DialModelRobustnessTests: XCTestCase {
    private func model() -> DialModel {
        DialModel(ladders: [.shutter: .shutter(fastest: 1.0 / 8000, slowest: 1.0 / 30), .iso: .iso(lowest: 32, highest: 6400),
                            .aperture: .aperture(stops: [1.8, 2.8, 4, 5.6]), .focus: .focus, .whiteBalance: .whiteBalance(coolest: 2000, warmest: 10000)])
    }
    private func coast(_ m: inout DialModel, frames: Int) -> [ControlFeel] {
        var feels: [ControlFeel] = []
        for _ in 0..<frames { feels += m.coast(seconds: 1.0 / 60) }
        return feels
    }

    // 1
    func testACoastStopsWhenTheLadderBecomesFixed() {
        var m = model(); _ = m.light(.aperture); _ = m.beginDrag(); _ = m.drag(byDegrees: 6)
        _ = m.endDrag(velocity: 900, reduceMotion: false); XCTAssertTrue(m.isCoasting)
        _ = m.coast(seconds: 1.0 / 60)
        XCTAssertEqual(m.setLadder(.aperture(stops: [1.8])), [])
        let feels = coast(&m, frames: 100)
        XCTAssertFalse(m.isCoasting); XCTAssertLessThanOrEqual(feels.filter { $0 == .wall }.count, 1); XCTAssertEqual(m.turn, 0)
    }

    // 2
    func testReversingFromDeepInAnEndMovesWithinAStopPastTheClamp() {
        var m = model(); _ = m.beginDrag()
        _ = m.drag(byDegrees: -10); _ = m.drag(byDegrees: -100)
        let clamp = 3.0 / 0.22
        XCTAssertEqual(m.drag(byDegrees: clamp + 6), [.fullStop]); XCTAssertEqual(m.stop.label, "1/30")
    }

    // 3
    func testStepStopsACoast() {
        var m = model(); _ = m.beginDrag(); _ = m.drag(byDegrees: 6)
        _ = m.endDrag(velocity: 900, reduceMotion: false); _ = m.coast(seconds: 1.0 / 60)
        let before = m.index[.shutter]!
        _ = m.step(1)
        XCTAssertFalse(m.isCoasting); XCTAssertEqual(m.turn, 0)
        XCTAssertEqual(coast(&m, frames: 60), []); XCTAssertEqual(m.index[.shutter], before + 1)
    }

    // 4
    func testARefusalIsSaidOnlyWhenTheStopChanges() {
        var m = model(); _ = m.light(.iso)
        XCTAssertEqual(m.setAllowed([], for: .iso), []); XCTAssertEqual(m.stop.label, "A")
        _ = m.setAllowed(nil, for: .iso); _ = m.step(5); XCTAssertEqual(m.stop.label, "80")
        XCTAssertEqual(m.setAllowed([0, 1, 2], for: .iso), [.refused])
        XCTAssertEqual(m.setAllowed([0, 1, 2], for: .iso), [])
    }

    // 5
    func testANewLadderClearsTheAllowedStops() {
        var m = model(); _ = m.setAllowed([0], for: .iso)
        _ = m.setLadder(.iso(lowest: 50, highest: 3200)); XCTAssertNil(m.allowed[.iso])
    }

    // 6
    func testAFlickAwayFromAnEndCoastsAndAPushIntoItSettles() {
        var m = model(); _ = m.beginDrag(); _ = m.drag(byDegrees: -10)
        XCTAssertEqual(m.endDrag(velocity: 900, reduceMotion: false), []); XCTAssertTrue(m.isCoasting); XCTAssertEqual(m.turn, 0)
        let first = m.coast(seconds: 1.0 / 60)
        XCTAssertFalse(first.contains(.wall)); XCTAssertGreaterThan(m.turn + Double(m.index[.shutter]!) * 6, 0)
        var p = model(); _ = p.beginDrag(); _ = p.drag(byDegrees: -10)
        XCTAssertEqual(p.endDrag(velocity: -900, reduceMotion: false), []); XCTAssertFalse(p.isCoasting); XCTAssertEqual(p.turn, 0)
    }

    // 7
    func testLightingAnotherKeyMidDragEndsTheDrag() {
        var m = model(); _ = m.beginDrag(); _ = m.drag(byDegrees: 6)
        XCTAssertEqual(m.light(.iso), [.keyClick])
        XCTAssertEqual(m.endDrag(velocity: 900, reduceMotion: false), []); XCTAssertFalse(m.isCoasting)
        XCTAssertEqual(m.stop.label, "A"); XCTAssertEqual(m.stop(for: .shutter).label, "1/30")
    }

    // 8
    func testJitterAtTheEndGivesOneWall() {
        var m = model(); _ = m.beginDrag()
        var feels: [ControlFeel] = []
        for _ in 0..<10 { feels += m.drag(byDegrees: -0.5); feels += m.drag(byDegrees: 0.5); feels += m.drag(byDegrees: 0.5); feels += m.drag(byDegrees: -0.5) }
        XCTAssertEqual(feels, [.wall])
        feels = m.drag(byDegrees: 3.5) + m.drag(byDegrees: -4)        // half a stop away, then back into the end
        XCTAssertEqual(feels, [.wall])
    }

    // 11
    func testNonFiniteInputsDoNothing() {
        var m = model(); _ = m.beginDrag()
        for x in [Double.nan, .infinity, -.infinity] { XCTAssertEqual(m.drag(byDegrees: x), []) }
        XCTAssertEqual(m.stop.label, "A"); XCTAssertEqual(m.turn, 0)
        _ = m.drag(byDegrees: 6)
        XCTAssertEqual(m.endDrag(velocity: .nan, reduceMotion: false), []); XCTAssertFalse(m.isCoasting)
        _ = m.beginDrag(); _ = m.endDrag(velocity: 900, reduceMotion: false)
        for x in [Double.nan, .infinity, -.infinity] { _ = m.coast(seconds: x) }
        XCTAssertTrue(m.position(of: .shutter).isFinite); XCTAssertTrue(m.turn.isFinite)
    }

    func testAnEmptyOrMissingLadderNeverMoves() {
        var m = DialModel(ladders: [.aperture: .aperture(stops: [])], lit: .aperture)
        XCTAssertEqual(m.stop.label, ""); _ = m.beginDrag()
        XCTAssertEqual(m.drag(byDegrees: 30), [.wall]); XCTAssertEqual(m.step(2), [.wall])
        XCTAssertEqual(m.endDrag(velocity: 900, reduceMotion: false), []); XCTAssertFalse(m.isCoasting); XCTAssertEqual(m.position(of: m.lit), 0)
        XCTAssertEqual(m.light(.focus), [.keyClick]); XCTAssertEqual(m.stop.label, "")
        _ = m.beginDrag(); XCTAssertEqual(m.drag(byDegrees: 30), [.wall]); XCTAssertEqual(m.position(of: m.lit), 0)
        XCTAssertEqual(m.setAllowed([3], for: .focus), [])
    }

    func testAShrinkingLadderKeepsEveryIndexInRange() {
        var m = model()
        for key in ControlKey.allCases { _ = m.light(key); _ = m.step(100) }
        _ = m.setLadder(.shutter(fastest: 1.0 / 250, slowest: 1.0 / 60))
        _ = m.setLadder(.iso(lowest: 100, highest: 200))
        _ = m.setLadder(.aperture(stops: [2.8]))
        _ = m.setLadder(.whiteBalance(coolest: 5000, warmest: 5200))
        _ = m.setLadder(.aperture(stops: []))
        for (key, ladder) in m.ladders where !ladder.stops.isEmpty {
            XCTAssertTrue(ladder.stops.indices.contains(m.index[key]!), "\(key)")
        }
    }
}
