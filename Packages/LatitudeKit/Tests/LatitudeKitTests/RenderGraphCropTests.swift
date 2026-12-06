import XCTest
import Metal
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import LatitudeKit

/// The crop in the render graph, the tiles and the export (plan 6C, Task 2).
final class RenderGraphCropTests: XCTestCase {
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
    /// A pattern with edges and gradients, so Detail and a resample both show.
    private func pattern(_ x: Int, _ y: Int) -> SIMD3<Float> {
        let edge: Float = (x / 37 + y / 23) % 2 == 0 ? 0.5 : 0.12, ramp = Float(x % 101) / 400
        return SIMD3(edge + ramp, edge * 0.8 + Float(y % 53) / 300, edge * 0.6 + 0.02)
    }

    func testNeutralCropIsBitExact() async throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200, pattern)
        for d in [0.0, 0.5] {
            for crop in [Crop(), Crop(quarterTurns: 4)] {
                var r = Recipe.neutral; r.optics.distortion = d; r.crop = crop
                let g = CropGeometry(crop: crop, fullSize: img.fullSize)
                XCTAssertEqual(g.outputSize, img.fullSize)
                XCTAssertEqual(SpatialPass.needed(r, geometry: g), d != 0, "no pre-pass unless distortion asks for one")
                let old = try graph.render(img, recipe: r, seed: 3), new = try graph.render(img, recipe: r, seed: 3, geometry: g)
                XCTAssertEqual(new.width, 300); XCTAssertEqual(new.height, 200)
                XCTAssertEqual(gpu.read(new), gpu.read(old), "\(d)")
                // In tiles of 128, so the bottom-right tile is partial (44 x 72).
                let oldTiles = try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: 3, tile: 128)
                let newTiles = try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: 3, tile: 128, geometry: g)
                XCTAssertEqual(gpu.read(newTiles), gpu.read(oldTiles), "\(d)")
            }
        }
        // Through the developer: a neutral crop's bottom-right partial tile is the plain tile, the decoded region rendered as before crops.
        let (dev, id, url, _) = try await stored(width: 1300, height: 1100)
        var r = Recipe.neutral; r.crop = Crop(quarterTurns: 4)
        let session = try await dev.session(id, recipe: r, source: .processed)
        XCTAssertEqual(session.outputSize, session.fullSize)
        let region = CGRect(x: 1024, y: 1024, width: 276, height: 76)
        let tile = gpu.read(try session.tile(region))
        let decoder = RawDecoder(gpu: gpu)
        let plain = gpu.read(try graph.render(try decoder.decode(url, region: region), recipe: r, frame: region, seed: Developer.seed(for: id)))
        XCTAssertEqual(tile, plain)
    }

    func testCroppedTilesMatchTheWholeFrame() async throws {
        let (dev, id, _, store) = try await stored(width: 2200, height: 1650)
        let gpu = try GPU.shared()
        var crop = Crop(aspect: .fourFive, quarterTurns: 1, straighten: 12)
        crop.rect = CropGeometry.centredRect(aspect: .fourFive, turned: false, transformedSize: CropGeometry(crop: crop, fullSize: CGSize(width: 2200, height: 1650)).transformedSize)
        var r = Recipe.neutral; r.crop = crop; r.detail.clarity = 0.5; r.film.grain = 0.5
        let expected = CropGeometry(crop: crop, fullSize: CGSize(width: 2200, height: 1650)).outputSize
        XCTAssertGreaterThan(expected.height, CGFloat(Exporter.tileEdge), "more than one row of tiles")
        let out = try temporaryDirectory().appendingPathComponent("a.tiff")
        let size = try await Exporter(developer: dev, gpu: gpu).export(id, recipe: r, source: .processed, format: .tiff16, to: out)
        XCTAssertEqual(size, expected)
        try await store.setRecipe(r, for: id)
        let cropped = try await dev.fullSize(id, source: .processed), box = try await dev.fullSize(id, source: .processed, cropped: false)
        XCTAssertEqual(cropped, expected)
        XCTAssertEqual(box, CropGeometry(crop: crop, fullSize: CGSize(width: 2200, height: 1650)).uncropped().outputSize)

        let session = try await dev.session(id, recipe: r, source: .processed)
        XCTAssertEqual(session.outputSize, expected)
        let w = Int(expected.width), h = Int(expected.height)
        let whole = gpu.read(try session.tile(CGRect(origin: .zero, size: expected)))
        let file = try readFloats(out, w, h)
        var worst: Float = 0
        for i in 0..<(w * h) { for c in 0..<3 { worst = max(worst, abs(file[i * 4 + c] - min(max(whole[i * 4 + c], 0), 1))) } }
        XCTAssertLessThanOrEqual(worst, 2.0 / 255)
    }

    /// A large preview with Detail runs in tiles (6B); with a crop the tiles cover the output and still match the whole frame.
    func testALargeCroppedPreviewInTilesMatchesTheWholeFrame() throws {
        let gpu = try GPU.shared(), img = try image(2600, 1700, pattern)
        let open = OpenNegative(image: LinearImage(texture: img.texture, fullSize: CGSize(width: 5200, height: 3400)), asShot: .d65, seed: 5)
        let dev = try Developer(gpu: gpu, store: try NegativeStore(root: try temporaryDirectory())), graph = try RenderGraph(gpu: gpu)
        var r = Recipe.neutral; r.detail.clarity = 0.5; r.film.grain = 0.5; r.optics.distortion = 0.4
        r.crop = Crop(rect: CGRect(x: 0.1, y: 0.05, width: 0.8, height: 0.9), quarterTurns: 3, flipped: true, straighten: -7)
        let g = CropGeometry(crop: r.crop, fullSize: open.image.fullSize)
        let whole = try graph.render(open.image, recipe: r, seed: 5, geometry: g)
        SpatialPass.largestEdge.withLock { $0 = 0 }
        let tiled = try dev.render(open, recipe: r)
        XCTAssertLessThan(SpatialPass.largestEdge.withLock { $0 }, max(whole.width, whole.height), "in tiles")
        XCTAssertEqual(tiled.width, whole.width); XCTAssertEqual(tiled.height, whole.height)
        XCTAssertLessThanOrEqual(zip(gpu.read(tiled), gpu.read(whole)).map { abs($0 - $1) }.max() ?? 1, 2.0 / 255)
    }

    func testNoPixelFromOutsideTheSource() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), w = 320, h = 240
        let green = SIMD3<Float>(0.05, 0.4, 0.05), red = SIMD3<Float>(1, 0, 0)
        let img = try image(w, h) { x, y in x == 0 || y == 0 || x == w - 1 || y == h - 1 ? red : green }
        var r = Recipe.neutral; r.film.grain = 0
        let reference = gpu.read(try graph.render(try image(8, 8) { _, _ in green }, recipe: r))[0]
        for crop in [Crop(straighten: 40, vertical: 1), Crop(straighten: 40, horizontal: 1), Crop(straighten: -40, vertical: -1, horizontal: 1)] {
            let g = CropGeometry(crop: crop, fullSize: img.fullSize)
            let out = gpu.read(try graph.render(img, recipe: r, geometry: g))
            let reddest = stride(from: 0, to: out.count, by: 4).map { out[$0] }.max()!
            XCTAssertLessThanOrEqual(reddest, reference + 1.0 / 255, "\(crop)")
        }
    }

    func testQuarterTurnAndFlipAreLossless() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), w = 64, h = 40
        // Every pixel its own colour.
        let img = try image(w, h) { x, y in SIMD3(Float(x) / 64, Float(y) / 40, Float((x * 7 + y * 13) % 17) / 17) }
        var r = Recipe.neutral; r.film.grain = 0
        let plain = gpu.read(try graph.render(img, recipe: r))
        for turns in 0..<4 { for flipped in [false, true] where turns != 0 || flipped {
            let g = CropGeometry(crop: Crop(quarterTurns: turns, flipped: flipped), fullSize: img.fullSize)
            let t = try graph.render(img, recipe: r, geometry: g), out = gpu.read(t)
            XCTAssertEqual(CGSize(width: t.width, height: t.height), g.outputSize)
            for j in 0..<t.height { for i in 0..<t.width {
                let s = g.source(ofOutput: CGPoint(x: Double(i) + 0.5, y: Double(j) + 0.5))
                let si = Int(s.x), sj = Int(s.y)
                for c in 0..<4 { XCTAssertEqual(out[(j * t.width + i) * 4 + c], plain[(sj * w + si) * 4 + c], "\(turns) \(flipped) \(i),\(j)") }
            } }
        } }
    }

    func testAbsurdCropRendersAsClamped() async throws {
        let raw = Crop(rect: CGRect(x: -5, y: 1e9, width: -1, height: 2), quarterTurns: 7, straighten: 1e6, vertical: -1e9, horizontal: 0.5)
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(200, 150, pattern)
        var absurd = Recipe.neutral; absurd.crop = raw
        var clamped = absurd; clamped.crop = raw.clamped()
        let a = try graph.render(img, recipe: absurd, geometry: CropGeometry(crop: absurd.crop, fullSize: img.fullSize))
        let b = try graph.render(img, recipe: clamped, geometry: CropGeometry(crop: clamped.crop, fullSize: img.fullSize))
        XCTAssertEqual(gpu.read(a), gpu.read(b))

        let (dev, id, _, _) = try await stored(width: 400, height: 300)
        let dir = try temporaryDirectory(), ex = Exporter(developer: dev, gpu: gpu)
        let sa = try await ex.export(id, recipe: absurd, source: .processed, format: .tiff16, to: dir.appendingPathComponent("a.tiff"))
        let sb = try await ex.export(id, recipe: clamped, source: .processed, format: .tiff16, to: dir.appendingPathComponent("b.tiff"))
        XCTAssertEqual(sa, sb)
        XCTAssertEqual(try readFloats(dir.appendingPathComponent("a.tiff"), Int(sa.width), Int(sa.height)),
                       try readFloats(dir.appendingPathComponent("b.tiff"), Int(sb.width), Int(sb.height)))
        let pa = gpu.read(try await dev.preview(id, recipe: absurd, source: .processed, longEdge: 100))
        let pb = gpu.read(try await dev.preview(id, recipe: clamped, source: .processed, longEdge: 100))
        XCTAssertEqual(pa, pb)
    }

    func testVignetteCentresOnTheCrop() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(400, 300) { _, _ in SIMD3(repeating: 0.3) }
        var r = Recipe.neutral; r.film.grain = 0; r.optics.vignette = -1
        // 1:1 from the left half: 200 x 200, centred vertically.
        let crop = Crop(aspect: .square, rect: CGRect(x: 0, y: 50.0 / 300, width: 0.5, height: 200.0 / 300))
        let g = CropGeometry(crop: crop, fullSize: img.fullSize)
        XCTAssertEqual(g.outputSize, CGSize(width: 200, height: 200))
        let out = gpu.read(try graph.render(img, recipe: r, geometry: g))
        func v(_ x: Int, _ y: Int) -> Float { out[(y * 200 + x) * 4 + 1] }
        let corners = [v(0, 0), v(199, 0), v(0, 199), v(199, 199)]
        XCTAssertLessThanOrEqual(corners.max()! - corners.min()!, 1.0 / 255, "\(corners)")
        XCTAssertGreaterThan(v(100, 100), corners.max()! + 0.05)
    }

    // MARK: support

    /// A processed negative of the pattern, `width` x `height`, as a 16-bit TIFF so it reads back as written.
    private func stored(width: Int, height: Int) async throws -> (Developer, UUID, URL, NegativeStore) {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory()), dir = try temporaryDirectory()
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: cs,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<height { for x in 0..<width {
            let c = pattern(x, y), i = (y * width + x) * 4
            px[i] = UInt8(min(c.x, 1) * 255); px[i + 1] = UInt8(min(c.y, 1) * 255); px[i + 2] = UInt8(min(c.z, 1) * 255)
        } }
        let src = dir.appendingPathComponent("p.tiff")
        let dest = CGImageDestinationCreateWithURL(src as CFURL, UTType.tiff.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: src])
        return (try Developer(gpu: gpu, store: store), n.id, try await store.url(for: .processed, of: n.id), store)
    }

    /// A written file's pixels as floats (RGBA), in Display P3, which is what the export writes.
    private func readFloats(_ url: URL, _ w: Int, _ h: Int) throws -> [Float] {
        let img = try XCTUnwrap(CGImageSourceCreateImageAtIndex(try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil)), 0, nil))
        XCTAssertEqual(img.width, w); XCTAssertEqual(img.height, h)
        let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 32, bytesPerRow: w * 16, space: CGColorSpace(name: CGColorSpace.displayP3)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        return Array(UnsafeBufferPointer(start: ctx.data!.assumingMemoryBound(to: Float.self), count: w * h * 4))
    }
}
