import XCTest
import Metal
import CoreGraphics
@testable import LatitudeKit

/// Plan 9, stage B: the film model in the develop kernel and the latitude wedge.
final class FilmModelRenderTests: XCTestCase {
    /// A 4 x 4 x 4 grid of colours from deep shadow to over mid grey, then a grey ramp from black to well over white.
    private let swatches: [SIMD3<Float>] = {
        let levels: [Float] = [0.01, 0.06, 0.2, 0.6]
        var out: [SIMD3<Float>] = []
        for r in levels { for g in levels { for b in levels { out.append(SIMD3(r, g, b)) } } }
        return out
    }()
    private let greys: [SIMD3<Float>] = [0, 1e-4, 0.01, 0.045, 0.09, 0.18, 0.36, 0.72, 1.44, 8].map { SIMD3(repeating: $0) }

    private func image(_ colours: [SIMD3<Float>]) throws -> LinearImage {
        let gpu = try GPU.shared(), w = colours.count, t = try gpu.texture(width: w, height: 1)
        var px = [Float16](repeating: 1, count: w * 4)
        for x in 0..<w { px[x*4] = Float16(colours[x].x); px[x*4+1] = Float16(colours[x].y); px[x*4+2] = Float16(colours[x].z) }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        return LinearImage(texture: t, fullSize: CGSize(width: w, height: 1))
    }
    private func render(_ colours: [SIMD3<Float>], _ recipe: Recipe, stock: FilmStock, grain: Bool = false, seed: UInt32 = 0) throws -> [Float] {
        let gpu = try GPU.shared()
        return gpu.read(try RenderGraph(gpu: gpu).render(try image(colours), recipe: recipe, stock: stock, grain: grain, seed: seed))
    }
    private func recipe(_ stock: FilmStock, strength: Double = 1, push: Double = 0) -> Recipe {
        var r = Recipe.neutral; r.film = .picking(stock); r.film.strength = strength; r.film.push = push; return r
    }
    /// FNV-1a over the half-float bit patterns.
    private func digest(_ px: [Float]) -> UInt64 {
        px.reduce(0xcbf29ce484222325 as UInt64) { h, v in
            let b = Float16(v).bitPattern
            return ((h ^ UInt64(b & 0xff)) &* 0x100000001b3 ^ UInt64(b >> 8)) &* 0x100000001b3
        }
    }

    /// The film model from FilmModelTests' S and C pair, on negative curves: density rises with exposure.
    private func model(_ curve: [[Double]] = [[-3, 0.2], [-1, 1.0], [0, 1.6], [2, 2.6]]) -> FilmModel {
        FilmModel(stockID: "neutral-200", realName: "Real", cleared: false, dataSheet: "Sheet E-1, 2000-01-01",
                  curves: .init(r: curve, g: curve.map { [$0[0], $0[1] * 0.95] }, b: curve.map { [$0[0], $0[1] * 1.05] }),
                  sensitivity: [0.8, 0.15, 0.05, 0.1, 0.8, 0.1, 0.05, 0.15, 0.8], dye: [0.9, 0.1, 0, 0.05, 0.9, 0.05, 0, 0.1, 0.9],
                  meanDeltaE: 1, worstDeltaE: 2, shots: 3, passed: true, fitted: "2026-12-12")
    }
    private var modelled: FilmStock { FilmStock.stock(id: "neutral-200").attaching([model()]) }

    /// The kernel's encoded output for linear `rgb` through stage 6 on Neutral 200 with every later stage neutral.
    private func display(_ rgb: SIMD3<Double>) -> SIMD3<Double> {
        let curve = displayCurve(white: max(FilmStock.neutral200.shoulder * 0.18, 0.6))
        // The kernel's hue hold: the middle channel goes most of the way back to its scene place between the other two.
        var d = SIMD3((0..<3).map { curve(rgb[$0]) }); let hi = rgb.max(), lo = rgb.min(), top = d.max(), low = d.min()
        if hi > lo {
            let t = min(max((top - 0.1) / 0.4, 0), 1), hold = 0.7 * t * t * (3 - 2 * t)
            d += (low + (rgb - lo) / (hi - lo) * (top - low) - d) * hold
        }
        return SIMD3((0..<3).map { srgbEncode(d[$0]) })
    }
    /// What the GPU actually read: the swatch rounded to half.
    private func asRead(_ c: SIMD3<Float>) -> SIMD3<Double> { SIMD3(Double(Float(Float16(c.x))), Double(Float(Float16(c.y))), Double(Float(Float16(c.z)))) }

