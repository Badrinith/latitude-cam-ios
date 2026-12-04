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
}
