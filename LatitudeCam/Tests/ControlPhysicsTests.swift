import XCTest
@testable import LatitudeCam

final class ControlPhysicsTests: XCTestCase {
    func testRubberBand() {
        XCTAssertEqual(ControlPhysics.rubberBand(-10, lower: 0, upper: 8), -2.2, accuracy: 1e-9)
        XCTAssertEqual(ControlPhysics.rubberBand(4, lower: 0, upper: 8), 4)
        XCTAssertEqual(ControlPhysics.rubberBand(10, lower: 0, upper: 8), 8.44, accuracy: 1e-9)
    }

    func testLanding() { XCTAssertEqual(ControlPhysics.landing(position: 2, velocity: 10), 3.4, accuracy: 1e-9) }

    func testNearestSkipsRefused() {
        XCTAssertEqual(ControlPhysics.nearest(3.4, in: [0, 1, 6, 7]), 1)
        XCTAssertNil(ControlPhysics.nearest(2, in: []))
    }

    func testStepsCountTheCurrentAllowedList() {
        XCTAssertEqual(ControlPhysics.steps(from: 2, to: 4, allowed: [0, 1, 2, 3, 4, 5]), 2)
        let shrunk = [0, 1, 4, 5]   // 2 and 3 refused mid-drag
        XCTAssertEqual(ControlPhysics.steps(from: 2, to: 5, allowed: shrunk), 2)
        XCTAssertEqual(ControlPhysics.steps(from: 4, to: 1, allowed: shrunk), -1)
        XCTAssertEqual(ControlPhysics.steps(from: 3, to: 3, allowed: shrunk), 0)
    }

    func testLeverDegreesClampsThrow() {
        XCTAssertEqual(ControlPhysics.leverDegrees(throwFraction: 1.4), 360)
        XCTAssertEqual(ControlPhysics.leverDegrees(throwFraction: 0.25), 90)
    }

    /// Replays a throw the way the lever does, returning the crank angle it leaves.
    private func throwLever(_ samples: [Double], from crank: Double = 0) -> Double {
        var crank = crank
        for t in samples { crank += ControlPhysics.leverWind(throwFraction: t, crankAngle: crank) }
        return crank
    }

    func testLeverBackAndForthNeverWindsTwice() {
        XCTAssertEqual(throwLever([0.5, 0.3, 0.5, 0.2, 0.5]), 180)
        XCTAssertEqual(ControlPhysics.leverWind(throwFraction: 0.2, crankAngle: 180), 0)
    }

    func testFullThrowReachesExactlyOneTurn() {
        for _ in 0..<1000 {
            let path = (0..<Int.random(in: 1...12)).map { _ in Double.random(in: 0...1) }.sorted() + [1]
            XCTAssertGreaterThanOrEqual(throwLever(path), 360, "\(path)")
        }
        XCTAssertGreaterThanOrEqual(throwLever([0.1, 0.2, 0.3, 0.7, 1]), 360)
    }

    @MainActor func testLeftoverCrankIsAbandonedSoTheThrowIsFull() {
        let defaults = UserDefaults(suiteName: "ControlPhysicsTests")!
        defaults.removePersistentDomain(forName: "ControlPhysicsTests")
        let m = WaistLevelModel(rolls: RollStore(defaults: defaults))
        m.pressDown(); m.release { true }   // uncocked
        m.turnCrank(byDegrees: 180)         // a crank style left half a turn
        let frame = m.roll.shot
        m.abandonWind()                     // what the lever does at grab
        for t in [0.25, 0.5, 0.75, 0.99] { m.turnCrank(byDegrees: ControlPhysics.leverWind(throwFraction: t, crankAngle: m.crankAngle)) }
        XCTAssertFalse(m.roll.cocked, "a partial throw must not wind")
        m.turnCrank(byDegrees: ControlPhysics.leverWind(throwFraction: 1, crankAngle: m.crankAngle))
        XCTAssertTrue(m.roll.cocked)
        XCTAssertEqual(m.roll.shot, frame)
    }

    func testScaleLabelsThinUntilNeighboursClear() {
        let all = ControlPhysics.printedLabels(count: 5, on: 0, pitch: 30, widest: 10, font: 8)
        XCTAssertEqual(all, [true, true, true, true, true])
        let half = ControlPhysics.printedLabels(count: 5, on: 0, pitch: 10, widest: 10, font: 8)
        XCTAssertEqual(half, [true, false, true, false, true])
        let third = ControlPhysics.printedLabels(count: 7, on: 0, pitch: 6, widest: 10, font: 8)
        XCTAssertEqual(third, [true, false, false, true, false, false, true])
        let onOdd = ControlPhysics.printedLabels(count: 5, on: 1, pitch: 10, widest: 10, font: 8)
        XCTAssertEqual(onOdd, [false, true, false, false, true], "the current stop prints; its neighbours make way")
    }
}
