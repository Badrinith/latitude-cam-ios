import XCTest
import Metal
import CoreGraphics
@testable import LatitudeKit

/// Detail in the spatial pre-pass (plan 6B, Task 3). Grain is off throughout; "display" is the rendered output.
final class RenderGraphDetailTests: XCTestCase {
    private let n = 256

    private func image(_ f: (Int, Int) -> SIMD3<Float>) throws -> LinearImage {
        let gpu = try GPU.shared(), t = try gpu.texture(width: n, height: n)
        var px = [Float16](repeating: 1, count: n * n * 4)
        for y in 0..<n { for x in 0..<n {
            let c = f(x, y), i = (y * n + x) * 4
            px[i] = Float16(c.x); px[i+1] = Float16(c.y); px[i+2] = Float16(c.z)
        } }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: n * 8) }
        return LinearImage(texture: t, fullSize: CGSize(width: n, height: n))
    }
    private func render(_ img: LinearImage, _ d: Detail) throws -> [Float] {
        let gpu = try GPU.shared()
        var r = Recipe.neutral; r.film.grain = 0; r.detail = d
        return gpu.read(try RenderGraph(gpu: gpu).render(img, recipe: r))
    }
    private func lum(_ px: [Float], _ x: Int, _ y: Int) -> Float {
        let i = (y * n + x) * 4
        return 0.2290 * px[i] + 0.6917 * px[i+1] + 0.0793 * px[i+2]
    }
    private func std(_ v: [Float]) -> Float {
        let m = v.reduce(0, +) / Float(v.count)
        return (v.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Float(v.count)).squareRoot()
    }
    private func mean(_ v: [Float]) -> Float { v.reduce(0, +) / Float(v.count) }
    private func inner(_ f: (Int, Int) -> Float) -> [Float] {
        var out: [Float] = []
        for y in 32..<(n - 32) { for x in 32..<(n - 32) { out.append(f(x, y)) } }
        return out
    }
    /// Seeded uniform noise in -1...1.
    private func noise(_ seed: UInt64) -> (Int, Int) -> Float {
        { x, y in
            var s = seed &+ UInt64(y * 4096 + x) &* 0x9E3779B97F4A7C15
            s ^= s >> 31; s = s &* 0xBF58476D1CE4E5B9; s ^= s >> 29
            return Float(s % 20001) / 10000 - 1
        }
    }

    func testNeutralSkipsThePass() {
        XCTAssertFalse(SpatialPass.needed(.neutral))
        XCTAssertEqual(SpatialPass.halo(.neutral, fullSize: CGSize(width: 4000, height: 3000)), 0)
        var r = Recipe.neutral; r.detail.noise = 0.5
        XCTAssertTrue(SpatialPass.needed(r))
        XCTAssertGreaterThan(SpatialPass.halo(r, fullSize: CGSize(width: 4000, height: 3000)), 0)
    }

    func testSharpenRaisesEdgeContrast() throws {
        let img = try image { x, _ in SIMD3(repeating: x < 128 ? 0.1 : 0.4) }
        let a = try render(img, .neutral), b = try render(img, Detail(sharpen: 1))
        XCTAssertLessThan(lum(b, 127, 100), lum(a, 127, 100) - 1.0 / 255)
        XCTAssertGreaterThan(lum(b, 128, 100), lum(a, 128, 100) + 1.0 / 255)
        XCTAssertEqual(lum(b, 88, 100), lum(a, 88, 100), accuracy: 1.0 / 255)
    }

    func testClarityRaisesLocalContrast() throws {
        let img = try image { x, y in
            let d2 = Float((x - 128) * (x - 128) + (y - 128) * (y - 128))
            return SIMD3(repeating: 0.1 + 0.2 * Float(x) / 256 + 0.2 * exp(-d2 / 12.5))
        }
        func contrast(_ p: [Float]) -> Float {
            var lo = Float.infinity, hi = -Float.infinity
            for y in 108...148 { for x in 108...148 { lo = min(lo, lum(p, x, y)); hi = max(hi, lum(p, x, y)) } }
            return hi - lo
        }
        let base = contrast(try render(img, .neutral))
        XCTAssertGreaterThan(contrast(try render(img, Detail(clarity: 1))), base * 1.1)
        XCTAssertLessThan(contrast(try render(img, Detail(clarity: -1))), base)
    }

    func testNoiseReductionLowersNoise() throws {
        let u = noise(7)
        let img = try image { x, y in SIMD3(repeating: 0.18 * (1 + 0.2 * u(x, y))) }
        let a = try render(img, .neutral), b = try render(img, Detail(noise: 1))
        let sa = inner { self.lum(a, $0, $1) }, sb = inner { self.lum(b, $0, $1) }
        XCTAssertLessThan(std(sb), std(sa) * 0.6)
        XCTAssertEqual(mean(sb), mean(sa), accuracy: 2.0 / 255)
    }

    func testColourNoiseRemovesSpeckle() throws {
        let u = noise(11)
        let img = try image { x, y in let e = 0.2 * u(x, y); return SIMD3(0.18 * (1 + e), 0.18, 0.18 * (1 - e)) }
        func rb(_ p: [Float]) -> [Float] { inner { p[($1 * self.n + $0) * 4] - p[($1 * self.n + $0) * 4 + 2] } }
        let a = try render(img, .neutral), b = try render(img, Detail(colourNoise: 1))
        XCTAssertLessThan(std(rb(b)), std(rb(a)) * 0.5)
        XCTAssertEqual(mean(inner { self.lum(b, $0, $1) }), mean(inner { self.lum(a, $0, $1) }), accuracy: 2.0 / 255)
    }

    func testDehazeRaisesContrastOfAHazyPatch() throws {
        let u = noise(5)
        let img = try image { x, y in
            let p = (u(x / 4, y / 4) + 1) / 2, q = (u(x / 4 + 99, y / 4) + 1) / 2
            return SIMD3(0.3 * p + 0.4, 0.3 * (p + q) / 2 + 0.4, 0.3 * q + 0.4)
        }
        func minChannel(_ p: [Float]) -> Float { mean(inner { min(p[($1 * self.n + $0) * 4], p[($1 * self.n + $0) * 4 + 1], p[($1 * self.n + $0) * 4 + 2]) }) }
        let a = try render(img, .neutral), up = try render(img, Detail(dehaze: 1)), down = try render(img, Detail(dehaze: -1))
        let sa = std(inner { self.lum(a, $0, $1) })
        XCTAssertGreaterThan(std(inner { self.lum(up, $0, $1) }), sa)
        XCTAssertLessThan(minChannel(up), minChannel(a))
        XCTAssertLessThan(std(inner { self.lum(down, $0, $1) }), sa)
    }

    func testFrameEdgesStayClean() throws {
        let img = try image { _, _ in SIMD3(repeating: 0.18) }
        let a = try render(img, .neutral), b = try render(img, Detail(sharpen: 1, clarity: 1, texture: 1, dehaze: 1))
        for i in 0..<a.count { XCTAssertEqual(b[i], a[i], accuracy: 1.0 / 255, "\(i)") }
    }

    func testOutOfRangeValuesClamp() throws {
        let u = noise(3)
        let img = try image { x, y in SIMD3(repeating: 0.05 + 0.4 * (u(x / 3, y / 3) + 1) / 2) }
        func all(_ hi: Double, _ lo: Double, _ big: Bool) -> Detail {
            let b = big ? hi : lo
            return Detail(sharpen: b, clarity: b, texture: b, dehaze: b, noise: b, colourNoise: b)
        }
        let over = try render(img, all(1e9, 0, true)), top = try render(img, Detail(sharpen: 1, clarity: 1, texture: 1, dehaze: 1, noise: 1, colourNoise: 1))
        XCTAssertTrue(over.allSatisfy(\.isFinite))
        XCTAssertEqual(over, top)
        let under = try render(img, Detail(sharpen: -1e9, clarity: -1e9, texture: -1e9, dehaze: -1e9, noise: -1e9, colourNoise: -1e9))
        let bottom = try render(img, Detail(sharpen: 0, clarity: -1, texture: -1, dehaze: -1, noise: 0, colourNoise: 0))
        XCTAssertTrue(under.allSatisfy(\.isFinite))
        XCTAssertEqual(under, bottom)
    }

    func testExtremesStayFinite() throws {
        let vals: [Float] = [65504, 0, 1e-6, 0.18]
        let img = try image { x, y in SIMD3(repeating: vals[((x / 8) + (y / 8)) % 4]) }
        for d in [Detail(sharpen: 1, clarity: 1, texture: 1, dehaze: 1, noise: 1, colourNoise: 1),
                  Detail(sharpen: 1, clarity: -1, texture: -1, dehaze: -1, noise: 1, colourNoise: 1)] {
            XCTAssertTrue(try render(img, d).allSatisfy(\.isFinite))
        }
    }
}
