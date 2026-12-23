import XCTest
import Metal
import CoreGraphics
@testable import LatitudeKit

/// The film stage of plan 3B: saturation, mono, tints, fade and push, on synthetic pictures.
final class RenderGraphFilmTests: XCTestCase {
    /// Greys from black to well over white, then colours.
    private let ramp: [SIMD3<Float>] = [0, 1e-4, 0.01, 0.045, 0.09, 0.18, 0.36, 0.72, 1.44, 8].map { SIMD3(repeating: $0) }
        + [SIMD3(0.3, 0.1, 0.05), SIMD3(0.05, 0.2, 0.1), SIMD3(0.04, 0.08, 0.4), SIMD3(2, 1.5, 0.2), SIMD3(0.9, 0.02, 0.6), SIMD3(0.12, 0.18, 0.2)]
    /// Recipe.neutral on `ramp` with grain on and seed 7, as stored when bright hues were first held (its greys are plan 3A's): half-float bit patterns, RGBA.
    private let neutralBefore: [UInt16] = [0x1574, 0x1574, 0x1574, 0x3c00, 0x0000, 0x0000, 0x0000, 0x3c00, 0x28a3, 0x28a3, 0x28a3, 0x3c00, 0x317a, 0x317a, 0x317a, 0x3c00, 0x34bd, 0x34bd, 0x34bd, 0x3c00, 0x3771, 0x3771, 0x3771, 0x3c00, 0x395e, 0x395e, 0x395e, 0x3c00, 0x3af3, 0x3af3, 0x3af3, 0x3c00, 0x3c00, 0x3c00, 0x3c00, 0x3c00, 0x3bfa, 0x3bfa, 0x3bfa, 0x3c00, 0x38e9, 0x3533, 0x3220, 0x3c00, 0x3208, 0x37d5, 0x350f, 0x3c00, 0x30ee, 0x347b, 0x3991, 0x3c00, 0x3c00, 0x3b6e, 0x37db, 0x3c00, 0x3b4c, 0x2d08, 0x3a34, 0x3c00, 0x35d0, 0x377c, 0x37f4, 0x3c00]

    private func image(_ colours: [SIMD3<Float>]) throws -> LinearImage {
        let gpu = try GPU.shared(), w = colours.count, t = try gpu.texture(width: w, height: 1)
        var px = [Float16](repeating: 1, count: w * 4)
        for x in 0..<w { px[x*4] = Float16(colours[x].x); px[x*4+1] = Float16(colours[x].y); px[x*4+2] = Float16(colours[x].z) }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        return LinearImage(texture: t, fullSize: CGSize(width: w, height: 1))
    }
    private func bits(_ colours: [SIMD3<Float>], _ recipe: Recipe, grain: Bool = false, seed: UInt32 = 0) throws -> [UInt16] {
        let gpu = try GPU.shared()
        return gpu.read(try RenderGraph(gpu: gpu).render(try image(colours), recipe: recipe, grain: grain, seed: seed)).map { Float16($0).bitPattern }
    }
    private func develop(_ colours: [SIMD3<Float>], _ recipe: Recipe) throws -> [SIMD3<Float>] {
        let gpu = try GPU.shared()
        let px = gpu.read(try RenderGraph(gpu: gpu).render(try image(colours), recipe: recipe, grain: false))
        return colours.indices.map { SIMD3(px[$0 * 4], px[$0 * 4 + 1], px[$0 * 4 + 2]) }
    }
    private func film(_ id: String, _ change: (inout Recipe) -> Void = { _ in }) -> Recipe {
        var r = Recipe.neutral; r.film = .picking(.stock(id: id)); change(&r); return r
    }
    private func luminance(_ v: SIMD3<Float>) -> Float { 0.2290 * v.x + 0.6917 * v.y + 0.0793 * v.z }

