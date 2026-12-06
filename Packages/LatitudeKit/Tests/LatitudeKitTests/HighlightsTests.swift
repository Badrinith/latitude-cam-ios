import XCTest
import Metal
@testable import LatitudeKit

final class HighlightsTests: XCTestCase {
    /// Steep, so only its last pixel is near its maximum.
    private func ramp(_ n: Int, top: Float = 0.5) -> [Float] { (0..<n).map { Float(pow(Double($0) / Double(n), 40)) * top } }

    func testNoRepeatedMaximumIsNothingLost() {
        let r = ramp(10_000, top: 1)
        XCTAssertEqual(Highlights.lost(red: r, green: r, blue: r), 0)
    }
    func testTwoPercentAtTheRedMaximum() {
        var red = ramp(10_000); for i in 0..<200 { red[i] = 1 }
        XCTAssertEqual(Highlights.lost(red: red, green: ramp(10_000), blue: ramp(10_000)), 0.02, accuracy: 1e-9)
    }
    func testAMaximumHeldByTooFewPixelsIsNotCounted() {
        var red = ramp(10_000); red[0] = 1   // one pixel in 10,000 = 0.01 %
        XCTAssertEqual(Highlights.lost(red: red, green: ramp(10_000), blue: ramp(10_000)), 0)
    }
    func testOverlappingChannelsCountOnce() {
        var red = ramp(10_000), green = ramp(10_000), blue = ramp(10_000)
        for i in 0..<200 { red[i] = 1; green[i] = 1 }
        for i in 100..<300 { blue[i] = 1 }
        XCTAssertEqual(Highlights.lost(red: red, green: green, blue: blue), 0.03, accuracy: 1e-9)   // pixels 0..<30
    }
    func testAnAllBlackImageLosesNothing() {
        let z = [Float](repeating: 0, count: 100)
        XCTAssertEqual(Highlights.lost(red: z, green: z, blue: z), 0)
    }
    func testLostIsReadBackFromATexture() throws {
        let gpu = try GPU.shared(), t = try gpu.texture(width: 10, height: 10)
        var px = [Float16](repeating: 0, count: 400)
        for i in 0..<100 { px[i * 4] = Float16(i < 5 ? 1 : 0.2); px[i * 4 + 1] = 0; px[i * 4 + 2] = 0 }
        t.replace(region: MTLRegionMake2D(0, 0, 10, 10), mipmapLevel: 0, withBytes: px, bytesPerRow: 80)
        XCTAssertEqual(Highlights.lost(of: LinearImage(texture: t, fullSize: CGSize(width: 10, height: 10))), 0.05, accuracy: 1e-9)
    }

    func testLimitIsTheLowerEdgeOfTheBinWhereTheRunningShareReachesLost() {
        var bins = [Double](repeating: 0, count: 20); bins[19] = 0.015; bins[18] = 0.015; bins[5] = 0.97
        XCTAssertEqual(Highlights.limit(bins: bins, lowestStop: -2, binWidth: 0.25, lost: 0.03), -2 + 18 * 0.25)   // 2.5
    }
    func testASolveAboveFourStopsIs4() {
        var bins = [Double](repeating: 0, count: 56); bins[55] = 0.015; bins[54] = 0.015; bins[20] = 0.97
        XCTAssertEqual(Highlights.limit(bins: bins, lowestStop: -8, binWidth: 0.25, lost: 0.03), 4)   // lower edge 5.5
    }
    func testASolveBelowOneStopIs1() {
        var bins = [Double](repeating: 0, count: 56); bins[10] = 1
        XCTAssertEqual(Highlights.limit(bins: bins, lowestStop: -8, binWidth: 0.25, lost: 0.5), 1)
    }
    func testAnEmptyHistogramGivesNoLimit() {
        XCTAssertNil(Highlights.limit(bins: [Double](repeating: 0, count: 56), lowestStop: -8, binWidth: 0.25, lost: 0.03))
    }
    func testNothingLostGivesNoLimit() {
        XCTAssertNil(Highlights.limit(bins: [Double](repeating: 0.01, count: 56), lowestStop: -8, binWidth: 0.25, lost: 0))
        XCTAssertNil(Highlights.limit(bins: [Double](repeating: 0.01, count: 56), lowestStop: -8, binWidth: 0.25, lost: 0.0009))
    }
}
