import XCTest
import Metal
import CoreGraphics
@testable import LatitudeKit

/// Picking a heal spot's source and finding dust, by measuring a small luma copy (plan 7C, Task 3).
final class RetouchFinderTests: XCTestCase {

    func testSourceAvoidsTexture() {
        let w = 400, h = 300
        let img = LumaImage(width: w, height: h, values: (0..<w * h).map { i in
            let x = i % w
            return x < w / 2 ? Float(0.5 * sin(2 * Double.pi * Double(x) / 6)) : 0
        })
        let r = 0.02, R = r * Double(w), cx = Double(w / 2) + 3 * R
        let s = RetouchFinder.source(for: SIMD2(cx / Double(w), 0.5), radius: r, in: img)
        XCTAssertGreaterThan(s.x * Double(w) - 1.1 * R, Double(w / 2) - 0.5, "the source disc is on the flat side")
    }

    func testSourceStaysInside() {
        let img = LumaImage(width: 200, height: 150, values: [Float](repeating: 0, count: 200 * 150))
        let r = 0.03, s = RetouchFinder.source(for: SIMD2(0.01, 0.01), radius: r, in: img)
        let rx = 1.1 * r, ry = 1.1 * r * 200 / 150
        XCTAssertGreaterThanOrEqual(s.x - rx, 0); XCTAssertLessThanOrEqual(s.x + rx, 1)
        XCTAssertGreaterThanOrEqual(s.y - ry, 0); XCTAssertLessThanOrEqual(s.y + ry, 1)
    }

    func testFindsDust() throws {
        let w = 400, h = 300
        let specks: [(x: Double, y: Double, sigma: Double, depth: Double)] = [
            (80.3, 60.2, 1.5, 0.10), (200.6, 70.4, 2, 0.15), (320.2, 90.7, 2.5, 0.20),
            (100.8, 200.1, 3, 0.25), (210.4, 230.6, 1.5, 0.25), (330.7, 210.3, 2, 0.12)]
        let img = speckImage(w, h, specks)
        let found = RetouchFinder.dust(in: img)
        XCTAssertEqual(found.count, 6)
        for s in specks {
            let hit = found.first { hypot($0.x * Double(w) - s.x, $0.y * Double(h) - s.y) <= 2 }
            XCTAssertNotNil(hit, "speck at \(s.x), \(s.y)")
            if let hit { XCTAssertTrue((0.004...0.03).contains(hit.z), "radius \(hit.z)") }
        }
    }

    func testNoDustOnNoise() {
        var rng = Noise(seed: 7)
        let w = 1024, h = 768
        let img = LumaImage(width: w, height: h, values: (0..<w * h).map { _ in Float(0.03 * rng.gaussian()) - 2.5 })
        XCTAssertEqual(RetouchFinder.dust(in: img).count, 0)
    }

    func testDustIgnoresTexture() {
        let w = 400, h = 300
        var v = [Float](repeating: -2.5, count: w * h)
        for y in 0..<h { for x in 0..<w where x >= 100 && x < 300 { v[y * w + x] += Float(0.5 * sin(2 * Double.pi * Double(x) / 6)) } }
        for (x, y) in [(150.3, 100.2), (200.6, 150.4), (250.2, 200.7)] {
            for py in 0..<h { for px in 0..<w {
                let d2 = pow(Double(px) - x, 2) + pow(Double(py) - y, 2)
                v[py * w + px] += Float(log2(1 - 0.25 * exp(-d2 / 8)))
            } }
        }
        XCTAssertEqual(RetouchFinder.dust(in: LumaImage(width: w, height: h, values: v)).count, 0)
    }

    func testDustIsCapped() {
        let w = 1024, h = 768
        var specks: [(x: Double, y: Double, sigma: Double, depth: Double)] = []
        for i in 0..<200 {
            specks.append((60.3 + 45 * Double(i % 20), 60.4 + 60 * Double(i / 20), 2, 0.10 + 0.15 * Double(i) / 199))
        }
        let t0 = Date()
        let found = RetouchFinder.dust(in: speckImage(w, h, specks))
        print("dust(in:) on \(w)x\(h): \(Date().timeIntervalSince(t0)) s including image build")
        XCTAssertEqual(found.count, 40)
        // The 40 deepest are specks 160...199, deepest (199) first.
        let idx = found.map { f in specks.firstIndex { hypot(f.x * Double(w) - $0.x, f.y * Double(h) - $0.y) <= 2 } }
        XCTAssertEqual(idx, (160..<200).reversed().map { Optional($0) })
    }

    func testLumaFromNegative() throws {
        let gpu = try GPU.shared(), w = 4000, h = 3000
        let t = try gpu.texture(width: w, height: h)
        let px = [Float16](repeating: 0.18, count: w * h * 4)
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        let open = OpenNegative(image: LinearImage(texture: t, fullSize: CGSize(width: w, height: h)), asShot: .d65, seed: 1)
        let luma = try LumaImage.make(from: open, gpu: gpu)
        XCTAssertEqual(luma.width, 1024); XCTAssertEqual(luma.height, 768)
        XCTAssertEqual(luma.values.count, 1024 * 768)
        // The Lanczos filter darkens or rings only the outer 2 px; the rest is the constant's log2.
        for y in 4..<764 { for x in 4..<1020 { XCTAssertEqual(luma.values[y * 1024 + x], Float(log2(0.18)), accuracy: 0.02) } }
    }

    /// A gentle gradient (log2 luma) with Gaussian dark specks multiplied in.
    private func speckImage(_ w: Int, _ h: Int, _ specks: [(x: Double, y: Double, sigma: Double, depth: Double)]) -> LumaImage {
        var v = (0..<w * h).map { Float(-2.5 + 0.3 * Double($0 % w) / Double(w)) }
        for s in specks {
            let reach = Int(5 * s.sigma)
            for y in max(0, Int(s.y) - reach)...min(h - 1, Int(s.y) + reach) {
                for x in max(0, Int(s.x) - reach)...min(w - 1, Int(s.x) + reach) {
                    let d2 = pow(Double(x) - s.x, 2) + pow(Double(y) - s.y, 2)
                    v[y * w + x] += Float(log2(1 - s.depth * exp(-d2 / (2 * s.sigma * s.sigma))))
                }
            }
        }
        return LumaImage(width: w, height: h, values: v)
    }

    private struct Noise {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> Double {        // splitmix64
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
        mutating func gaussian() -> Double { sqrt(-2 * log(max(next(), 1e-12))) * cos(2 * .pi * next()) }
    }
}
