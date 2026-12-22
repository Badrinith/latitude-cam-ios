import XCTest
import Metal
import simd
@testable import LatitudeKit

/// Format 11's tools: each does what its name says, nothing when it is off, and older looks keep their bytes.
final class NewToolsTests: XCTestCase {
    private let w = 240, h = 180

    private func image(_ gpu: GPU, _ colour: (Int, Int) -> SIMD3<Float>) throws -> LinearImage {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: w, height: h, mipmapped: false)
        d.storageMode = .shared; d.usage = .shaderRead
        let t = try XCTUnwrap(gpu.device.makeTexture(descriptor: d))
        let px = (0..<h).flatMap { y in (0..<w).map { x in SIMD4<Float16>(SIMD4(colour(x, y), 1)) } }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        return LinearImage(texture: t, fullSize: CGSize(width: w, height: h))
    }
    private func matte(_ gpu: GPU, _ value: (Int, Int) -> Float) throws -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: w, height: h, mipmapped: false)
        d.storageMode = .shared; d.usage = .shaderRead
        let t = try XCTUnwrap(gpu.device.makeTexture(descriptor: d)), px = (0..<h).flatMap { y in (0..<w).map { x in value(x, y) } }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 4) }
        return t
    }
    private var clean: Recipe { var r = Recipe.neutral; r.film.grain = 0; return r }
    private func draw(_ recipe: Recipe, _ img: LinearImage, _ mattes: MaskMattes = .none) throws -> [Float] {
        let gpu = try GPU.shared()
        return gpu.read(try RenderGraph(gpu: gpu).render(img, recipe: recipe, seed: 3, mattes: mattes))
    }
    private func at(_ p: [Float], _ x: Int, _ y: Int) -> SIMD3<Float> { let i = (y * w + x) * 4; return SIMD3(p[i], p[i + 1], p[i + 2]) }

    func testEveryNewValueIsKeptAndANewlessLookWritesNoneOfTheKeys() throws {
        var r = Recipe.neutral
        let plain = String(decoding: try r.encoded(), as: UTF8.self)
        for key in ["mono", "roughness", "halation", "blur", "focus", "shape", "opacity"] {
            XCTAssertFalse(plain.contains("\"\(key)\""), key)
        }
        XCTAssertFalse(r.usesFormat11)
        r.brightness = 0.2; r.mono = 0.5; r.film.roughness = 0.3; r.effects.halation = 0.4; r.effects.border = .film
        r.detail.blur = 0.6; r.detail.focus = 0.7; r.grade.midtones.brightness = -0.2
        var m = Mask.newShape(.linear); m.shape = [0.1, 0.2, 0.3, 0.4]; m.local.brightness = 0.5
        r.masks = [m, Mask.newShape(.radial)]; r.spots = [RetouchSpot(opacity: 0.4)]
        XCTAssertEqual(try Recipe(data: r.encoded()), r)
        XCTAssertTrue(r.usesFormat11)
        XCTAssertThrowsError(try Recipe(data: Data(String(decoding: r.encoded(), as: UTF8.self).replacingOccurrences(of: "[0.1,0.2,0.3,0.4]", with: "[0.1]").utf8)))
    }

    func testBrightnessMovesTheMiddleAndLeavesTheEnds() throws {
        let gpu = try GPU.shared(), img = try image(gpu) { x, _ in SIMD3(repeating: x < 80 ? 0.0005 : x < 160 ? 0.12 : 20) }
        var r = clean; r.brightness = 0.6
        let a = try draw(clean, img), b = try draw(r, img)
        XCTAssertGreaterThan(at(b, 120, 90).y, at(a, 120, 90).y + 0.05)
        for x in [20, 220] { XCTAssertEqual(at(b, x, 90).y, at(a, x, 90).y, accuracy: 0.004) }
    }

    func testBlackAndWhiteIsGreyAndZoneBrightnessReachesItsZone() throws {
        let gpu = try GPU.shared(), img = try image(gpu) { x, _ in x < 120 ? [0.5, 0.1, 0.05] : [0.004, 0.006, 0.01] }
        var r = clean; r.mono = 1
        let grey = at(try draw(r, img), 40, 90)
        XCTAssertEqual(grey.x, grey.z, accuracy: 0.004)
        r = clean; r.grade.shadows.brightness = 1
        let a = try draw(clean, img), b = try draw(r, img)
        XCTAssertGreaterThan(at(b, 200, 90).y, at(a, 200, 90).y * 1.2)
        XCTAssertLessThan(abs(at(b, 40, 90).x - at(a, 40, 90).x), 0.12)
    }

    func testGradientFadesAlongItsLineAndAnOvalStaysInside() throws {
        let gpu = try GPU.shared(), img = try image(gpu) { _, _ in SIMD3(repeating: 0.18) }, plain = try draw(clean, img)
        func change(_ m: Mask) throws -> [Float] {
            var m = m; m.local.exposure = 1
            var r = clean; r.masks = [m]
            return zip(try draw(r, img), plain).map { $0 - $1 }
        }
        let top = try change(.newShape(.linear))
        XCTAssertGreaterThan(at(top, 120, 5).y, 0.1)
        XCTAssertGreaterThan(at(top, 120, 5).y, at(top, 120, 55).y); XCTAssertGreaterThan(at(top, 120, 55).y, 0.02)
        XCTAssertEqual(at(top, 120, 120).y, 0)
        let oval = try change(.newShape(.radial))
        XCTAssertGreaterThan(at(oval, 120, 81).y, 0.1)
        for (x, y) in [(10, 81), (120, 170), (230, 10)] { XCTAssertEqual(at(oval, x, y).y, 0) }
    }

    func testLensBlurSoftensTheFarPartOnly() throws {
        let gpu = try GPU.shared(), img = try image(gpu) { x, y in SIMD3(repeating: (x / 4 + y / 4) % 2 == 0 ? 0.05 : 0.4) }
        let depth = try matte(gpu) { x, _ in x < 120 ? 1 : 0 }
        var r = clean; r.detail.blur = 1
        XCTAssertEqual(try draw(r, img), try draw(clean, img), "no depth, no blur")
        let a = try draw(clean, img), b = try draw(r, img, MaskMattes(depth: depth))
        func spread(_ p: [Float], _ xs: Range<Int>) -> Float { let v = xs.map { at(p, $0, 90).y }; return v.max()! - v.min()! }
        XCTAssertEqual(Array(b[(90 * w + 40) * 4..<(90 * w + 100) * 4]), Array(a[(90 * w + 40) * 4..<(90 * w + 100) * 4]), "the near half is untouched")
        XCTAssertLessThan(spread(b, 150..<220), spread(a, 150..<220) * 0.5)
        r.detail.focus = 0                          // focus on the far half instead
        XCTAssertLessThan(spread(try draw(r, img, MaskMattes(depth: depth)), 20..<90), spread(a, 20..<90) * 0.5)
    }

    func testLensBlurTilesMatchTheWholePicture() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(gpu) { x, y in SIMD3(repeating: (x / 5 + y / 7) % 2 == 0 ? 0.05 : 0.4) }
        let mattes = MaskMattes(depth: try matte(gpu) { x, _ in Float(x) / 240 })
        var r = clean; r.detail.blur = 1; r.effects.halation = 0.5
        let whole = gpu.read(try graph.render(img, recipe: r, seed: 3, mattes: mattes))
        let tiles = gpu.read(try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: 3, tile: 100, mattes: mattes))
        XCTAssertLessThan(zip(whole, tiles).map { abs($0 - $1) }.max()!, 2.0 / 255)
    }

    func testHalationRoughGrainFilmBorderAndHalfARepair() throws {
        let gpu = try GPU.shared()
        let light = try image(gpu) { x, y in SIMD3(repeating: hypot(Float(x) - 120, Float(y) - 90) < 12 ? 8 : 0.02) }
        var r = clean; r.effects.halation = 1
        let a = try draw(clean, light), b = try draw(r, light)
        let ring = at(b, 134, 90) - at(a, 134, 90)
        XCTAssertGreaterThan(ring.x, 0.02); XCTAssertGreaterThan(ring.x, ring.z * 2)

        let grey = try image(gpu) { _, _ in SIMD3(repeating: 0.18) }
        var grain = Recipe.neutral; grain.film.grain = 1
        var rough = grain; rough.film.roughness = 1
        XCTAssertNotEqual(try draw(grain, grey), try draw(rough, grey))

        r = clean; r.effects.border = .film
        let edge = try draw(r, grey), flat = try draw(clean, grey)
        XCTAssertEqual(at(edge, 120, 90), at(flat, 120, 90))
        XCTAssertLessThan(at(edge, 0, 1).y, 0.03)
        XCTAssertGreaterThan((0..<w).map { at(edge, $0, 6).y }.max()!, 0.7, "the holes show light")

        let speck = try image(gpu) { x, y in SIMD3(repeating: hypot(Float(x) - 60, Float(y) - 90) < 4 ? 0.02 : 0.18) }
        func mended(_ opacity: Double) throws -> Float {
            var r = clean; r.spots = [RetouchSpot(x: 0.25, y: 0.5, sx: 0.75, sy: 0.5, radius: 0.05, opacity: opacity)]
            return at(try draw(r, speck), 60, 90).y
        }
        let (none, half, full) = (try mended(0), try mended(0.5), try mended(1))
        XCTAssertEqual(none, at(try draw(clean, speck), 60, 90).y, accuracy: 0.002)
        XCTAssertGreaterThan(half, none + 0.05); XCTAssertGreaterThan(full, half + 0.05)
    }

    func testAutoLiftsADarkPictureCalmsABrightOneAndLeavesAFlatOne() {
        func picture(_ stops: ClosedRange<Double>) -> LumaImage {
            LumaImage(width: 100, height: 10, values: (0..<1000).map { Float(log2(0.18) + stops.lowerBound + (stops.upperBound - stops.lowerBound) * Double($0) / 999) })
        }
        let dark = PictureHelp.auto(picture(-7 ... -0.5)), bright = PictureHelp.auto(picture(-1 ... 4.5)), flat = PictureHelp.auto(picture(-0.5 ... 0.5))
        XCTAssertGreaterThan(dark.exposure, 0.5); XCTAssertGreaterThan(dark.shadows, 0)
        XCTAssertLessThan(bright.exposure, -0.3); XCTAssertLessThan(bright.highlights, -0.2)
        XCTAssertGreaterThan(flat.contrast, 0.2)
        XCTAssertEqual(PictureHelp.auto(LumaImage(width: 2, height: 1, values: [-3, -3])).exposure, 0)
        XCTAssertEqual(PictureHelp.auto(LumaImage(width: 2, height: 1, values: [-.infinity, .nan])).exposure, 0)
    }

    func testThePickedWhiteTurnsGrey() throws {
        for (kelvin, tint) in [(3200.0, 0.2), (5600, -0.4), (9000, 0.0)] {
            let asShot = WhitePoint(xy: WhiteBalance.locus(5000), kelvin: 5000)
            // A colour that this temperature and tint would make grey.
            let c = WhiteBalance.matrix(asShot: asShot, temperature: kelvin, tint: tint).inverse * SIMD3<Float>(repeating: 0.4)
            let found = try XCTUnwrap(PictureHelp.white(SIMD3<Double>(c), asShot: asShot))
            let out = WhiteBalance.matrix(asShot: asShot, temperature: found.kelvin, tint: found.tint) * c
            XCTAssertLessThan((out.max() - out.min()) / out.y, 0.015, "\(kelvin) \(found)")
        }
        XCTAssertNil(PictureHelp.white(.zero, asShot: .d65)); XCTAssertNil(PictureHelp.white([.nan, 1, 1], asShot: .d65))
    }
}
