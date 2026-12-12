import XCTest
import Metal
import CoreGraphics
@testable import LatitudeKit

/// The screen rendition (plan 8B, Task 1): the SDR picture decoded to linear light and multiplied by the HDR gain.
final class HDRScreenTests: XCTestCase {
    private let white = Float(max(FilmStock.stock(id: Recipe.neutral.film.stockID).shoulder * 0.18, 0.6))   // the neutral recipe's shoulder white

    private func image(_ w: Int, _ h: Int, _ f: (Int, Int) -> SIMD3<Float>) throws -> LinearImage {
        let gpu = try GPU.shared(), t = try gpu.texture(width: w, height: h)
        var px = [Float16](repeating: 1, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let c = f(x, y), i = (y * w + x) * 4
            px[i] = Float16(c.x); px[i+1] = Float16(c.y); px[i+2] = Float16(c.z)
        } }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        return LinearImage(texture: t, fullSize: CGSize(width: w, height: h))
    }
    private func patches(bright: Float) throws -> LinearImage {
        try image(64, 32) { x, _ in SIMD3(repeating: x < 32 ? 0.18 : bright * white) }
    }
    private func noGrain() -> Recipe { var r = Recipe.neutral; r.film.grain = 0; return r }
    private func channel(_ px: [Float], _ w: Int, _ x: Int, _ y: Int, _ c: Int) -> Float { px[(y * w + x) * 4 + c] }
    private func decode(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    private func renders(_ img: LinearImage, _ r: Recipe) throws -> (sdr: [Float], hdr: [Float], screen: [Float]) {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu)
        return (gpu.read(try graph.render(img, recipe: r, display: .sdr)), gpu.read(try graph.render(img, recipe: r, display: .hdr)),
                gpu.read(try graph.render(img, recipe: r, display: .screen)))
    }

    func testScreenMidtonesAreTheNormalPicture() throws {
        let (sdr, _, screen) = try renders(try patches(bright: 3), noGrain())
        for c in 0..<3 { XCTAssertEqual(channel(screen, 64, 8, 16, c), decode(channel(sdr, 64, 8, 16, c)), accuracy: 1e-3) }
        XCTAssertEqual(channel(screen, 64, 8, 16, 3), 1)
    }
    func testScreenHighlightsAreLifted() throws {
        let (sdr, _, screen) = try renders(try patches(bright: 2.2), noGrain())
        for c in 0..<3 {
            let v = channel(screen, 64, 56, 16, c)
            XCTAssertEqual(v, decode(channel(sdr, 64, 56, 16, c)) * 4, accuracy: 1e-2)
            XCTAssertGreaterThan(v, 1)
        }
        XCTAssertEqual(channel(screen, 64, 56, 16, 3), 1)
    }
    func testScreenIsTheHDRRendition() throws {
        let img = try image(128, 16) { x, _ in SIMD3(repeating: 0.01 * pow(1600, Float(x) / 127)) }
        let (sdr, hdr, screen) = try renders(img, noGrain())
        // Half-float rounding of the sdr colour and the alpha is multiplied by the gain, so the allowance grows with it.
        for p in 0..<(128 * 16) { for c in 0..<3 {
            let g = hdr[p * 4 + 3]
            XCTAssertEqual(screen[p * 4 + c], decode(sdr[p * 4 + c]) * g, accuracy: 1e-3 * max(1, g) * 2, "pixel \(p)")
        } }
    }
    func testScreenBorderDoesNotGlow() throws {
        let img = try image(96, 64) { _, _ in SIMD3(repeating: 3 * white) }
        var r = noGrain(); r.effects = Effects(border: .white)
        let (sdr, _, screen) = try renders(img, r)
        for c in 0..<3 { XCTAssertEqual(channel(screen, 96, 0, 32, c), decode(channel(sdr, 96, 0, 32, c)), accuracy: 1e-3) }
        XCTAssertGreaterThan(channel(screen, 96, 48, 32, 0), 1)     // the picture inside it still glows
    }
    func testSDRAndHDRAreUnchanged() throws {
        // The older suites hold the stored digests and the HDR alpha values; this pins the colour of .hdr to .sdr.
        let (sdr, hdr, _) = try renders(try patches(bright: 2.2), noGrain())
        for i in sdr.indices where i % 4 != 3 { XCTAssertEqual(hdr[i], sdr[i]) }
        for i in stride(from: 3, to: sdr.count, by: 4) { XCTAssertEqual(sdr[i], 1) }
    }
}
