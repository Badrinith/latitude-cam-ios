import XCTest
import Metal
import CoreGraphics
import simd
import ImageIO
import UniformTypeIdentifiers
@testable import LatitudeKit

/// Glow, in the spatial pre-pass (plan 6D, Task 3).
final class RenderGraphGlowTests: XCTestCase {
    private let w = 300, h = 200

    func testGlowOffIsBitExact() async throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(w, h, pattern)
        let plain = gpu.read(try graph.render(img, recipe: .neutral, seed: 3))
        let plainTiles = gpu.read(try graph.renderInTiles(img, recipe: .neutral, asShot: .d65, grain: true, seed: 3, tile: 128))
        for glow in [0.0, -1, -.infinity, .nan] {
            var r = Recipe.neutral; r.effects.glow = glow
            XCTAssertFalse(SpatialPass.needed(r), "\(glow)")
            XCTAssertEqual(SpatialPass.halo(r, fullSize: img.fullSize), 0)
            XCTAssertEqual(gpu.read(try graph.render(img, recipe: r, seed: 3)), plain, "\(glow)")
            XCTAssertEqual(gpu.read(try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: 3, tile: 128)), plainTiles)
        }
    }

    /// A dark field with one 10 x 10 highlight in the middle, at (145...154, 95...104).
    private func patch(_ x: Int, _ y: Int) -> SIMD3<Float> {
        (145...154).contains(x) && (95...104).contains(y) ? SIMD3(repeating: 8) : SIMD3(repeating: 0.02)
    }

    private func glowed(_ glow: Double, exposure: Double = 0) throws -> [Float] {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu)
        var r = Recipe.neutral; r.effects.glow = glow; r.exposure = exposure
        return gpu.read(try graph.render(try image(w, h, patch), recipe: r, grain: false, seed: 3))
    }

    private func change(_ a: [Float], _ b: [Float], _ x: Int, _ y: Int) -> Float {
        let i = (y * w + x) * 4
        return (0..<3).map { a[i + $0] - b[i + $0] }.max()!
    }

    /// The four points 15 px from the patch's centre, 10 px from its edge.
    private let near = [(165, 100), (135, 100), (150, 115), (150, 85)]

    func testGlowBrightensAroundHighlights() throws {
        let off = try glowed(0), on = try glowed(1)
        for (x, y) in near { XCTAssertGreaterThan(change(on, off, x, y), 4.0 / 255, "(\(x), \(y))") }
        var far: Float = 0, patchDarker: Float = 0
        for y in 0..<h { for x in 0..<w {
            let dx = max(145 - x, x - 154, 0), dy = max(95 - y, y - 104, 0)
            if dx * dx + dy * dy > 80 * 80 { far = max(far, abs(change(on, off, x, y)), abs(change(off, on, x, y))) }
            if dx == 0 && dy == 0 {
                let i = (y * w + x) * 4
                for c in 0..<3 { patchDarker = max(patchDarker, off[i + c] - on[i + c]) }
            }
        } }
        XCTAssertLessThanOrEqual(far, 1.0 / 255)
        XCTAssertLessThanOrEqual(patchDarker, 0)
        XCTAssertTrue(on.allSatisfy(\.isFinite))
    }

    func testGlowFollowsExposure() throws {
        let bright = try glowed(1), brightOff = try glowed(0)
        let dark = try glowed(1, exposure: -4), darkOff = try glowed(0, exposure: -4)
        for (x, y) in near {
            XCTAssertGreaterThan(change(bright, brightOff, x, y), 0)
            XCTAssertLessThanOrEqual(4 * change(dark, darkOff, x, y), change(bright, brightOff, x, y), "(\(x), \(y))")
        }
    }

    /// The 6C pattern with large highlights across it, some on the tile seams: their glow reaches well past the clarity's halo.
    private func spots(_ x: Int, _ y: Int) -> SIMD3<Float> {
        (x % 150 < 30 && y % 110 < 30) ? SIMD3(repeating: 40) : pattern(x, y)
    }

    private func tileRecipe(_ size: CGSize) -> (Recipe, CropGeometry) {
        var crop = Crop(aspect: .fourFive, quarterTurns: 1)
        crop.rect = CropGeometry.centredRect(aspect: .fourFive, turned: false, transformedSize: CropGeometry(crop: crop, fullSize: size).transformedSize)
        var r = Recipe.neutral; r.crop = crop; r.detail.clarity = 0.5; r.film.grain = 0.5; r.exposure = 1
        r.effects = Effects(leak: 1, dust: 1, glow: 1, border: .black, dateStamp: true)
        return (r, CropGeometry(crop: crop, fullSize: size))
    }

    func testGlowTilesMatchTheWholeFrame() async throws {
        // Large enough that the glow's reach (3 x 0.015 of the long edge) outgrows the clarity's halo: a halo without it would show.
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(1200, 800, spots)
        let day = StampDate(StampDate.gregorian.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 12))!)!
        let (r, g) = tileRecipe(img.fullSize)
        var noGlow = r; noGlow.effects.glow = 0
        let whole = try graph.render(img, recipe: r, seed: 3, geometry: g, stamp: day)
        let tiles = try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: 3, tile: 128, geometry: g, stamp: day)
        XCTAssertGreaterThan(whole.height, 128, "more than one row of tiles")
        XCTAssertNotEqual(whole.width % 128, 0, "a partial last column")
        XCTAssertEqual(tiles.width, whole.width); XCTAssertEqual(tiles.height, whole.height)
        let a = gpu.read(whole), b = gpu.read(tiles)
        XCTAssertLessThanOrEqual(zip(a, b).map { abs($0 - $1) }.max()!, 2.0 / 255)
        XCTAssertFalse(a == gpu.read(try graph.render(img, recipe: noGlow, seed: 3, geometry: g, stamp: day)), "the glow shows")

        // Through the developer: a partial bottom-right region matches the whole-frame render.
        let (dev, id) = try await stored(width: 1300, height: 1100)
        let big = tileRecipe(CGSize(width: 1300, height: 1100)).0
        let session = try await dev.session(id, recipe: big, source: .processed)
        let out = session.outputSize, ow = Int(out.width)
        let full = gpu.read(try session.tile(CGRect(origin: .zero, size: out)))
        let region = CGRect(x: 512, y: 1024, width: out.width - 512, height: out.height - 1024)
        XCTAssertGreaterThan(region.height, 0); XCTAssertLessThan(region.height, 512)
        let part = gpu.read(try session.tile(region))
        var worst: Float = 0
        for y in 0..<Int(region.height) { for x in 0..<Int(region.width) { for c in 0..<4 {
            worst = max(worst, abs(part[(y * Int(region.width) + x) * 4 + c] - full[((y + 1024) * ow + x + 512) * 4 + c]))
        } } }
        XCTAssertLessThanOrEqual(worst, 2.0 / 255)
    }

    func testGlowHaloIsBounded() {
        let size = CGSize(width: 6000, height: 4000), edge = 6000.0
        XCTAssertEqual(SpatialPass.glowSigma(edge: edge), 0.015 * edge)
        var r = Recipe.neutral; r.optics.fringe = 1
        func halo(_ glow: Double) -> Int { var g = r; g.effects.glow = glow; return SpatialPass.halo(g, fullSize: size) }
        XCTAssertGreaterThan(halo(1), halo(0), "the glow widens the halo")
        XCTAssertLessThanOrEqual(halo(1e300), halo(1))
        XCTAssertLessThanOrEqual(halo(.infinity), halo(1))
        XCTAssertEqual(halo(.infinity), halo(0), "infinity clamps to 0")
        XCTAssertEqual(halo(0.01), halo(1), "the amount never enters the halo")
        XCTAssertLessThanOrEqual(halo(1), Int(ceil(0.045 * edge)) + 4 + 7)
    }

    /// A guard: at 48 MP the halo covers what the blurs really reach, the glow's after the clarity's, plus the fringe's 7.
    func testHaloCoversTheBlursRealReachAt48MP() {
        let size = CGSize(width: 8064, height: 6048), edge = 8064.0
        var r = Recipe.neutral; r.effects.glow = 1; r.detail.clarity = 1; r.optics.fringe = 1
        let reach = BlurPlan(sigma: Float(SpatialPass.glowSigma(edge: edge))).reach + BlurPlan(sigma: Float(0.01 * edge)).reach + 7
        XCTAssertGreaterThanOrEqual(SpatialPass.halo(r, fullSize: size), reach)
    }

    // MARK: support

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

    /// The 6C test pattern: edges and gradients.
    private func pattern(_ x: Int, _ y: Int) -> SIMD3<Float> {
        let edge: Float = (x / 37 + y / 23) % 2 == 0 ? 0.5 : 0.12, ramp = Float(x % 101) / 400
        return SIMD3(edge + ramp, edge * 0.8 + Float(y % 53) / 300, edge * 0.6 + 0.02)
    }

    /// A processed negative of the spotted pattern (spots white), as a 16-bit TIFF so it reads back as written.
    private func stored(width: Int, height: Int) async throws -> (Developer, UUID) {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory()), dir = try temporaryDirectory()
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<height { for x in 0..<width {
            let c = spots(x, y), i = (y * width + x) * 4
            px[i] = UInt8(min(c.x, 1) * 255); px[i + 1] = UInt8(min(c.y, 1) * 255); px[i + 2] = UInt8(min(c.z, 1) * 255)
        } }
        let src = dir.appendingPathComponent("p.tiff")
        let dest = CGImageDestinationCreateWithURL(src as CFURL, UTType.tiff.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: src])
        return (try Developer(gpu: gpu, store: store), n.id)
    }
}
