import XCTest
import Metal
import CoreGraphics
@testable import LatitudeKit

/// The HDR gain in the render graph (plan 8A, Task 1).
final class HDRGainTests: XCTestCase {
    private let white = Float(max(FilmStock.stock(id: Recipe.neutral.film.stockID).shoulder * 0.18, 0.6))   // the neutral recipe's shoulder white

    private func image(_ w: Int, _ h: Int, alpha: Float = 1, _ f: (Int, Int) -> SIMD3<Float>) throws -> LinearImage {
        let gpu = try GPU.shared(), t = try gpu.texture(width: w, height: h)
        var px = [Float16](repeating: Float16(alpha), count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let c = f(x, y), i = (y * w + x) * 4
            px[i] = Float16(c.x); px[i+1] = Float16(c.y); px[i+2] = Float16(c.z)
        } }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        return LinearImage(texture: t, fullSize: CGSize(width: w, height: h))
    }
    /// Left half mid grey, right half at `bright` times the shoulder white.
    private func patches(bright: Float, alpha: Float = 1) throws -> LinearImage {
        try image(64, 32, alpha: alpha) { x, _ in SIMD3(repeating: x < 32 ? 0.18 : bright * white) }
    }
    private func pattern(_ x: Int, _ y: Int) -> SIMD3<Float> {
        let edge: Float = (x / 37 + y / 23) % 2 == 0 ? 2.5 : 0.12, ramp = Float(x % 101) / 40
        return SIMD3(edge + ramp, edge * 0.8 + Float(y % 53) / 30, edge * 0.6 + 0.02)
    }
    private func noGrain() -> Recipe { var r = Recipe.neutral; r.film.grain = 0; return r }
    private func channel(_ px: [Float], _ w: Int, _ x: Int, _ y: Int, _ c: Int) -> Float { px[(y * w + x) * 4 + c] }

    func testGainIsOneUpToAStopOverGrey() {
        XCTAssertEqual(HDRGain.gain(luminance: 0.36, white: 4), 1)
        XCTAssertEqual(HDRGain.gain(luminance: 0.05, white: 4), 1)
    }
    func testGainReachesTheHeadroom() {
        XCTAssertEqual(HDRGain.gain(luminance: 8, white: 4), 4, accuracy: 1e-5)
        XCTAssertEqual(HDRGain.gain(luminance: 800, white: 4), 4, accuracy: 1e-5)
    }
    func testHDRLuminanceKeepsRising() {
        // The stage 6 S-curve of Develop.metal, as a reference.
        func curve(_ y: Float, _ w: Float) -> Float {
            let c: Float = 1.5, a = pow(0.18, c), b = pow(w, c), k = 0.82 * a * b / (0.18 * b - a), xc = pow(y, c)
            return min(max(xc / (xc + k) * ((b + k) / b), 0), 1)
        }
        for w in [white, 0.6, 4] {
            var last: Float = 0
            for i in 0..<200 {
                let y = 0.01 * pow(1600, Float(i) / 199), v = curve(y, w) * HDRGain.gain(luminance: y, white: w)
                XCTAssertGreaterThanOrEqual(v, last - 1e-6, "y \(y) white \(w)"); last = v
            }
        }
    }
    func testSDRRenderIsUnchanged() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try patches(bright: 3, alpha: 0.5)
        let plain = gpu.read(try graph.render(img, recipe: noGrain())), sdr = gpu.read(try graph.render(img, recipe: noGrain(), display: .sdr))
        XCTAssertEqual(sdr, plain)
        for i in stride(from: 3, to: sdr.count, by: 4) { XCTAssertEqual(sdr[i], 0.5) }
    }
    func testHDRAlphaIsTheGain() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try patches(bright: 2.2)
        let sdr = gpu.read(try graph.render(img, recipe: noGrain())), hdr = gpu.read(try graph.render(img, recipe: noGrain(), display: .hdr))
        for i in sdr.indices where i % 4 != 3 { XCTAssertEqual(hdr[i], sdr[i]) }
        XCTAssertEqual(channel(hdr, 64, 8, 16, 3), 1, accuracy: 1e-3)
        XCTAssertEqual(channel(hdr, 64, 56, 16, 3), 4, accuracy: 1e-2)
    }
    func testAWhitesMoveMovesTheKnee() throws {
        // Whites up lowers the shoulder white point, so the same light earns more gain than at the neutral white.
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try patches(bright: 1.5)
        var r = noGrain(); r.whites = 0.5
        let a = channel(gpu.read(try graph.render(img, recipe: noGrain(), display: .hdr)), 64, 56, 16, 3)
        let b = channel(gpu.read(try graph.render(img, recipe: r, display: .hdr)), 64, 56, 16, 3)
        XCTAssertGreaterThan(b, a)
    }
    func testABorderDoesNotGlow() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu)
        let img = try image(96, 64) { _, _ in SIMD3(repeating: 3 * white) }
        var r = noGrain(); r.effects = Effects(border: .white)
        let hdr = gpu.read(try graph.render(img, recipe: r, display: .hdr))
        XCTAssertEqual(channel(hdr, 96, 0, 32, 3), 1, accuracy: 1e-3)      // under the border
        XCTAssertEqual(channel(hdr, 96, 48, 32, 3), 4, accuracy: 1e-2)     // the picture inside it
    }
    func testTilesCarryTheGain() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200, pattern)
        for turns in [0, 1] {
            var crop = Crop(); crop.quarterTurns = turns
            var r = noGrain(); r.crop = crop; r.detail.clarity = 0.5; r.detail.sharpen = 0.5
            let g = CropGeometry(crop: crop, fullSize: img.fullSize)
            let whole = gpu.read(try graph.render(img, recipe: r, display: .hdr, seed: 3, geometry: g))
            let tiles = gpu.read(try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: 3, tile: 256, display: .hdr, geometry: g))
            XCTAssertEqual(whole.count, tiles.count)
            var worst: Float = 0, varies = false
            for i in stride(from: 3, to: whole.count, by: 4) { worst = max(worst, abs(whole[i] - tiles[i])); varies = varies || whole[i] != whole[3] }
            XCTAssertLessThan(worst, 1e-3, "turns \(turns)"); XCTAssertTrue(varies)
        }
    }
}