    func testNeutralRendersExactlyAsBefore() throws {
        XCTAssertEqual(try bits(ramp, .neutral, grain: true, seed: 7), neutralBefore)
    }
    func testStrengthZeroMatchesNeutralExactlyForEveryStock() throws {
        let neutral = try bits(ramp, .neutral)
        for s in FilmStock.all {
            XCTAssertEqual(try bits(ramp, film(s.id) { $0.film.strength = 0 }), neutral, s.id)
        }
    }
    private func hue(_ e: SIMD3<Float>) -> Float {
        func decode(_ x: Float) -> Float { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return OKLab.lch(SIMD3(decode(e.x), decode(e.y), decode(e.z))).z
    }
    /// A sunset, a lit face and a sky two stops over keep their hue. The curve alone turned them 28 to 46 degrees.
    func testBrightColoursHoldTheirHueOnEveryFilm() throws {
        for degrees in [50.0, 60, 240] {
            let a = Float(degrees * .pi / 180), c = OKLab.p3(SIMD3(0.62, 0.12 * cos(a), 0.12 * sin(a)))
            for s in FilmStock.all where s.mono == nil {
                let px = try develop([c, c * 4], film(s.id)), turn = abs(hue(px[0]) - hue(px[1]))
                XCTAssertLessThan(min(turn, 360 - turn), 20, "\(s.id) at \(degrees)")
            }
        }
    }
    /// The swatches' copy of a film's hues is the shader's: turning the light first and rendering without them gives the same picture.
    func testTheCPUTurnsHuesAsTheShaderDoes() throws {
        let hues = FilmStock.stock(id: "crimson-64").hues, gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu)
        let turning = FilmStock(id: "t", name: "t", contrast: 1, shoulder: 8, gains: [1, 1, 1], hues: hues)
        let colours = MixerBand.allCases.map { b -> SIMD3<Float> in
            let a = Float((b.hue + 9) * .pi / 180); return OKLab.p3(SIMD3(0.6, 0.08 * cos(a), 0.08 * sin(a)))
        }
        let shader = gpu.read(try graph.render(try image(colours), recipe: .neutral, stock: turning, grain: false))
        let cpu = gpu.read(try graph.render(try image(colours.map(turning.turned)), recipe: .neutral, stock: .neutral200, grain: false))
        for (a, b) in zip(shader, cpu) { XCTAssertEqual(a, b, accuracy: 0.004) }
    }
    func testBlackAndWhiteStaysGreyWithSaturationAndVibranceUp() throws {
        for px in try develop(ramp, film("grit-400") { $0.saturation = 1; $0.vibrance = 1 }) {
            XCTAssertEqual(px.x, px.y, accuracy: 1.0 / 1024); XCTAssertEqual(px.y, px.z, accuracy: 1.0 / 1024)
        }
    }
    /// Mono comes after the Colour tools: turned up, they cannot colour a tinted black and white beyond its own tint.
    func testSepiaIsUnchangedBySaturationAndVibrance() throws {
        let mild: [SIMD3<Float>] = [SIMD3(0.2, 0.18, 0.16), SIMD3(0.1, 0.12, 0.14), SIMD3(0.4, 0.38, 0.33), SIMD3(repeating: 0.18)]
        let plain = try develop(mild, film("umber-100")), turnedUp = try develop(mild, film("umber-100") { $0.saturation = 1; $0.vibrance = 1 })
        for (a, b) in zip(plain, turnedUp) {
            XCTAssertEqual(a.x, b.x, accuracy: 1.0 / 512); XCTAssertEqual(a.y, b.y, accuracy: 1.0 / 512); XCTAssertEqual(a.z, b.z, accuracy: 1.0 / 512)
        }
    }
    /// The most saturated stock keeps a strong red shaded, not flat: its other channels stay open and a darker red stays darker.
    func testStrongRedsKeepTheirShadingOnVelvet() throws {
        let px = try develop([SIMD3(0.5, 0.08, 0.06), SIMD3(0.35, 0.056, 0.042)], film("canyon-50"))
        XCTAssertLessThan(px[0].x, 0.97); XCTAssertGreaterThan(px[0].y, 0.08)
        XCTAssertGreaterThan(px[0].x - px[1].x, 0.04)
    }
    /// Black and white stocks see colour differently: Across darkens a blue sky against Tab.
    func testBlackAndWhiteStocksMixColourDifferently() throws {
        let sky = SIMD3<Float>(0.12, 0.20, 0.36)
        XCTAssertLessThan(try develop([sky], film("onyx-100"))[0].x + 0.05, try develop([sky], film("silk-100"))[0].x)
    }
    func testTintedMonoIsWarmForSepia() throws {
        let px = try develop([SIMD3(repeating: 0.18)], film("umber-100"))[0]
        XCTAssertGreaterThan(px.x, px.y); XCTAssertGreaterThan(px.y, px.z)
    }
    func testFadeLiftsBlack() throws {
        let e = try develop([.zero], film("neutral-200") { $0.film.fade = 1 })[0]
        func decode(_ x: Float) -> Float { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        for c in [e.x, e.y, e.z] { XCTAssertEqual(decode(c), 0.08, accuracy: 0.005) }
    }
    func testPushOneStopBrightensMidGreyLikeExposure() throws {
        let pushed = luminance(try develop([SIMD3(repeating: 0.18)], film("neutral-200") { $0.film.push = 1 })[0])
        let exposed = luminance(try develop([SIMD3(repeating: 0.18)], film("neutral-200") { $0.exposure = 1 })[0])
        XCTAssertEqual(pushed, exposed, accuracy: exposed * 0.02)
    }
    func testEveryStockStaysFiniteAndInRange() throws {
        let inputs: [SIMD3<Float>] = [0, 1e-7, 0.18, 1, 64, 65504, .infinity, .nan].map { SIMD3(repeating: $0) }
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu)
        for s in FilmStock.all { for push in [-2.0, 2.0] {
            let px = gpu.read(try g.render(try image(inputs), recipe: film(s.id) { $0.film.push = push }, seed: 3))
            for v in px { XCTAssertTrue(v.isFinite && v >= 0 && v <= 1, "\(s.id) push \(push): \(v)") }
        } }
    }
}
