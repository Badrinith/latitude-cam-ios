import XCTest
import Metal
import CoreGraphics
@testable import LatitudeKit

final class RenderGraphTests: XCTestCase {
    private func flat(_ v: Float, _ w: Int = 32, _ h: Int = 32) throws -> LinearImage {   // helper: a uniform linear image
        let gpu = try GPU.shared(), t = try gpu.texture(width: w, height: h)
        var px = [Float16](repeating: 0, count: w * h * 4)
        for i in 0..<(w * h) { px[i*4] = Float16(v); px[i*4+1] = Float16(v); px[i*4+2] = Float16(v); px[i*4+3] = 1 }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        return LinearImage(texture: t, fullSize: CGSize(width: w, height: h))
    }
    private func srgb(_ linear: Double) -> Float { Float(linear <= 0.0031308 ? 12.92 * linear : 1.055 * pow(linear, 1 / 2.4) - 0.055) }
    private func noGrain() -> Recipe { var r = Recipe.neutral; r.film.grain = 0; return r }

    func testMidGreyStaysMidGrey() throws {
        let gpu = try GPU.shared(), out = try RenderGraph(gpu: gpu).render(try flat(0.18), recipe: noGrain())
        XCTAssertEqual(gpu.read(out)[0], srgb(0.18), accuracy: 0.004)
    }
    func testOneStopUpEqualsDoubleTheLight() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu)
        var up = noGrain(); up.exposure = 1
        let a = gpu.read(try g.render(try flat(0.09), recipe: up))[0]
        let b = gpu.read(try g.render(try flat(0.18), recipe: noGrain()))[0]
        XCTAssertEqual(a, b, accuracy: 0.002)
    }
    func testHighlightsRollOffAndNeverExceedOne() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu)
        let v4 = gpu.read(try g.render(try flat(0.18 * 16), recipe: noGrain()))[0]    // four stops over
        let v6 = gpu.read(try g.render(try flat(0.18 * 64), recipe: noGrain()))[0]    // six stops over
        XCTAssertLessThan(v4, v6 + 0.0001); XCTAssertLessThanOrEqual(v6, 1); XCTAssertGreaterThan(v4, 0.9)
    }
    /// Saved photos were foggy: the old shoulder lifted deep shadows to grey and kept whites off white.
    func testShadowsGoDarkAndDiffuseWhiteNearlyWhite() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu)
        XCTAssertLessThan(gpu.read(try g.render(try flat(0.01), recipe: noGrain()))[0], 0.06)       // was 0.11
        XCTAssertGreaterThan(gpu.read(try g.render(try flat(1.0), recipe: noGrain()))[0], 0.9)       // was 0.83
    }
    func testNeutralFilmAddsNoColour() throws {
        let gpu = try GPU.shared(), px = gpu.read(try RenderGraph(gpu: gpu).render(try flat(0.3), recipe: noGrain()))
        XCTAssertEqual(px[0], px[1], accuracy: 0.001); XCTAssertEqual(px[1], px[2], accuracy: 0.001)
    }
    func testSameInputGivesSameOutput() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), img = try flat(0.18, 64, 64)
        XCTAssertEqual(gpu.read(try g.render(img, recipe: .neutral)), gpu.read(try g.render(img, recipe: .neutral)))
    }
    func testGrainIsThereAndCentredOnTheTone() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), img = try flat(0.18, 128, 128)
        var r = Recipe.neutral; r.film.grain = 1
        let px = gpu.read(try g.render(img, recipe: r)), red = stride(from: 0, to: px.count, by: 4).map { px[$0] }
        let mean = red.reduce(0, +) / Float(red.count)
        XCTAssertEqual(mean, srgb(0.18), accuracy: 0.01)
        XCTAssertGreaterThan((red.max() ?? 0) - (red.min() ?? 0), 0.03)
    }
    func testGrainKeepsItsSizeAgainstTheFrame() throws {
        // The same picture at two resolutions: grain must cover the same fraction of the frame, so the big one
        // averaged down 4x must match the small one.
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu)
        var r = Recipe.neutral; r.film.grain = 1; r.film.grainSize = 1
        let small = gpu.read(try g.render(try flat(0.18, 64, 64), recipe: r))
        let big = gpu.read(try g.render(try flat(0.18, 256, 256), recipe: r))
        var worst: Float = 0
        for y in 0..<64 { for x in 0..<64 {
            var sum: Float = 0
            for dy in 0..<4 { for dx in 0..<4 { sum += big[((y*4+dy) * 256 + x*4+dx) * 4] } }
            worst = max(worst, abs(sum / 16 - small[(y * 64 + x) * 4]))
        } }
        XCTAssertLessThan(worst, 0.02)
    }
    func testATileGetsTheSameGrainAsTheWhole() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu)
        var r = Recipe.neutral; r.film.grain = 1
        let whole = gpu.read(try g.render(try flat(0.18, 128, 128), recipe: r))
        let tile = LinearImage(texture: try flat(0.18, 32, 32).texture, fullSize: CGSize(width: 128, height: 128))
        let part = gpu.read(try g.render(tile, recipe: r, frame: CGRect(x: 64, y: 32, width: 32, height: 32)))
        for y in 0..<32 { for x in 0..<32 { XCTAssertEqual(part[(y * 32 + x) * 4], whole[((32 + y) * 128 + 64 + x) * 4], accuracy: 0.001) } }
    }
    func testANonSquareTileGetsTheSameGrainAsTheWhole() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu)
        var r = Recipe.neutral; r.film.grain = 1
        let whole = gpu.read(try g.render(try flat(0.18, 128, 64), recipe: r))
        let tile = LinearImage(texture: try flat(0.18, 32, 32).texture, fullSize: CGSize(width: 128, height: 64))
        let part = gpu.read(try g.render(tile, recipe: r, frame: CGRect(x: 45, y: 19, width: 32, height: 32)))
        for y in 0..<32 { for x in 0..<32 { XCTAssertEqual(part[(y * 32 + x) * 4], whole[((19 + y) * 128 + 45 + x) * 4], accuracy: 0.001) } }
    }
    func testUprightAndSidewaysGetTheSameGrainPerPixel() throws {
        // Same sensor, turned: grain is sized against the long edge, so pixel (x, y) gets the same grain either way.
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu)
        var r = Recipe.neutral; r.film.grain = 1
        let landscape = gpu.read(try g.render(try flat(0.18, 96, 64), recipe: r))
        let portrait = gpu.read(try g.render(try flat(0.18, 64, 96), recipe: r))
        for y in 0..<64 { for x in 0..<64 { XCTAssertEqual(landscape[(y * 96 + x) * 4], portrait[(y * 64 + x) * 4], accuracy: 0.001) } }
    }
    func testOutOfRangeRecipeValuesAreClamped() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), img = try flat(0.18, 64, 64)
        var wild = Recipe.neutral; wild.film.grain = 1; wild.film.grainSize = 5; wild.film.strength = 3
        var edge = Recipe.neutral; edge.film.grain = 1; edge.film.grainSize = 1; edge.film.strength = 1
        XCTAssertEqual(gpu.read(try g.render(img, recipe: wild)), gpu.read(try g.render(img, recipe: edge)))
    }
    func testInfiniteLightComesOutWhite() throws {
        let gpu = try GPU.shared(), px = gpu.read(try RenderGraph(gpu: gpu).render(try flat(.infinity), recipe: noGrain()))
        XCTAssertEqual(px[0], 1); XCTAssertEqual(px[1], 1); XCTAssertEqual(px[2], 1)
    }
    func testUnknownToolIsIgnored() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), img = try flat(0.18)
        var r = noGrain(); r.unknown["dehaze"] = .object(["amount": .number(1)])
        XCTAssertEqual(gpu.read(try g.render(img, recipe: r)), gpu.read(try g.render(img, recipe: noGrain())))
    }

    // MARK: grain seed (final fix item 8)

    private func grainy() -> Recipe { var r = Recipe.neutral; r.film.grain = 1; return r }
    func testDifferentSeedsGiveDifferentGrain() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), img = try flat(0.18, 64, 64)
        let a = gpu.read(try g.render(img, recipe: grainy(), seed: 1)), b = gpu.read(try g.render(img, recipe: grainy(), seed: 2))
        let differing = zip(a, b).filter { abs($0 - $1) > 0.005 }.count
        XCTAssertGreaterThan(differing, a.count / 4)                 // a different field, not a nudge
    }
    func testTheSameSeedGivesTheSameGrain() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), img = try flat(0.18, 64, 64)
        XCTAssertEqual(gpu.read(try g.render(img, recipe: grainy(), seed: 0xC0FFEE)), gpu.read(try g.render(img, recipe: grainy(), seed: 0xC0FFEE)))
    }
    func testWithASeedATileStillGetsTheSameGrainAsTheWhole() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), seed: UInt32 = 0x9E3779B9
        let whole = gpu.read(try g.render(try flat(0.18, 128, 64), recipe: grainy(), seed: seed))
        let tile = LinearImage(texture: try flat(0.18, 32, 32).texture, fullSize: CGSize(width: 128, height: 64))
        let part = gpu.read(try g.render(tile, recipe: grainy(), frame: CGRect(x: 45, y: 19, width: 32, height: 32), seed: seed))
        for y in 0..<32 { for x in 0..<32 { XCTAssertEqual(part[(y * 32 + x) * 4], whole[((19 + y) * 128 + 45 + x) * 4], accuracy: 0.001) } }
    }
    func testWithASeedUprightAndSidewaysStillGetTheSameGrainPerPixel() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), seed: UInt32 = 0x9E3779B9
        let landscape = gpu.read(try g.render(try flat(0.18, 96, 64), recipe: grainy(), seed: seed))
        let portrait = gpu.read(try g.render(try flat(0.18, 64, 96), recipe: grainy(), seed: seed))
        for y in 0..<64 { for x in 0..<64 { XCTAssertEqual(landscape[(y * 96 + x) * 4], portrait[(y * 64 + x) * 4], accuracy: 0.001) } }
    }

    // MARK: film maths with a stock that is not neutral (final fix item 10)

    func testAFilmStockMovesEachChannelTheWayItsSettingsSay() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), img = try flat(0.18)
        let warm = FilmStock(id: "test-warm", name: "Test warm", contrast: 1.3, shoulder: FilmStock.neutral200.shoulder, gains: SIMD3(1.1, 1.0, 0.9))
        func rgb(_ strength: Double) throws -> [Float] {
            var r = noGrain(); r.film.strength = strength
            return Array(gpu.read(try g.render(img, recipe: r, stock: warm))[0..<3])
        }
        let neutral = Array(gpu.read(try g.render(img, recipe: noGrain()))[0..<3])
        XCTAssertEqual(try rgb(0), neutral)                       // strength 0 is no film at all
        // Mid grey is the curve's pivot: red is lifted by its gain and then by the contrast, green stays, blue drops.
        let full = try rgb(1), half = try rgb(0.5)
        XCTAssertGreaterThan(full[0], neutral[0] + 0.02)
        XCTAssertEqual(full[1], neutral[1], accuracy: 0.004)
        XCTAssertLessThan(full[2], neutral[2] - 0.02)
        XCTAssertGreaterThan(half[0], neutral[0] + 0.005); XCTAssertLessThan(half[0], full[0] - 0.005)
        XCTAssertLessThan(half[2], neutral[2] - 0.005); XCTAssertGreaterThan(half[2], full[2] + 0.005)
    }
    func testContrastSpreadsTonesAroundMidGrey() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu)
        let hard = FilmStock(id: "test-hard", name: "Test hard", contrast: 1.3, shoulder: FilmStock.neutral200.shoulder, gains: SIMD3(1, 1, 1))
        for (linear, brighter) in [(0.09, false), (0.36, true)] {
            let plain = gpu.read(try g.render(try flat(Float(linear)), recipe: noGrain()))[1]
            let film = gpu.read(try g.render(try flat(Float(linear)), recipe: noGrain(), stock: hard))[1]
            XCTAssertEqual(film > plain + 0.01, brighter, "\(linear)"); XCTAssertEqual(film < plain - 0.01, !brighter, "\(linear)")
        }
    }
}
