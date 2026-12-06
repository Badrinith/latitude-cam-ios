import XCTest
@testable import LatitudeKit

final class ToneCurveTests: XCTestCase {
    func testIdentityPointsGiveIdentity() {
        let l = ToneCurve.lut(ToneCurves.identity)
        XCTAssertEqual(l.count, 256)
        for i in 0..<256 { XCTAssertEqual(l[i], Float(i) / 255, accuracy: 1e-6) }
    }
    func testTheCurvePassesThroughItsPoints() {
        XCTAssertEqual(ToneCurve.lut([0, 0.3, 0.5, 0.7, 1], size: 257)[64], 0.3, accuracy: 1e-6)
    }
    func testWildPointsStayInRange() {
        for v in ToneCurve.lut([0, 1, 0, 1, 0]) { XCTAssertTrue((0...1).contains(v), "\(v)") }
    }
    func testChannelCurveFollowsTheMaster() {
        let master: [Double] = [0, 0.35, 0.6, 0.85, 1], green: [Double] = [0, 0.1, 0.3, 0.6, 1]
        let c = ToneCurves(all: master, red: ToneCurves.identity, green: green, blue: ToneCurves.identity)
        let combined = ToneCurve.combined(c), m = ToneCurve.lut(master), g = ToneCurve.lut(green)
        XCTAssertEqual(combined.count, 256)
        for i in 0..<256 {
            XCTAssertEqual(combined[i].x, m[i], accuracy: 1e-5)
            // green(master(x)), read from the 256-entry table with linear interpolation
            let p = m[i] * 255, lo = Int(p), hi = min(lo + 1, 255), expected = g[lo] + (g[hi] - g[lo]) * (p - Float(lo))
            XCTAssertEqual(combined[i].y, expected, accuracy: 1e-5)
        }
    }
}
