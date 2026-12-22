import XCTest
@testable import LatitudeKit

final class LadderTests: XCTestCase {
    func testShutterIsThirdStopsFromOneThirtiethWithAutoFirst() {
        let l = Ladder.shutter(fastest: 1.0 / 8000, slowest: 1.0 / 30)
        XCTAssertEqual(l.stops.first?.label, "A"); XCTAssertNil(l.stops.first?.value); XCTAssertEqual(l.autoIndex, 0)
        XCTAssertEqual(l.stops[1].label, "1/30"); XCTAssertEqual(l.stops.last?.label, "1/8000")
        XCTAssertEqual(l.stops.count, 26)
        XCTAssertEqual(l.stops.filter(\.isWhole).map(\.label), ["1/30", "1/60", "1/125", "1/250", "1/500", "1/1000", "1/2000", "1/4000", "1/8000"])
        XCTAssertEqual(l.stops[4].value!, 1.0 / 60, accuracy: 1e-9)
        XCTAssertEqual(l.degreesPerStop, 6)
    }
    func testShutterGoesPastAThirtiethToTheSlowestTheLensAllows() {
        let l = Ladder.shutter(fastest: 1.0 / 8000, slowest: 1.0)
        let labels = l.stops.map(\.label)
        // slowest first (the dial order): auto, the fifteen long stops, then 1/30
        XCTAssertEqual(Array(labels.prefix(17)), ["A", "1\"", "0.8\"", "0.6\"", "1/2", "0.4\"", "1/3", "1/4", "1/5", "1/6", "1/8", "1/10", "1/13", "1/15", "1/20", "1/25", "1/30"])
        XCTAssertEqual(l.stops[1].value, 1.0)
        XCTAssertTrue(l.stops.first { $0.label == "1/15" }!.isWhole)
        XCTAssertTrue(l.stops.first { $0.label == "1/2" }!.isWhole)
        XCTAssertTrue(l.stops.first { $0.label == "1\"" }!.isWhole)
        XCTAssertFalse(l.stops.first { $0.label == "1/13" }!.isWhole)
    }
    func testShutterStopsAtTheLensLimit() {
        let l = Ladder.shutter(fastest: 1.0 / 8000, slowest: 1.0 / 4)
        XCTAssertEqual(l.stops[1].label, "1/4")
    }
    func testShutterIsClippedToTheCamera() {
        let l = Ladder.shutter(fastest: 1.0 / 2000, slowest: 1.0 / 60)
        XCTAssertEqual(l.stops.map(\.label).prefix(2), ["A", "1/60"]); XCTAssertEqual(l.stops.last?.label, "1/2000")
    }
    func testISOIsThirdStopsClipped() {
        let l = Ladder.iso(lowest: 50, highest: 3200)
        XCTAssertEqual(l.stops.map(\.label).prefix(3), ["A", "50", "64"]); XCTAssertEqual(l.stops.last?.label, "3200")
        XCTAssertEqual(l.stops.filter(\.isWhole).map(\.label), ["50", "100", "200", "400", "800", "1600", "3200"])
    }
    func testAFixedLensHasOneStopAndNoAuto() {
        let l = Ladder.aperture(stops: [1.78])
        XCTAssertTrue(l.isFixed); XCTAssertNil(l.autoIndex); XCTAssertEqual(l.stops.map(\.label), ["ƒ1.8"])
    }
    func testAVariableLensGetsAutoThenItsStops() {
        let l = Ladder.aperture(stops: [1.4, 2, 2.8, 4])
        XCTAssertEqual(l.stops.map(\.label), ["A", "ƒ1.4", "ƒ2", "ƒ2.8", "ƒ4"]); XCTAssertEqual(l.autoIndex, 0); XCTAssertFalse(l.isFixed)
    }
    func testFocusEndsInAutofocus() {
        let l = Ladder.focus
        XCTAssertEqual(l.stops.count, 102); XCTAssertEqual(l.stops.first?.label, "Near"); XCTAssertEqual(l.stops[100].label, "Far")
        XCTAssertEqual(l.stops.last?.label, "AF"); XCTAssertEqual(l.autoIndex, 101); XCTAssertEqual(l.stops[50].value!, 0.5, accuracy: 1e-9)
    }
    func testWhiteBalanceIsHundredKelvinStepsWithAutoLast() {
        let l = Ladder.whiteBalance(coolest: 2500, warmest: 9000)
        XCTAssertEqual(l.stops.first?.label, "2500K"); XCTAssertEqual(l.stops[l.stops.count - 2].label, "9000K"); XCTAssertEqual(l.stops.last?.label, "A")
        XCTAssertEqual(l.stops.count, 67)
        XCTAssertEqual(Ladder.whiteBalance(coolest: 3000, warmest: 7000).stops.first?.label, "3000K")
    }
    func testPositionFollowsAValueBetweenStopsAndHoldsAtTheEnds() {
        let s = Ladder.iso(lowest: 32, highest: 6400)
        XCTAssertEqual(s.position(of: 100), 6, accuracy: 1e-6); XCTAssertEqual(s.position(of: 112), 6.51, accuracy: 0.02)
        XCTAssertEqual(s.position(of: 1e9), Double(s.stops.count - 1)); XCTAssertEqual(s.position(of: .nan), 1)
        XCTAssertEqual(Ladder.whiteBalance(coolest: 2500, warmest: 9000).position(of: 5550), 30.5, accuracy: 1e-6)
    }
    func testNearestIgnoresTheAutoStopAndComparesInStops() {
        let s = Ladder.shutter(fastest: 1.0 / 8000, slowest: 1)
        XCTAssertEqual(s.stops[s.index(nearest: 1.0 / 65)].label, "1/60"); XCTAssertEqual(s.stops[s.index(nearest: 5)].label, "1\"")
        XCTAssertEqual(Ladder.iso(lowest: 32, highest: 6400).index(nearest: 110), 6)      // "100"
    }
    func testNonsenseRangesGiveOnlyTheAutoStopAndDoNotCrash() {
        XCTAssertEqual(Ladder.iso(lowest: 9000, highest: 10).stops.map(\.label), ["A"])
        XCTAssertEqual(Ladder.shutter(fastest: .nan, slowest: 0).stops.map(\.label), ["A"])
        XCTAssertEqual(Ladder.aperture(stops: []).stops.count, 0)
    }
    func testApertureStopsAreSortedAndCleaned() {
        XCTAssertEqual(Ladder.aperture(stops: [4, 1.4, .nan, 2.8, 4, -1, 0]).stops.map(\.label), ["A", "ƒ1.4", "ƒ2.8", "ƒ4"])
    }
}
