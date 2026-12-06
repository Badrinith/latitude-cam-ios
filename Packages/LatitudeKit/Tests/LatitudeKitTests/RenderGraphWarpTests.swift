import XCTest
import Metal
import CoreGraphics
@testable import LatitudeKit

/// Distortion, the source rect and fringe removal in the spatial pre-pass (plan 6B, Task 4). Grain is off throughout.
final class RenderGraphWarpTests: XCTestCase {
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
    private func render(_ img: LinearImage, distortion: Double = 0, fringe: Double = 0) throws -> [Float] {
        let gpu = try GPU.shared()
        var r = Recipe.neutral; r.film.grain = 0
        r.optics.distortion = distortion; r.optics.fringe = fringe
        return gpu.read(try RenderGraph(gpu: gpu).render(img, recipe: r))
    }
    private func at(_ px: [Float], _ x: Int, _ y: Int, _ c: Int) -> Float { px[(y * n + x) * 4 + c] }
    private func lab(_ px: [Float], _ x: Int, _ y: Int) -> SIMD3<Float> { OKLab.lab(SIMD3(at(px, x, y, 0), at(px, x, y, 1), at(px, x, y, 2))) }
    private func chroma(_ l: SIMD3<Float>) -> Float { (l.y * l.y + l.z * l.z).squareRoot() }

    func testDistortionLeavesTheCentre() throws {
        // Cells of 24 px, so the centre pixel is well inside one and a sub-pixel shift reads the same colour.
        let img = try image { x, y in ((x / 24) + (y / 24)) % 2 == 0 ? SIMD3(repeating: 0.8) : SIMD3(repeating: 0.05) }
        let neutral = try render(img)
        for d in [1.0, -1.0] {
            let out = try render(img, distortion: d)
            for c in 0..<3 { XCTAssertEqual(at(out, 128, 128, c), at(neutral, 128, 128, c), accuracy: 1.0 / 255, "\(d)") }
        }
    }

    /// The radial distance of the centroid of the brightest part of the picture, from the middle of the frame.
    private func dotRadius(_ px: [Float]) -> Double {
        var sx = 0.0, sy = 0.0, s = 0.0
        let top = Double((0..<n * n).map { px[$0 * 4 + 1] }.max()!)
        for y in 0..<n { for x in 0..<n {
            let v = Double(at(px, x, y, 1))
            if v > 0.5 * top { sx += v * (Double(x) + 0.5); sy += v * (Double(y) + 0.5); s += v }
        } }
        return ((sx / s - 128) * (sx / s - 128) + (sy / s - 128) * (sy / s - 128)).squareRoot()
    }
    private func dot(at centre: Int) throws -> LinearImage {
        try image { x, y in (x - centre) * (x - centre) + (y - centre) * (y - centre) <= 9 ? SIMD3(repeating: 1) : SIMD3(repeating: 0.01) }
    }

    func testPositiveDistortionPushesCornersOut() throws {
        let outer = try dot(at: 213)      // two thirds of the way to the corner
        let before = dotRadius(try render(outer))
        XCTAssertGreaterThan(dotRadius(try render(outer, distortion: 1)), before + 2)
    }

    func testNegativeDistortionPullsTheCornersInRelativeToTheCentre() throws {
        // Brief's wording ("moves towards the centre") cannot hold for the given formula: it keeps the corners fixed and magnifies
        // everything inside, so every dot moves out. What -1 does is make that magnification fall towards the corners.
        let inner = try dot(at: 170), outer = try dot(at: 213)
        func gain(_ img: LinearImage, _ d: Double) throws -> Double { dotRadius(try render(img, distortion: d)) / dotRadius(try render(img)) }
        XCTAssertLessThan(try gain(outer, -1), try gain(inner, -1))
        XCTAssertGreaterThan(try gain(outer, 1), try gain(inner, 1))
    }

    func testDistortionKeepsTheFrameFilled() throws {
        let img = try image { _, _ in SIMD3(repeating: 0.18) }
        let neutral = try render(img)
        for d in [-1.0, 1.0] {
            let out = try render(img, distortion: d)
            for i in 0..<out.count where i % 4 < 3 { XCTAssertGreaterThanOrEqual(out[i], 0.9 * neutral[i], "\(d) \(i)") }
        }
    }

    func testSourceRectCoversEveryRead() {
        let full = CGSize(width: 4000, height: 3000), tile = CGRect(x: 4000 - 256, y: 3000 - 256, width: 256, height: 256)
        for d in [1.0, -1.0] {
            var r = Recipe.neutral; r.optics.distortion = d
            let rect = SpatialPass.sourceRect(for: tile, recipe: r, fullSize: full)
            XCTAssertTrue(CGRect(origin: .zero, size: full).contains(rect))
            for y in Int(tile.minY)..<Int(tile.maxY) { for x in Int(tile.minX)..<Int(tile.maxX) {
                let q = SpatialPass.warp(SIMD2(Double(x) + 0.5, Double(y) + 0.5), fullSize: full, distortion: d)
                XCTAssertTrue(rect.contains(CGPoint(x: q.x, y: q.y)), "\(d) \(x),\(y) -> \(q) outside \(rect)")
            } }
        }
        var flat = Recipe.neutral; flat.optics.fringe = 1
        XCTAssertEqual(SpatialPass.sourceRect(for: tile, recipe: flat, fullSize: full), tile)
    }

