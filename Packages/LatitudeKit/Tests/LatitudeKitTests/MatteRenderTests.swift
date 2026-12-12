import XCTest
import Metal
import CoreGraphics
@testable import LatitudeKit

/// Subject and Depth masks read their matte in the render graph (plan 7B, Task 2).
final class MatteRenderTests: XCTestCase {
    private let day = StampDate(StampDate.gregorian.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 12))!)!

    func testSubjectMaskFollowsItsMatte() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), w = 256, h = 192, img = try image(w, h)
        let mattes = MaskMattes(subject: try matte(w, h) { x, _ in x < w / 2 ? 1 : 0 }, depth: nil)
        var m = Mask(kind: .subject); m.local.exposure = 1
        var r = Recipe.neutral; r.masks = [m]
        let base = gpu.read(try graph.render(img, recipe: .neutral, seed: 3)), out = gpu.read(try graph.render(img, recipe: r, seed: 3, mattes: mattes))
        var brighter = 0, changedRight = 0
        for y in 0..<h { for x in 0..<w {
            let i = (y * w + x) * 4
            if x < w / 2 { if out[i + 1] > base[i + 1] { brighter += 1 } }
            else if out[i..<i + 4] != base[i..<i + 4] { changedRight += 1 }
        } }
        XCTAssertEqual(brighter, w / 2 * h)
        XCTAssertEqual(changedRight, 0)
        // Show mask tints the left half only.
        let shown = gpu.read(try graph.render(img, recipe: r, seed: 3, showMask: 0, mattes: mattes))
        let left = (96 * w + 40) * 4, right = (96 * w + 200) * 4
        XCTAssertGreaterThan(shown[left] - out[left], 0.1)
        XCTAssertEqual(Array(shown[right..<right + 4]), Array(base[right..<right + 4]))
    }

    func testDepthBandSelects() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), w = 256, h = 192, img = try image(w, h)
        // Each texel holds its own centre's x, so the pixel at x reads (x + 0.5) / 256.
        let mattes = MaskMattes(subject: nil, depth: try matte(w, h) { x, _ in (Float(x) + 0.5) / Float(w) })
        var m = Mask.newDepth(); m.feather = 0; m.local.exposure = 1
        XCTAssertEqual(m.low, 0.5); XCTAssertEqual(m.high, 1)
        var r = Recipe.neutral; r.masks = [m]
        let base = gpu.read(try graph.render(img, recipe: .neutral, seed: 3)), out = gpu.read(try graph.render(img, recipe: r, seed: 3, mattes: mattes))
        var changedBelow = 0, brighterAbove = 0
        for y in 0..<h { for x in 0..<w {
            let i = (y * w + x) * 4
            if x < 128 { if out[i..<i + 4] != base[i..<i + 4] { changedBelow += 1 } }
            else if out[i + 1] > base[i + 1] { brighterAbove += 1 }
        } }
        XCTAssertEqual(changedBelow, 0, "x <= 0.5 is outside the band")
        XCTAssertEqual(brighterAbove, 128 * h)
    }

    func testMissingMatteIsEmpty() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200)
        var base = Recipe.neutral; base.film.grain = 0.5; base.effects = Effects(border: .white, dateStamp: true)
        let local = LocalAdjustments(exposure: 0.6, contrast: 0.3, temperature: 0.5)
        let plain = gpu.read(try graph.render(img, recipe: base, seed: 3, stamp: day))
        var global = base; global.exposure = 0.6; global.contrast = 0.3; global.temperature = 1e6 / (1e6 / 6504 - 20)
        let want = gpu.read(try graph.render(img, recipe: global, seed: 3, stamp: day))
        // A depth matte present does not reach a Subject mask, and the reverse.
        let other = try matte(300, 200) { _, _ in 1 }
        for (kind, mattes) in [(MaskKind.depth, MaskMattes.none), (.subject, .none), (.depth, MaskMattes(subject: other, depth: nil)),
                               (.subject, MaskMattes(subject: nil, depth: other))] {
            var m = Mask(kind: kind); m.low = 0; m.high = 1; m.local = local
            var r = base; r.masks = [m]
            XCTAssertEqual(gpu.read(try graph.render(img, recipe: r, seed: 3, stamp: day, mattes: mattes)), plain, "\(kind)")
            r.masks[0].invert = true
            let got = gpu.read(try graph.render(img, recipe: r, seed: 3, stamp: day, mattes: mattes))
            XCTAssertLessThanOrEqual(zip(got, want).map { abs($0 - $1) }.max()!, 1.0 / 255, "\(kind) inverted")
        }
    }

    func testMatteTilesEqualTheWholeFrame() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(600, 400)
        var crop = Crop(aspect: .fourFive, quarterTurns: 1, straighten: 3)
        crop.rect = CropGeometry.centredRect(aspect: .fourFive, turned: false,
                                             transformedSize: CropGeometry(crop: crop, fullSize: img.fullSize).transformedSize)
        // A smaller crop at the bottom of the turned picture, where the source's right edge lands, so the matte's edge is in it.
        crop.rect = crop.rect.insetBy(dx: crop.rect.width * 0.3, dy: crop.rect.height * 0.3)
        crop.rect.origin.y = 1 - crop.rect.height
        crop.rect = CropGeometry.clampedRect(crop, fullSize: img.fullSize)
        let g = CropGeometry(crop: crop, fullSize: img.fullSize)
        // A smaller matte than the source: it is normalised to the source, so any size lines up.
        let edge = try matte(150, 100) { x, _ in Float(x) >= 0.98 * 150 ? 1 : 0 }
        let mattes = MaskMattes(subject: edge, depth: edge)
        var subject = Mask(kind: .subject); subject.local.exposure = 0.7
        var depth = Mask.newDepth(); depth.local.exposure = -0.5; depth.invert = true
        var r = Recipe.neutral; r.crop = crop; r.film.grain = 0.5
        r.effects = Effects(border: .white, dateStamp: true)
        r.masks = [subject, depth]
        let whole = try graph.render(img, recipe: r, seed: 3, geometry: g, stamp: day, mattes: mattes)
        let tiles = try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: 3, tile: 128, geometry: g, stamp: day, mattes: mattes)
        XCTAssertGreaterThan(whole.height, 128, "more than one row of tiles")
        XCTAssertNotEqual(whole.width % 128, 0); XCTAssertNotEqual(whole.height % 128, 0)
        XCTAssertEqual(tiles.width, whole.width); XCTAssertEqual(tiles.height, whole.height)
        // The subject alone changes some rows, including the last row of tiles, but not all: its edge is inside the crop.
        var noInvert = r; noInvert.masks = [subject]; noInvert.effects = Effects(); noInvert.film.grain = 0
        var plain = noInvert; plain.masks = []
        let a = gpu.read(try graph.render(img, recipe: noInvert, seed: 3, geometry: g, mattes: mattes))
        let b = gpu.read(try graph.render(img, recipe: plain, seed: 3, geometry: g))
        let rows = Set(stride(from: 0, to: a.count, by: 4).filter { a[$0 + 1] != b[$0 + 1] }.map { $0 / 4 / whole.width })
        XCTAssertGreaterThan(rows.count, 0); XCTAssertLessThan(rows.count, whole.height)
        XCTAssertGreaterThanOrEqual(rows.max() ?? 0, whole.height / 128 * 128, "the edge reaches the partial bottom row of tiles")
        XCTAssertEqual(gpu.read(tiles), gpu.read(whole))
    }

    func testNoNewKindIsBitExact() throws {
        // The 7A hash tests (RenderGraphMaskTests) cover recipes without the new kinds; mattes given or not, those masks render the same.
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200)
        let full = try matte(300, 200) { _, _ in 1 }, mattes = MaskMattes(subject: full, depth: full)
        var bright = Mask(kind: .brightness); bright.low = 0.4
        var brush = Mask(kind: .brush); brush.strokes = [BrushStroke(points: [0.5, 0.5], radius: 0.1)]
        var r = Recipe.neutral; r.film.grain = 0.5
        r.masks = [bright, brush].map { var m = $0; m.local.exposure = 0.7; return m }
        XCTAssertEqual(gpu.read(try graph.render(img, recipe: r, seed: 3, stamp: day, mattes: mattes)),
                       gpu.read(try graph.render(img, recipe: r, seed: 3, stamp: day)))
        XCTAssertEqual(gpu.read(try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: 3, tile: 128, stamp: day, mattes: mattes)),
                       gpu.read(try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: 3, tile: 128, stamp: day)))
    }

    // MARK: support

    /// An r16Float matte, as the matte maker writes.
    private func matte(_ w: Int, _ h: Int, _ f: (Int, Int) -> Float) throws -> MTLTexture {
        let gpu = try GPU.shared()
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: w, height: h, mipmapped: false)
        d.storageMode = .shared
        let t = try XCTUnwrap(gpu.device.makeTexture(descriptor: d))
        var px = [Float16](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w { px[y * w + x] = Float16(f(x, y)) } }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 2) }
        return t
    }

    /// The 6C test pattern (edges and gradients), as in RenderGraphMaskTests.
    private func image(_ w: Int, _ h: Int) throws -> LinearImage {
        let gpu = try GPU.shared(), t = try gpu.texture(width: w, height: h)
        var px = [Float16](repeating: 1, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let edge: Float = (x / 37 + y / 23) % 2 == 0 ? 0.5 : 0.12, ramp = Float(x % 101) / 400, i = (y * w + x) * 4
            px[i] = Float16(edge + ramp); px[i+1] = Float16(edge * 0.8 + Float(y % 53) / 300); px[i+2] = Float16(edge * 0.6 + 0.02)
        } }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        return LinearImage(texture: t, fullSize: CGSize(width: w, height: h))
    }
}