    // MARK: - Stored when the films last changed (each hue on its own, bright hues held), so a change made by accident shows.

    /// Every stock at strength 1, grain on with seed 7, on `swatches + greys`: FNV-1a of the half bits, in `FilmStock.all` order.
    private let digestsBefore: [UInt64] = [0xf570ad7c47ece130, 0x80da067a5713643b, 0xa1282fa3f575e331, 0x18d5572d5359fcd4, 0xf9667b3ac1b3f669, 0x4cffbbe0143582af,
        0x5f75a677ec661142, 0xb686a24823d9b8cf, 0x8d6e167063b84334, 0xb0d16f7bd27a29a1, 0x2881386c41f118f6, 0x8e716be213a78f43,
        0x31005eabcedb09f4, 0x722c139b50bc1909, 0xbdb8b0b5eaeaa575, 0x98be7271cea4eba6, 0x6d9c189b60974d32, 0x69878594a9680465,
        0xa3ca3008f3f76f8d, 0x2e5ae7945685b01b, 0x2c6983d4213d6867, 0x205e6330c919ed08, 0xc569258f9d96c95e, 0xecbe53b14439d105]
    /// `latitude()` then `latitude(strength: 0.5, push: 1, whites: 0.5)` per stock, in `FilmStock.all` order: lower, upper each.
    private let latitudeBefore: [[Double]] = [[-4.6875, 2.75, -5.25, 1.25], [-5.375, 3.625, -5.625, 1.625], [-4.8125, 3.125, -5.3125, 1.4375], [-4.5, 2.75, -5.125, 1.25],
        [-4.3125, 2.5, -5.0, 1.1875], [-4.375, 2.5625, -5.0625, 1.1875], [-5.5, 3.6875, -5.6875, 1.625], [-4.0625, 2.4375, -4.875, 1.1875],
        [-4.5, 3.0625, -5.125, 1.5], [-5.1875, 3.4375, -5.5, 1.5625], [-4.5, 3.125, -5.125, 1.5], [-3.6875, 2.0, -4.625, 1.0],
        [-4.1875, 2.375, -4.9375, 1.125], [-4.25, 2.5, -5.0, 1.1875], [-3.75, 2.25, -4.6875, 1.125], [-4.125, 2.75, -4.875, 1.375],
        [-4.0625, 2.125, -4.875, 1.0], [-3.8125, 2.125, -4.6875, 1.0625], [-4.625, 3.0625, -5.1875, 1.4375], [-4.25, 2.625, -5.0, 1.25],
        [-4.0625, 2.25, -4.875, 1.1875], [-4.5, 2.9375, -5.125, 1.375], [-5.25, 3.0625, -5.5625, 1.3125], [-5.125, 3.0, -5.5, 1.25]]

    func testNoModelChangesNothing() throws {
        XCTAssertTrue(FilmStock.all.allSatisfy { $0.model == nil })
        XCTAssertEqual(FilmStock.all.count, digestsBefore.count)
        for (s, before) in zip(FilmStock.all, digestsBefore) {
            XCTAssertEqual(digest(try render(swatches + greys, recipe(s), stock: s, grain: true, seed: 7)), before, s.id)
        }
        for (s, before) in zip(FilmStock.all, latitudeBefore) {
            let a = s.latitude(), b = s.latitude(strength: 0.5, push: 1, whites: 0.5)
            XCTAssertEqual([a.lowerBound, a.upperBound, b.lowerBound, b.upperBound], before, s.id)
        }
    }

    func testGPUMatchesTheSwiftModel() throws {
        let stock = modelled, m = stock.model!
        let px = try render(swatches, recipe(stock), stock: stock)
        var moved = 0.0
        for (i, c) in swatches.enumerated() {
            let expected = display(m.apply(asRead(c), strength: 1)), plain = display(asRead(c))
            for ch in 0..<3 {
                XCTAssertEqual(Double(px[i * 4 + ch]), expected[ch], accuracy: 2e-3, "swatch \(i) channel \(ch)")
                moved = max(moved, abs(expected[ch] - plain[ch]))
            }
        }
        XCTAssertGreaterThan(moved, 0.05)          // the model really moves these colours
    }

