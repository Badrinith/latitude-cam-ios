import XCTest
import Metal
import CoreGraphics
@testable import LatitudeKit

/// White balance, Light and Colour in the one render graph (plan 3A, Task 3). Grain is off unless a test says otherwise.
final class RenderGraphToolsTests: XCTestCase {
    /// A w x h linear image, each pixel given by `pixel(x, y)`.
    private func image(_ w: Int, _ h: Int, _ pixel: (Int, Int) -> SIMD3<Float>) throws -> LinearImage {
        let gpu = try GPU.shared(), t = try gpu.texture(width: w, height: h)
        var px = [Float16](repeating: 1, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let v = pixel(x, y), i = (y * w + x) * 4
            px[i] = Float16(v.x); px[i+1] = Float16(v.y); px[i+2] = Float16(v.z)
        } }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        return LinearImage(texture: t, fullSize: CGSize(width: w, height: h))
    }
    /// One pixel per colour, in a row; returns each pixel's display RGB.
    private func develop(_ colours: [SIMD3<Float>], _ recipe: Recipe, asShot: WhitePoint = .d65) throws -> [SIMD3<Float>] {
        let gpu = try GPU.shared()
        let px = gpu.read(try RenderGraph(gpu: gpu).render(try image(colours.count, 1) { x, _ in colours[x] }, recipe: recipe, asShot: asShot, grain: false))
        return colours.indices.map { SIMD3(px[$0 * 4], px[$0 * 4 + 1], px[$0 * 4 + 2]) }
    }
    private func grey(_ v: Float) -> SIMD3<Float> { SIMD3(repeating: v) }
    /// Grey patches at -6...+4 stops from mid grey: `patch(k)` is k stops.
    private let stops = Array(-6...4)
    private func patches(_ r: Recipe) throws -> [Int: Float] {
        let out = try develop(stops.map { grey(0.18 * pow(2, Float($0))) }, r)
        return Dictionary(uniqueKeysWithValues: zip(stops, out.map(\.y)))
    }
    private func srgb(_ linear: Double) -> Float { Float(linear <= 0.0031308 ? 12.92 * linear : 1.055 * pow(linear, 1 / 2.4) - 0.055) }
    private func with(_ change: (inout Recipe) -> Void) -> Recipe { var r = Recipe.neutral; r.film.grain = 0; change(&r); return r }
    private func everyTool(_ v: Double, kelvin: Double?) -> Recipe {
        with { r in
            r.contrast = v; r.highlights = v; r.shadows = v; r.whites = v; r.blacks = v
            r.tint = v; r.vibrance = v; r.saturation = v; r.temperature = kelvin
        }
    }
    /// splitmix64: the same numbers every run, so a failure can be repeated.
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64 = 0x2545F4914F6CDD1D
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }
    private func noiseValues(_ count: Int) -> [SIMD3<Float>] {
        var g = Seeded()
        return (0..<count).map { _ in SIMD3<Float>(.random(in: 0...2, using: &g), .random(in: 0...2, using: &g), .random(in: 0...2, using: &g)) }
    }
    private func noise(_ w: Int, _ h: Int) throws -> LinearImage {
        let values = noiseValues(w * h)
        return try image(w, h) { x, y in values[y * w + x] }
    }

    func testContrastSpreadsAroundMidGrey() throws {
        let plain = try patches(with { _ in }), hard = try patches(with { $0.contrast = 1 })
        XCTAssertLessThanOrEqual(hard[-2]!, plain[-2]! - 0.02)
        XCTAssertGreaterThanOrEqual(hard[2]!, plain[2]! + 0.02)
        XCTAssertEqual(hard[0]!, plain[0]!, accuracy: 0.004)
    }
    func testShadowsLiftOnlyTheShadows() throws {
        let plain = try patches(with { _ in }), lifted = try patches(with { $0.shadows = 1 })
        XCTAssertGreaterThanOrEqual(lifted[-3]!, plain[-3]! + 0.05)
        XCTAssertEqual(lifted[2]!, plain[2]!, accuracy: 0.002)
    }
    func testHighlightsPullOnlyTheHighlights() throws {
        let plain = try patches(with { _ in }), pulled = try patches(with { $0.highlights = -1 })
        XCTAssertLessThanOrEqual(pulled[2]!, plain[2]! - 0.03)
        XCTAssertEqual(pulled[-3]!, plain[-3]!, accuracy: 0.002)
    }
    func testWhitesMoveTheWhitePointNotMidGrey() throws {
        let r = with { $0.whites = 1 }
        let plain = try develop([grey(0.18 * pow(2, 2.5)), grey(0.18)], with { _ in })
        let whiter = try develop([grey(0.18 * pow(2, 2.5)), grey(0.18)], r)
        XCTAssertGreaterThan(whiter[0].y, plain[0].y + 0.005)
        XCTAssertEqual(whiter[1].y, plain[1].y, accuracy: 0.004)
    }
    func testBlacksLiftBlack() throws {
        XCTAssertEqual(try develop([grey(0)], with { $0.blacks = 1 })[0].y, srgb(0.04), accuracy: 0.004)
        let plain = try patches(with { _ in }), deeper = try patches(with { $0.blacks = -1 })
        XCTAssertLessThanOrEqual(deeper[-5]!, plain[-5]! - 0.01)
    }
    func testSaturationMinusOneIsGrey() throws {
        let c = try develop([SIMD3(0.3, 0.18, 0.1)], with { $0.saturation = -1 })[0]
        XCTAssertEqual(c.x, c.y, accuracy: 0.002); XCTAssertEqual(c.y, c.z, accuracy: 0.002)
    }
    func testVibranceFavoursMutedColours() throws {
        let muted = SIMD3<Float>(0.2, 0.18, 0.16), vivid = SIMD3<Float>(0.4, 0.18, 0.03)
        func spread(_ c: SIMD3<Float>) -> Float { c.max() - c.min() }
        let before = try develop([muted, vivid], with { _ in }), after = try develop([muted, vivid], with { $0.vibrance = 1 })
        XCTAssertGreaterThan(spread(after[0]) / spread(before[0]), spread(after[1]) / spread(before[1]))
    }
    func testWarmerTemperatureThroughTheGraph() throws {
        let c = try develop([grey(0.18)], with { $0.temperature = 8000 }, asShot: .d65)[0]
        XCTAssertGreaterThan(c.x, c.z)
    }
    func testWhiteBalanceAtAsShotIsBitIdentical() throws {
        // At as shot (no temperature, no tint) the as-shot white changes nothing: the editor opens on the viewfinder's look.
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), img = try noise(64, 48), r = with { _ in }
        let tungsten = WhitePoint(xy: WhiteBalance.locus(3200), kelvin: 3200)
        let plain = gpu.read(try g.render(img, recipe: r))
        XCTAssertTrue(gpu.read(try g.render(img, recipe: r, asShot: tungsten)) == plain)
        XCTAssertTrue(gpu.read(try g.render(img, recipe: r, asShot: .d65)) == plain)
    }
    func testEveryToolAtItsEndStaysFinite() throws {
        let inputs: [SIMD3<Float>] = [grey(0), grey(1e-7), grey(0.18), grey(1000), grey(.infinity), SIMD3(.infinity, 0, 0), SIMD3(0, 0, .infinity)]
        for v in [1.0, -1.0] { for kelvin in [2000.0, 12000] {
            for c in try develop(inputs, everyTool(v, kelvin: kelvin), asShot: WhitePoint(xy: WhiteBalance.locus(4000), kelvin: 4000)) {
                for x in [c.x, c.y, c.z] {
                    XCTAssertTrue(x.isFinite && (0...1).contains(x), "tools \(v), \(kelvin) K: \(c)")
                }
            }
            // Blown light must come out bright: no black holes. (Tint at its end tints it, so the brightest channel is the test.)
            let blown = try develop([grey(.infinity)], everyTool(v, kelvin: kelvin), asShot: WhitePoint(xy: WhiteBalance.locus(4000), kelvin: 4000))[0]
            XCTAssertGreaterThanOrEqual(blown.max(), 0.9, "tools \(v), \(kelvin) K: \(blown)")
        } }
    }
    func testATileGetsTheSameResultAsTheWholeWithEveryToolOn() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), seed: UInt32 = 0x9E3779B9
        var r = everyTool(0.6, kelvin: 7200); r.highlights = -0.7; r.blacks = -0.4; r.film.grain = 1
        r.curve = ToneCurves(all: [0, 0.3, 0.55, 0.8, 1], red: [0, 0.2, 0.5, 0.8, 1], green: ToneCurves.identity, blue: [0, 0.3, 0.5, 0.7, 1])
        let asShot = WhitePoint(xy: WhiteBalance.locus(4500), kelvin: 4500)
        let values = noiseValues(128 * 64)
        let whole = gpu.read(try g.render(try image(128, 64) { x, y in values[y * 128 + x] }, recipe: r, asShot: asShot, seed: seed))
        let cut = try image(32, 32) { x, y in values[(19 + y) * 128 + 45 + x] }
        let tile = LinearImage(texture: cut.texture, fullSize: CGSize(width: 128, height: 64))
        let part = gpu.read(try g.render(tile, recipe: r, asShot: asShot, frame: CGRect(x: 45, y: 19, width: 32, height: 32), seed: seed))
        var worst: Float = 0
        for y in 0..<32 { for x in 0..<32 { for c in 0..<3 {
            worst = max(worst, abs(part[(y * 32 + x) * 4 + c] - whole[((19 + y) * 128 + 45 + x) * 4 + c]))
        } } }
        XCTAssertLessThan(worst, 0.001)
    }
    func testScreenDevelopWithEveryToolIsUnder100ms() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), img = try noise(2048, 1536)
        var r = everyTool(0.5, kelvin: 7000); r.film.grain = 1
        let asShot = WhitePoint(xy: WhiteBalance.locus(4500), kelvin: 4500)
        _ = try g.render(img, recipe: r, asShot: asShot, seed: 7)                  // warm-up
        var times: [Double] = []
        for _ in 0..<5 {
            let start = Date()
            _ = try g.render(img, recipe: r, asShot: asShot, seed: 7)
            times.append(Date().timeIntervalSince(start))
        }
        let median = times.sorted()[2]
        XCTAssertLessThan(median, 0.100)
    }

    func testTemperatureAtAsShotWithZeroTintIsThePlainRender() throws {
        let asShot = WhitePoint(xy: WhiteBalance.locus(4300), kelvin: 4300)
        let colours = [SIMD3<Float>(0.3, 0.18, 0.1), grey(0.18), SIMD3(0.05, 0.2, 0.4)]
        let plain = try develop(colours, with { _ in }, asShot: asShot)
        let set = try develop(colours, with { $0.temperature = 4300; $0.tint = 0 }, asShot: asShot)
        for (a, b) in zip(plain, set) { XCTAssertLessThan(max(abs(a.x - b.x), abs(a.y - b.y), abs(a.z - b.z)), 1e-3) }
    }
    func testWhitesUpOnALowShoulderStockStaysSane() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu)
        let low = FilmStock(id: "low", name: "Low", contrast: 1, shoulder: 4, gains: SIMD3(1, 1, 1))
        let levels = (-4...4).map { 0.18 * pow(2, Float($0)) }
        let px = gpu.read(try g.render(try image(levels.count, 1) { x, _ in grey(levels[x]) }, recipe: with { $0.whites = 1 }, stock: low, grain: false))
        var last: Float = -1
        for i in levels.indices {
            let y = px[i * 4 + 1]
            XCTAssertTrue(y.isFinite && (0...1).contains(y) && y >= last, "patch \(i): \(y) after \(last)")
            last = y
        }
        XCTAssertGreaterThan(last, 0.9)
    }
    func testRedCurveWarmsGrey() throws {
        let c = try develop([grey(0.18)], with { $0.curve.red = [0, 0.4, 0.7, 0.9, 1] })[0]
        XCTAssertGreaterThan(c.x, c.y + 0.02)
        XCTAssertEqual(c.y, c.z, accuracy: 0.002)
    }
    func testTheCurveActsOnDisplayValues() throws {
        let pts: [Double] = [0, 0.25, 0.6, 0.75, 1]
        let out = try develop([grey(0.18)], with { $0.curve.all = pts })[0].y
        let fine = ToneCurve.lut(pts, size: 4097)
        XCTAssertEqual(out, fine[Int((srgb(0.18) * 4096).rounded())], accuracy: 0.005)
        XCTAssertGreaterThan(out, srgb(0.18) + 0.05)
    }
}
