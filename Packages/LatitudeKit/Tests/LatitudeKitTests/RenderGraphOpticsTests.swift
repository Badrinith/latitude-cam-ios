import XCTest
import Metal
import CoreGraphics
@testable import LatitudeKit

/// The vignette in the render graph (plan 6B, Task 2). Grain is off throughout.
final class RenderGraphOpticsTests: XCTestCase {
    private let w = 300, h = 200
    private func flat(_ w: Int, _ h: Int, fullSize: CGSize) throws -> LinearImage {
        let gpu = try GPU.shared(), t = try gpu.texture(width: w, height: h)
        var px = [Float16](repeating: 1, count: w * h * 4)
        for i in 0..<(w * h) { px[i*4] = 0.18; px[i*4+1] = 0.18; px[i*4+2] = 0.18 }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        return LinearImage(texture: t, fullSize: fullSize)
    }
    private func recipe(_ vignette: Double, _ midpoint: Double = 0.5) -> Recipe {
        var r = Recipe.neutral; r.film.grain = 0; r.optics.vignette = vignette; r.optics.midpoint = midpoint; return r
    }
    private func render(_ r: Recipe) throws -> [Float] {
        let gpu = try GPU.shared()
        return gpu.read(try RenderGraph(gpu: gpu).render(try flat(w, h, fullSize: CGSize(width: w, height: h)), recipe: r))
    }
    private func at(_ px: [Float], _ x: Int, _ y: Int) -> Float { px[(y * w + x) * 4] }

    func testVignetteDarkensCornersNotCentre() throws {
        let n = try render(recipe(0)), v = try render(recipe(-1))
        XCTAssertLessThan(at(v, 0, 0), at(n, 0, 0) - 0.1)
        XCTAssertEqual(at(v, 150, 100), at(n, 150, 100), accuracy: 1.0 / 255)
    }

    func testPositiveVignetteLightensCorners() throws {
        XCTAssertGreaterThan(at(try render(recipe(1)), 0, 0), at(try render(recipe(0)), 0, 0))
    }

    func testMidpointMovesTheFalloff() throws {
        // r = 0.6: 108 px right of the centre, over half the diagonal (180.3 px).
        XCTAssertLessThan(at(try render(recipe(-1, 0.2)), 258, 100), at(try render(recipe(-1, 0.8)), 258, 100))
    }

    func testVignetteIsTheSameInATile() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), r = recipe(-1)
        let whole = try render(r)
        let tile = gpu.read(try g.render(try flat(100, 80, fullSize: CGSize(width: w, height: h)), recipe: r,
                                         frame: CGRect(x: 200, y: 120, width: 100, height: 80)))
        for y in stride(from: 0, to: 80, by: 7) {
            for x in stride(from: 0, to: 100, by: 7) {
                XCTAssertEqual(tile[(y * 100 + x) * 4], at(whole, 200 + x, 120 + y), accuracy: 1.0 / 255, "\(x),\(y)")
            }
        }
    }

    func testNoVignetteIsBitExact() throws {
        let a = try render(recipe(0)), b = try render(recipe(0, 0.9))
        XCTAssertEqual(a, b)
    }
}
