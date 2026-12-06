import XCTest
import simd
@testable import LatitudeKit

final class GamutFitTests: XCTestCase {
    func testInsideIsUnchanged() {
        let p = SIMD3<Float>(0.2, 0.5, 0.8)
        XCTAssertEqual(GamutFit.fit(p, luma: GamutFit.srgbLuma, .keepHue), p)
        XCTAssertEqual(GamutFit.fit(p, luma: GamutFit.srgbLuma, .clip), p)
    }
    func testKeepHueBringsChannelsInsideAndKeepsTheirOrder() {
        let q = GamutFit.fit(SIMD3(1.2, 0.5, 0.2), luma: GamutFit.srgbLuma, .keepHue)
        XCTAssertLessThanOrEqual(q.max(), 1.0 + 1e-6)
        XCTAssertGreaterThanOrEqual(q.min(), 0)
        XCTAssertGreaterThan(q.x, q.y); XCTAssertGreaterThan(q.y, q.z)
    }
    func testClipClamps() {
        XCTAssertEqual(GamutFit.fit(SIMD3(1.2, 0.5, -0.1), luma: GamutFit.srgbLuma, .clip), SIMD3(1, 0.5, 0))
    }
    func testPureP3RedIsOutsideSRGB() {
        XCTAssertTrue(GamutFit.outside(GamutFit.p3ToSRGB * SIMD3<Float>(1, 0, 0)))
        XCTAssertFalse(GamutFit.outside(SIMD3(0.5, 1, 0)))
    }
    func testP3WhiteStaysWhite() {
        let w = GamutFit.p3ToSRGB * SIMD3<Float>(1, 1, 1)
        XCTAssertLessThan(simd_length(w - SIMD3(1, 1, 1)), 1e-4)
    }
    func testP3GreenThroughTheMatrixIsExact() {
        let g = GamutFit.p3ToSRGB * SIMD3<Float>(0, 1, 0)
        XCTAssertEqual(g.x, -0.2249404, accuracy: 1e-5); XCTAssertEqual(g.y, 1.0420571, accuracy: 1e-5); XCTAssertEqual(g.z, -0.0786361, accuracy: 1e-5)
    }
    func testKeepHueWithANegativeChannelLandsOnZeroAtTheSameY() {
        let p = SIMD3<Float>(-0.2249, 1.0421, -0.0786), y = simd_dot(p, GamutFit.srgbLuma)
        let q = GamutFit.fit(p, luma: GamutFit.srgbLuma, .keepHue)
        XCTAssertEqual(q.min(), 0, accuracy: 1e-5)
        XCTAssertLessThanOrEqual(q.max(), 1 + 1e-6)
        XCTAssertEqual(simd_dot(q, GamutFit.srgbLuma), y, accuracy: 1e-5)
    }
    func testKeepHueAtTheExtremesOfLuminance() {
        XCTAssertEqual(GamutFit.fit(SIMD3(-0.3, -0.2, -0.1), luma: GamutFit.srgbLuma, .keepHue), .zero)
        XCTAssertEqual(GamutFit.fit(SIMD3(1.3, 1.2, 1.1), luma: GamutFit.srgbLuma, .keepHue), .one)
    }
    func testKeepHueLeavesAnInsidePixelAlone() {
        let p = SIMD3<Float>(0, 0.4, 1)
        XCTAssertEqual(GamutFit.fit(p, luma: GamutFit.p3Luma, .keepHue), p)
    }
    func testTheSRGBEncodeFollowsTheCurveAtTheShadowsAndTheMidtones() {
        var values: [Float] = [0, 0.001, 0.0031308, 0.5, 1], codes = [UInt16](repeating: 0, count: 5)
        Exporter.encodeSRGB(&values, count: 5, into: &codes)
        for (code, want) in zip(codes, [0, 0.01292, 0.04045, 0.735357, 1] as [Double]) {
            XCTAssertEqual(Double(code) / 65535, want, accuracy: 1.0 / 65535)
        }
    }
}
