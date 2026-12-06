import XCTest
import Metal
import CoreGraphics
import simd
@testable import LatitudeKit

/// The Mixer and the Grade in the render graph (plan 6A, Task 2). Grain is off throughout.
final class RenderGraphMixerGradeTests: XCTestCase {
    private func image(_ colours: [SIMD3<Float>]) throws -> LinearImage {
        let gpu = try GPU.shared(), w = colours.count, t = try gpu.texture(width: w, height: 1)
        var px = [Float16](repeating: 1, count: w * 4)
        for (x, v) in colours.enumerated() { px[x * 4] = Float16(v.x); px[x * 4 + 1] = Float16(v.y); px[x * 4 + 2] = Float16(v.z) }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        return LinearImage(texture: t, fullSize: CGSize(width: w, height: 1))
    }
    /// One pixel per colour; returns each pixel's display RGB. `stock` defaults to the recipe's own.
    private func develop(_ colours: [SIMD3<Float>], _ recipe: Recipe, stock: FilmStock? = nil) throws -> [SIMD3<Float>] {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), img = try image(colours)
        let tex = try stock.map { try g.render(img, recipe: recipe, stock: $0, grain: false) } ?? g.render(img, recipe: recipe, grain: false)
        let px = gpu.read(tex)
        return colours.indices.map { SIMD3(px[$0 * 4], px[$0 * 4 + 1], px[$0 * 4 + 2]) }
    }
    private func with(_ change: (inout Recipe) -> Void) -> Recipe { var r = Recipe.neutral; r.film.grain = 0; change(&r); return r }
    private func grey(_ v: Float) -> SIMD3<Float> { SIMD3(repeating: v) }
    private func stops(_ k: Float) -> SIMD3<Float> { grey(0.18 * pow(2, k)) }
    private func diff(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { let d = a - b; return max(abs(d.x), abs(d.y), abs(d.z)) }
    private func spread(_ c: SIMD3<Float>) -> Float { c.max() - c.min() }
    private func decode(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    /// A black and white stock that mixes to plain luminance.
    private let mono = FilmStock(id: "test-mono", name: "Mono", contrast: 1, shoulder: 8, gains: [1, 1, 1], family: .blackAndWhite, mono: [1, 1, 1])

    private let red = SIMD3<Float>(0.5, 0.05, 0.04), blue = SIMD3<Float>(0.03, 0.06, 0.5)

    func testNeutralMixerAndGradeAreBitExact() throws {
        var s: UInt64 = 0x2545F4914F6CDD1D
        func next() -> Float { s = s &* 6364136223846793005 &+ 1442695040888963407; return Float(s >> 40) / Float(1 << 24) * 4 }
        let colours = (0..<16).map { _ in SIMD3(next(), next(), next()) }
        var touched = Recipe.neutral
        touched.mixer[.red] = MixerShift(hue: 1, saturation: -1, brightness: 1); touched.grade.shadows = GradeWheel(hue: 200, amount: 1); touched.grade.balance = 0.5
        touched.mixer = .neutral; touched.grade = .neutral
        let a = try develop(colours, .neutral), b = try develop(colours, touched)
        for i in colours.indices { XCTAssertEqual(a[i].x, b[i].x); XCTAssertEqual(a[i].y, b[i].y); XCTAssertEqual(a[i].z, b[i].z) }
    }

    func testBalanceAloneIsBitExact() throws {
        let colours = [red, blue, grey(0.18), grey(2)]
        let a = try develop(colours, .neutral), b = try develop(colours, with { $0.grade.balance = 0.7 })
        for i in colours.indices { XCTAssertEqual(a[i].x, b[i].x); XCTAssertEqual(a[i].y, b[i].y); XCTAssertEqual(a[i].z, b[i].z) }
    }

    func testOKLabRoundTrips() {
        for x in [SIMD3<Float>(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1), SIMD3(1, 1, 1), SIMD3(0.18, 0.18, 0.18), SIMD3(0.3, 0.1, 0.02)] {
            let back = OKLab.p3(OKLab.lab(x))
            XCTAssertLessThan(diff(back, x), 1e-5, "\(x)")
        }
        let w = OKLab.lab(SIMD3(1, 1, 1))
        XCTAssertEqual(w.x, 1, accuracy: 1e-3); XCTAssertEqual(w.y, 0, accuracy: 1e-3); XCTAssertEqual(w.z, 0, accuracy: 1e-3)
    }

    func testRedSaturationDownTurnsRedGreyAndLeavesBlue() throws {
        let r = with { $0.mixer[.red].saturation = -1 }
        let out = try develop([red, blue], r), plain = try develop([red, blue], with { _ in })
        XCTAssertGreaterThan(spread(plain[0]), 0.1)
        XCTAssertLessThan(spread(out[0]), 0.01)
        XCTAssertLessThan(diff(out[1], plain[1]), 1.0 / 255)
    }

    func testMixerHueKeepsBrightness() throws {
        let out = try develop([red], with { $0.mixer[.red].hue = 1 })[0], plain = try develop([red], with { _ in })[0]
        XCTAssertGreaterThan(diff(out, plain), 0.05)
        func l(_ c: SIMD3<Float>) -> Float { OKLab.lab(SIMD3(decode(c.x), decode(c.y), decode(c.z))).x }
        XCTAssertEqual(l(out), l(plain), accuracy: 0.02)
    }

    func testMixerLeavesGreysAlone() throws {
        let greys = (0..<12).map { grey(0.01 + Float($0) * 0.18) }
        let r = with { r in for b in MixerBand.allCases { r.mixer[b] = MixerShift(hue: 1, saturation: 1, brightness: 1) } }
        let out = try develop(greys, r), plain = try develop(greys, with { _ in })
        for i in greys.indices { XCTAssertLessThan(diff(out[i], plain[i]), 1.0 / 255, "\(greys[i])") }
    }

    func testBandsBlendAcrossTheSeam() throws {
        let colours = [320, 340, 355, 5, 20].map { h -> SIMD3<Float> in
            let r = Float(h) * .pi / 180
            return OKLab.p3(SIMD3(0.6, 0.12 * cos(r), 0.12 * sin(r)))
        }
        let up = try develop(colours, with { $0.mixer[.magenta].brightness = 1 }), plain = try develop(colours, with { _ in })
        let gain = up.indices.map { up[$0].sum() - plain[$0].sum() }
        // 320 degrees is still climbing towards the Magenta centre (328), so the fall starts at 340 and runs across the seam.
        XCTAssertGreaterThan(gain[0], gain[3])
        XCTAssertGreaterThan(gain[2], 0); XCTAssertGreaterThan(gain[2], gain[3])   // 355 to 5 degrees crosses the wrap
        for i in 2..<gain.count { XCTAssertLessThanOrEqual(gain[i], gain[i - 1] + 1e-4, "\(gain)") }
    }

    func testMixerWorksBeforeMono() throws {
        let plain = try develop([red], with { _ in }, stock: mono)[0]
        let up = try develop([red], with { $0.mixer[.red].brightness = 1 }, stock: mono)[0]
        XCTAssertGreaterThan(up.y, plain.y)
        XCTAssertLessThan(spread(up), 1.0 / 255); XCTAssertLessThan(spread(plain), 1.0 / 255)
    }

    /// The five shipped black and white stocks, by id, so a renamed id fails here instead of falling back to Neutral 200.
    private func monoStocks() -> [FilmStock] {
        ["grit-400", "slate-400", "silk-100", "onyx-100", "umber-100"].map { id in
            let s = FilmStock.stock(id: id)
            XCTAssertEqual(s.id, id); XCTAssertNotNil(s.mono); XCTAssertEqual(s.saturation, 0)
            return s
        }
    }

    /// Their film saturation is 0, which greys the picture before the Mixer; the Mixer must still filter by colour.
    func testRedBrightnessLightensRedOnEveryBlackAndWhiteStock() throws {
        let patches = [red, grey(0.18)]
        for stock in monoStocks() {
            var r = with { _ in }; r.film.stockID = stock.id
            let plain = try develop(patches, r, stock: stock)
            r.mixer[.red].brightness = 1
            let up = try develop(patches, r, stock: stock)
            XCTAssertGreaterThan(up[0].y - plain[0].y, 0.05, stock.id)          // the red patch is visibly lighter
            XCTAssertLessThan(diff(up[1], plain[1]), 1.0 / 255, stock.id)      // the grey patch does not move
        }
    }

    /// A tiny Mixer move is a tiny change on every stock, black and white included: no jump as the Mixer comes on.
    func testATinyMixerMoveIsATinyChangeOnEveryStock() throws {
        let patches = [red, blue, SIMD3<Float>(0.1, 0.4, 0.08), SIMD3(0.4, 0.3, 0.05), grey(0.18), grey(2)]
        for stock in FilmStock.all {
            var r = with { _ in }; r.film.stockID = stock.id
            let plain = try develop(patches, r, stock: stock)
            for b in MixerBand.allCases { r.mixer[b] = MixerShift(hue: 0.001, saturation: 0.001, brightness: 0.001) }
            let nudged = try develop(patches, r, stock: stock)
            for i in patches.indices { XCTAssertLessThan(diff(nudged[i], plain[i]), 2.0 / 255, "\(stock.id) \(patches[i])") }
        }
        // And the change grows with the move on black and white: 0.001, 0.01, 0.1 of red brightness on Slate 400.
        let hamp = FilmStock.stock(id: "slate-400")
        let steps = try [0.0, 0.001, 0.01, 0.1].map { v -> Float in
            try develop([red], with { $0.film.stockID = hamp.id; $0.mixer[.red].brightness = v }, stock: hamp)[0].y
        }
        XCTAssertLessThan(steps[1] - steps[0], 1.0 / 255)
        for i in 1..<steps.count { XCTAssertGreaterThanOrEqual(steps[i], steps[i - 1]) }
        XCTAssertGreaterThan(steps[3], steps[0])
    }

    func testShadowWheelTintsShadowsNotHighlights() throws {
        let r = with { $0.grade.shadows = GradeWheel(hue: 264, amount: 1) }
        let out = try develop([stops(-4), stops(2)], r), plain = try develop([stops(-4), stops(2)], with { _ in })
        XCTAssertGreaterThan(out[0].z - out[0].x, 0.02)
        XCTAssertLessThan(diff(out[1], plain[1]), 2.0 / 255)
    }

    func testBalanceMovesTheSplit() throws {
        let tint = try [-1.0, 0, 1].map { b -> Float in
            let c = try develop([stops(0)], with { $0.grade.highlights = GradeWheel(hue: 60, amount: 1); $0.grade.balance = b })[0]
            return c.x - c.z
        }
        // Mid grey sits at 0 stops: the highlight weight is 0 there until balance pushes it up, so the first step is flat.
        XCTAssertLessThanOrEqual(tint[0], tint[1]); XCTAssertLessThan(tint[1], tint[2])
    }

    func testGradeTonesBlackAndWhite() throws {
        let c = try develop([stops(1)], with { $0.grade.highlights = GradeWheel(hue: 60, amount: 1) }, stock: mono)[0]
        XCTAssertGreaterThan(c.x, c.z)
    }

    func testExtremesStayFinite() throws {
        let r = with { r in
            for b in MixerBand.allCases { r.mixer[b] = MixerShift(hue: 1, saturation: 1, brightness: 1) }
            r.grade = Grade(shadows: GradeWheel(hue: 10, amount: 1), midtones: GradeWheel(hue: 130, amount: 1), highlights: GradeWheel(hue: 250, amount: 1), balance: 1)
        }
        for c in try develop([grey(65504), grey(0), SIMD3(-0.01, 0.2, 0.3), SIMD3(1e-6, 0, 0)], r) {
            XCTAssertTrue(c.x.isFinite && c.y.isFinite && c.z.isFinite, "\(c)")
        }
    }
}
