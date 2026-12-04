import XCTest
import Metal
@testable import LatitudeKit

final class MeterTests: XCTestCase {
    private func tex(_ w: Int, _ h: Int, _ value: (Int, Int) -> Float) throws -> MTLTexture {
        let gpu = try GPU.shared(), t = try gpu.texture(width: w, height: h)
        var px = [Float16](repeating: 1, count: w * h * 4)
        for y in 0..<h { for x in 0..<w { let v = Float16(value(x, y)); px[(y*w+x)*4] = v; px[(y*w+x)*4+1] = v; px[(y*w+x)*4+2] = v } }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        return t
    }
    func testAFlatMidGreyFrameIsAllInTheZeroStopBin() throws {
        let r = Meter(gpu: try .shared()).read(try tex(128, 96) { _, _ in 0.18 })
        XCTAssertEqual(r.bins.count, 56)
        XCTAssertEqual(r.bins.reduce(0, +), 1, accuracy: 0.001)
        XCTAssertEqual(r.bins[32], 1, accuracy: 0.001)      // stop 0 is bin (0 - -8) * 4
        XCTAssertEqual(r.lost, 0)
    }
    func testHalfTheFrameOverTheLimitIsHalfLost() throws {
        let r = Meter(gpu: try .shared()).read(try tex(128, 96) { x, _ in x < 64 ? 0.18 : 0.18 * 16 })   // right half is four stops over
        XCTAssertEqual(r.lost, 0.5, accuracy: 0.03)
        XCTAssertEqual(r.bins[32], 0.5, accuracy: 0.03)
    }
    func testBlackAndNegativeGoInTheFirstBinAndVeryBrightInTheLast() throws {
        let m = Meter(gpu: try .shared())
        XCTAssertEqual(m.read(try tex(32, 32) { _, _ in 0 }).bins[0], 1, accuracy: 0.001)
        XCTAssertEqual(m.read(try tex(32, 32) { _, _ in -0.5 }).bins[0], 1, accuracy: 0.001)
        XCTAssertEqual(m.read(try tex(32, 32) { _, _ in 1000 }).bins[55], 1, accuracy: 0.001)
    }
    func testNaNPixelsAreNotCountedAsLight() throws {
        let r = Meter(gpu: try .shared()).read(try tex(32, 32) { x, _ in x == 0 ? .nan : 0.18 })
        XCTAssertFalse(r.bins.contains { $0.isNaN }); XCTAssertEqual(r.bins.reduce(0, +), 1, accuracy: 0.001)
    }
    func testTheCentreReadingIsTheMeanOfTheCentralSquare() throws {
        let w = 120, h = 60, t = try GPU.shared().texture(width: w, height: h)   // short edge 60, so the square is 10 wide
        var px = [Float16](repeating: 0.1, count: w * h * 4)
        for y in 25..<35 { for x in 55..<65 { let i = (y * w + x) * 4; px[i] = 0.8; px[i+1] = 0.1; px[i+2] = 0.1 } }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        let c = try XCTUnwrap(Meter(gpu: try .shared()).read(t).centre)
        XCTAssertEqual(c.x, 0.8, accuracy: 0.01); XCTAssertEqual(c.y, 0.1, accuracy: 0.01); XCTAssertEqual(c.z, 0.1, accuracy: 0.01)
        XCTAssertNil(MeterReading.empty.centre)
    }
    func testZonesFollowTheStops() {
        XCTAssertEqual(Meter.zone(stop: -6), .crushed); XCTAssertEqual(Meter.zone(stop: -4), .deepShadow)
        XCTAssertEqual(Meter.zone(stop: -1), .shadow); XCTAssertEqual(Meter.zone(stop: 0), .midGrey)
        XCTAssertEqual(Meter.zone(stop: 0.7), .light); XCTAssertEqual(Meter.zone(stop: 1.5), .oneOver)
        XCTAssertEqual(Meter.zone(stop: 3), .nearLimit); XCTAssertEqual(Meter.zone(stop: 3.3), .lost); XCTAssertEqual(Meter.zone(stop: 9), .lost)
    }
    func testEmptyReadingIsSafeToDraw() {
        XCTAssertEqual(MeterReading.empty.bins.count, 56); XCTAssertEqual(MeterReading.empty.lost, 0)
    }
}