    /// Curves that bend sharply all through the mid tones, steep (2.0) and shallow (0.2) in turn every quarter of a decade, and
    /// 0.6 round mid grey. Subtracting mid grey's density cancels only a shift where the slope is γ, so here a table lookup off by
    /// one cell (0.02 in L) moves the print by several hundredths: far past the tolerance.
    func testGPUFollowsTheCurvesCellByCell() throws {
        let knots: [Double] = [-3, -2, -1.75, -1.5, -1.25, -1, -0.75, -0.5, -0.25, -0.15, 0.15, 0.25, 0.5, 0.75, 1, 1.25, 2]
        var curve: [[Double]] = [[-3, 0.2]], steep = true
        for (a, b) in zip(knots, knots.dropFirst()) {
            let slope = a == -0.15 ? 0.6 : (steep ? 2.0 : 0.2)
            if a != -0.15 { steep.toggle() }
            curve.append([b, curve.last![1] + slope * (b - a)])
        }
        let stock = FilmStock.neutral200.attaching([model(curve)]), m = stock.model!
        let ramp = (-40...24).map { SIMD3<Float>(repeating: 0.18 * pow(2, Float($0) / 8)) }   // -5 to +3 stops, 1/8 stop apart
        let px = try render(ramp, recipe(stock), stock: stock)
        for (i, c) in ramp.enumerated() {
            let expected = display(m.apply(asRead(c), strength: 1))
            for ch in 0..<3 { XCTAssertEqual(Double(px[i * 4 + ch]), expected[ch], accuracy: 2e-3, "step \(i) channel \(ch)") }
        }
    }

    /// Strength mixes in linear light, before the display curve: half strength prints the midpoint of none and all, in linear.
    func testStrengthBlends() throws {
        let stock = modelled, m = stock.model!
        let half = try render(swatches, recipe(stock, strength: 0.5), stock: stock)
        for (i, c) in swatches.enumerated() {
            let x = asRead(c), mid = (m.apply(x, strength: 0) + m.apply(x, strength: 1)) / 2
            let blended = m.apply(x, strength: 0.5)
            for ch in 0..<3 { XCTAssertEqual(blended[ch], mid[ch], accuracy: 1e-3) }
            let expected = display(mid)
            for ch in 0..<3 { XCTAssertEqual(Double(half[i * 4 + ch]), expected[ch], accuracy: 2e-3, "swatch \(i) channel \(ch)") }
        }
        // Strength 0 is the stock without its model, bit for bit, as for every stock.
        XCTAssertEqual(try render(swatches, recipe(stock, strength: 0), stock: stock),
                       try render(swatches, recipe(.neutral200, strength: 0), stock: .neutral200))
    }

    /// The print is a positive: a rising ramp of greys gives a rising print, on the CPU and on the GPU.
    func testBrighterInBrighterOut() throws {
        let stock = modelled, m = stock.model!
        let ramp = (0..<16).map { SIMD3<Float>(repeating: 0.004 * pow(2, Float($0) * 0.6)) }   // about -5.5 to +3.5 stops round grey
        let cpu = ramp.map { m.apply(asRead($0), strength: 1) }
        for (a, b) in zip(cpu, cpu.dropFirst()) { for ch in 0..<3 { XCTAssertGreaterThan(b[ch], a[ch]) } }
        let gpu = try render(ramp, recipe(stock), stock: stock)
        for i in 1..<ramp.count { for ch in 0..<3 { XCTAssertGreaterThanOrEqual(gpu[i * 4 + ch], gpu[(i - 1) * 4 + ch]) } }
        for ch in 0..<3 { XCTAssertGreaterThan(gpu[(ramp.count - 1) * 4 + ch], gpu[ch] + 0.5) }
    }

    /// Push shifts exposure before the model: a stop of push prints as a stop of exposure.
    func testPushIsExposureBeforeTheModel() throws {
        let stock = modelled
        var exposed = recipe(stock); exposed.exposure = 1
        let pushed = try render(swatches, recipe(stock, push: 1), stock: stock), brighter = try render(swatches, exposed, stock: stock)
        for i in swatches.indices { for ch in 0..<3 { XCTAssertEqual(pushed[i * 4 + ch], brighter[i * 4 + ch], accuracy: 1e-3) } }
    }

    /// A short toe (density falling away below mid grey twice as steeply as γ) crushes the shadows sooner: the black limit moves up towards mid grey. The white limit is the S-curve's.
    func testLatitudeFollowsTheModel() {
        let plain = FilmStock.neutral200.latitude()
        let toe = FilmStock.neutral200.attaching([model([[-3, 0.1], [-0.2, 4.3], [0, 4.5], [2, 5.5]])]).latitude()
        XCTAssertGreaterThan(toe.lowerBound, plain.lowerBound + 0.5)
        // The latitude wedge and the kernel run the same model: mid grey prints mid grey either way.
        XCTAssertEqual(modelled.latitude(strength: 0).lowerBound, FilmStock.neutral200.latitude(strength: 0).lowerBound)
    }
}
