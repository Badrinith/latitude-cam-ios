import XCTest
import simd
@testable import LatitudeKit

final class WhiteBalanceTests: XCTestCase {
    private let grey = SIMD3<Float>(repeating: 0.18)
    private func shot(_ k: Double) -> WhitePoint { WhitePoint(xy: WhiteBalance.locus(k), kelvin: k) }

    func testAsShotIsIdentity() {
        let s = shot(5000)
        XCTAssertEqual(WhiteBalance.matrix(asShot: s, temperature: nil, tint: 0), matrix_identity_float3x3)
        let m = WhiteBalance.matrix(asShot: s, temperature: 5000, tint: 0)
        for c in 0..<3 { for r in 0..<3 { XCTAssertEqual(m[c][r], matrix_identity_float3x3[c][r], accuracy: 1e-6) } }
    }
    func testHigherKelvinWarms() {
        let s = shot(5000)
        let warm = WhiteBalance.matrix(asShot: s, temperature: 6500, tint: 0) * grey
        XCTAssertGreaterThanOrEqual(warm.x, 1.1 * warm.z)
        let cool = WhiteBalance.matrix(asShot: s, temperature: 3200, tint: 0) * grey
        XCTAssertGreaterThanOrEqual(cool.z, 1.1 * cool.x)
    }
    func testGreyKeepsItsBrightness() {
        for k in [2500.0, 4000, 9000] {
            let g = WhiteBalance.matrix(asShot: .d65, temperature: k, tint: 0) * grey
            XCTAssertEqual(0.2290 * g.x + 0.6917 * g.y + 0.0793 * g.z, 0.18, accuracy: 0.18 * 0.02, "\(k) K")
        }
    }
    func testPositiveTintIsMagenta() {
        let s = shot(5000)
        let m = WhiteBalance.matrix(asShot: s, temperature: nil, tint: 1) * grey
        XCTAssertLessThan(m.y, m.x); XCTAssertLessThan(m.y, m.z)
        let g = WhiteBalance.matrix(asShot: s, temperature: nil, tint: -1) * grey
        XCTAssertGreaterThan(g.y, g.x); XCTAssertGreaterThan(g.y, g.z)
    }
    func testLocusPassesThroughIlluminantA() {
        let a = WhiteBalance.locus(2856)
        XCTAssertEqual(a.x, 0.4476, accuracy: 0.002); XCTAssertEqual(a.y, 0.4074, accuracy: 0.002)
    }
    func testFixtureHasAnAsShotWhite() throws {
        let w = try RawDecoder(gpu: try .shared()).asShot(try fixture("sensor.dng"))
        XCTAssertTrue((2000...12000).contains(w.kelvin))
        let l = WhiteBalance.locus(w.kelvin)
        XCTAssertEqual(w.xy.x, l.x, accuracy: 0.03); XCTAssertEqual(w.xy.y, l.y, accuracy: 0.03)
    }
    func testProcessedFileIsD65() throws {
        let url = try ProcessedNegativeTests.greyHEIF(119, in: try temporaryDirectory())
        XCTAssertEqual(try RawDecoder(gpu: try .shared()).asShot(url), .d65)
    }
    func testADegenerateAsShotWhiteReadsAsD65() {
        let d65 = WhiteBalance.matrix(asShot: .d65, temperature: 8000, tint: 0.3)
        for bad in [WhitePoint(xy: [0.3, 0], kelvin: 5000), WhitePoint(xy: [0.3, 0.00005], kelvin: 5000),
                    WhitePoint(xy: [.nan, 0.33], kelvin: 5000), WhitePoint(xy: [0.31, 0.33], kelvin: .infinity)] {
            XCTAssertEqual(WhiteBalance.matrix(asShot: bad, temperature: 8000, tint: 0.3), d65, "\(bad)")
        }
    }
}
