import XCTest
@testable import LatitudeKit

final class DialFaceTests: XCTestCase {
    let up = -Double.pi / 2
    func testTheCurrentStopSitsOnTheIndexAndIsSelected() {
        let l = Ladder.shutter(fastest: 1.0 / 8000, slowest: 1.0 / 30)
        let t = DialFace.ticks(ladder: l, rotation: -(4 * 6), index: up, shape: .half)      // on 1/60
        let sel = t.filter(\.isSelected); XCTAssertEqual(sel.count, 1)
        XCTAssertEqual(sel[0].angle, up, accuracy: 1e-9); XCTAssertEqual(sel[0].label, "1/60"); XCTAssertEqual(sel[0].fade, 1, accuracy: 1e-9)
    }
    func testOnlyTheVisibleArcIsReturnedAndItFades() {
        let l = Ladder.whiteBalance(coolest: 2000, warmest: 10000)
        let t = DialFace.ticks(ladder: l, rotation: -(28 * 4.5), index: up, shape: .half)
        XCTAssertTrue(t.allSatisfy { abs($0.angle - up) <= 78 * .pi / 180 + 1e-9 })
        XCTAssertEqual(t.count, 35)                                                         // 17 either side at 4.5 degrees, plus the centre
        XCTAssertLessThan(t.first!.fade, 0.1); XCTAssertGreaterThan(t[17].fade, 0.99)
        XCTAssertEqual(DialFace.ticks(ladder: l, rotation: -(28 * 4.5), index: up, shape: .quarter).count, 17)
    }
    func testNumeralsOnlyOnWholeStopsAndNotCrowdingTheIndex() {
        let l = Ladder.shutter(fastest: 1.0 / 8000, slowest: 1.0 / 30)
        let t = DialFace.ticks(ladder: l, rotation: -(5 * 6), index: up, shape: .half)      // on 1/80, between 1/60 and 1/125
        XCTAssertNil(t.first { abs($0.angle - (up - 6 * .pi / 180)) < 1e-9 }!.label)        // 1/60 is 6 degrees away: hidden
        XCTAssertEqual(t.first { abs($0.angle - (up + 12 * .pi / 180)) < 1e-9 }!.label, nil) // 1/125 is 12 degrees away: hidden
        XCTAssertEqual(t.first { abs($0.angle - (up + 30 * .pi / 180)) < 1e-9 }!.label, "1/250")
        XCTAssertTrue(t.filter { !$0.isWhole && !$0.isSelected && $0.label != "A" }.allSatisfy { $0.label == nil })
    }
    func testAFingerBetweenStopsMovesEveryTick() {
        let l = Ladder.iso(lowest: 32, highest: 6400)
        let a = DialFace.ticks(ladder: l, rotation: -(6 * 6), index: up, shape: .half)
        let b = DialFace.ticks(ladder: l, rotation: -(6 * 6 + 3), index: up, shape: .half)
        XCTAssertEqual(b.first { $0.isSelected }!.angle, a.first { $0.isSelected }!.angle - 3 * .pi / 180, accuracy: 1e-9)
    }
    func testAnExactHalfStepSelectsTheStopTheTurnHeadsFor() {
        let l = Ladder.shutter(fastest: 1.0 / 8000, slowest: 1.0 / 30), d = l.degreesPerStop             // resting on stop 4 (1/60)
        let ahead = DialFace.ticks(ladder: l, rotation: -(4 * d + d / 2), index: up, shape: .half, turn: d / 2)
        XCTAssertEqual(ahead.first { $0.isSelected }!.angle, up + d / 2 * .pi / 180, accuracy: 1e-9)   // stop 5, where DialModel settles
        let back = DialFace.ticks(ladder: l, rotation: -(4 * d - d / 2), index: up, shape: .half, turn: -d / 2)
        XCTAssertEqual(back.first { $0.isSelected }!.angle, up - d / 2 * .pi / 180, accuracy: 1e-9)    // stop 3
        XCTAssertEqual(ahead.filter(\.isSelected).count, 1); XCTAssertEqual(back.filter(\.isSelected).count, 1)
    }
    func testAFixedLadderAndAnEmptyOneAreSafe() {
        XCTAssertEqual(DialFace.ticks(ladder: .aperture(stops: [1.78]), rotation: 0, index: up, shape: .half).count, 1)
        XCTAssertTrue(DialFace.ticks(ladder: .aperture(stops: []), rotation: .nan, index: up, shape: .half).isEmpty)
    }
}