    func testFringeRemovesPurpleAtAnEdge() throws {
        let purple = SIMD3<Float>(0.15, 0.02, 0.4), red = SIMD3<Float>(0.8, 0.05, 0.05), grey = SIMD3<Float>(repeating: 1)
        let hue = { (c: SIMD3<Float>) -> Float in let l = OKLab.lab(c); var h = atan2(l.z, l.y) * 180 / .pi; if h < 0 { h += 360 }; return h }
        XCTAssertTrue((285...330).contains(hue(purple)), "\(hue(purple))")
        let img = try image { x, y in
            if x >= 130 { return SIMD3(repeating: 0.02) }              // dark side of the edge
            if (128...129).contains(x) { return purple }               // a 2 px purple fringe on the dark side, touching the edge
            if x < 40 && y < 40 { return purple }                      // a broad purple patch, far from the edge
            if (100...127).contains(x) && (160...220).contains(y) { return red }
            return grey
        }
        let off = try render(img), on = try render(img, fringe: 1)
        for x in 128...129 { XCTAssertLessThan(chroma(lab(on, x, 100)), 0.5 * chroma(lab(off, x, 100)), "x=\(x)") }
        for y in 15..<25 { for x in 15..<25 { for c in 0..<3 { XCTAssertEqual(at(on, x, y, c), at(off, x, y, c), accuracy: 1.0 / 255) } } }
        // Red is outside both hue windows, so this checks the hue gate, not the edge mask.
        for y in 180..<200 { for x in 112..<128 { for c in 0..<3 { XCTAssertEqual(at(on, x, y, c), at(off, x, y, c), accuracy: 2.0 / 255) } } }
    }

    func testFringeStopsSpreadingBeyondThreeSigma() throws {
        // Purple fills the right of a bright-to-dark step at x = 128. sigma_f is 2 px here, so 8 px away (4 sigma) it must be left alone.
        let img = try image { x, _ in x < 128 ? SIMD3(repeating: 1) : SIMD3(0.15, 0.02, 0.4) }
        let off = try render(img), on = try render(img, fringe: 1)
        for y in 0..<n { for x in 136..<n { for c in 0..<3 { XCTAssertEqual(at(on, x, y, c), at(off, x, y, c), accuracy: 1.0 / 255, "\(x),\(y)") } } }
    }

    func testFringeLeavesGreenFoliageTextureAlone() throws {
        let green = SIMD3<Float>(0.1, 0.5, 0.1)
        let l = OKLab.lab(green); var h = atan2(l.z, l.y) * 180 / .pi; if h < 0 { h += 360 }
        XCTAssertTrue((125...165).contains(h), "\(h)")
        let img = try image { x, y in green * (((x / 2 + y / 2) % 2 == 0) ? 1.3 : 0.7) }   // +-30 % linear: over 0.1 in log2 stops, well under it in OKLab L
        let off = try render(img), on = try render(img, fringe: 1)
        for y in 8..<(n - 8) { for x in 8..<(n - 8) {
            XCTAssertEqual(chroma(lab(on, x, y)), chroma(lab(off, x, y)), accuracy: 2.0 / 255, "\(x),\(y)")
        } }
    }

    func testFringeLeavesASoftLightnessStepInDarkGreenAlone() throws {
        // One stop (x2 linear) over a 6 px ramp. In log2 stops the blurred step height h is about 0.7, so a log2 mask would fire fully;
        // in OKLab L the step is under 0.08 and h about 0.06, below the 0.1 threshold, so the mask stays at 0.
        let dark = SIMD3<Float>(0.007, 0.035, 0.007), bright = 2 * dark
        let l = OKLab.lab(dark); var h = atan2(l.z, l.y) * 180 / .pi; if h < 0 { h += 360 }
        XCTAssertTrue((125...165).contains(h), "\(h)")
        XCTAssertLessThan(OKLab.lab(bright).x - l.x, 0.08)
        let img = try image { x, _ in dark * (1 + min(max(Float(x - 120) / 6, 0), 1)) }
        let off = try render(img), on = try render(img, fringe: 1)
        for y in 8..<(n - 8) { for x in 8..<(n - 8) {
            XCTAssertEqual(chroma(lab(on, x, y)), chroma(lab(off, x, y)), accuracy: 2.0 / 255, "\(x),\(y)")
        } }
    }

    func testANegativeFringeIsNotAPass() throws {
        var r = Recipe.neutral; r.optics.fringe = -1
        XCTAssertFalse(SpatialPass.needed(r))
        XCTAssertEqual(SpatialPass.halo(r, fullSize: CGSize(width: 4000, height: 3000)), 0)
    }

    func testWarpOnlyDoesNotClampNegatives() throws {
        // Out of gamut, as in Detail's test: the warp alone must not touch pixels beyond moving them.
        let img = try image { _, _ in SIMD3(-0.01, 0.2, 0.2) }
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu)
        var r = Recipe.neutral; r.film.grain = 0
        let a = gpu.read(try graph.render(img, recipe: r, spatial: false))
        r.optics.distortion = 0.5
        let b = gpu.read(try graph.render(img, recipe: r))
        XCTAssertEqual(a, b)
    }
}
