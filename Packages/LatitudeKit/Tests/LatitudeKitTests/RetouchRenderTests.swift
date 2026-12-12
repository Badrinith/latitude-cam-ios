import XCTest
import Metal
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import LatitudeKit

/// Heal and clone spots in the render graph (plan 7C, Task 2).
final class RetouchRenderTests: XCTestCase {

    func testNoSpotsIsTheSamePicture() throws {
        let gpu = try GPU.shared(), pass = try RetouchPass(gpu: gpu), graph = try RenderGraph(gpu: gpu)
        let img = try image(200, 150) { x, y in SIMD3(repeating: 0.1 + Float(x * y % 97) / 200) }
        let cb = try XCTUnwrap(gpu.developQueue.makeCommandBuffer())
        RetouchPass.dispatches.withLock { $0 = 0 }
        let whole = CGRect(x: 0, y: 0, width: 200, height: 150)
        XCTAssertTrue(try pass.encode([], source: img.texture, sourceFrame: whole, fullSize: img.fullSize, patches: nil, on: cb) === img.texture)
        // A spot at (180, 135), radius 4, misses the top-left quarter.
        let far = [RetouchSpot(x: 0.9, y: 0.9, sx: 0.5, sy: 0.5, radius: 0.02)]
        XCTAssertTrue(try pass.encode(far, source: img.texture, sourceFrame: CGRect(x: 0, y: 0, width: 100, height: 75), fullSize: img.fullSize,
                                      patches: nil, on: cb) === img.texture)
        XCTAssertEqual(RetouchPass.dispatches.withLock { $0 }, 0)
        cb.commit()

        // A recipe with no spots renders as the same recipe decoded from JSON without a `spots` key.
        var r = Recipe.neutral; r.exposure = 0.3; r.film.grain = 0.5
        let json = try JSONEncoder().encode(r)
        XCTAssertFalse(try XCTUnwrap(String(data: json, encoding: .utf8)).contains("\"spots\""))
        let decoded = try JSONDecoder().decode(Recipe.self, from: json)
        XCTAssertEqual(gpu.read(try graph.render(img, recipe: r, seed: 3)), gpu.read(try graph.render(img, recipe: decoded, seed: 3)))
    }

    func testHealRemovesASpeck() throws {
        let w = 400, h = 200, cx = 200.0, cy = 100.0, R = 12.0
        func clean(_ x: Int) -> Float { 0.3 + 0.2 * Float(x) / Float(w) }
        let img = try image(w, h) { x, y in
            let dx = Double(x) + 0.5 - cx, dy = Double(y) + 0.5 - cy
            return SIMD3(repeating: clean(x) * Float(1 - 0.3 * exp(-(dx * dx + dy * dy) / 18)))
        }
        let spot = RetouchSpot(kind: .heal, x: cx / Double(w), y: cy / Double(h), sx: (cx + 40) / Double(w), sy: cy / Double(h), radius: R / Double(w))
        let (input, out) = try retouch([spot], img)
        var worst: Float = 0, changedOutside = 0
        for y in 0..<h { for x in 0..<w {
            let d = hypot(Double(x) + 0.5 - cx, Double(y) + 0.5 - cy), i = (y * w + x) * 4
            if d < R { for c in 0..<3 { worst = max(worst, abs(out[i + c] - clean(x)) / clean(x)) } }
            else if d > 1.05 * R, out[i..<i + 4] != input[i..<i + 4] { changedOutside += 1 }
        } }
        XCTAssertLessThan(worst, 0.01)
        XCTAssertEqual(changedOutside, 0)
    }

    func testHealMatchesTheRing() throws {
        let w = 400, h = 200, cx = 150.0, cy = 100.0, R = 12.0
        let img = try image(w, h) { x, _ in SIMD3(0.2, 0.15, 0.1) * (x < 300 ? 1 : 2) }
        let spot = RetouchSpot(kind: .heal, x: cx / Double(w), y: cy / Double(h), sx: 350 / Double(w), sy: cy / Double(h), radius: R / Double(w))
        let (input, out) = try retouch([spot], img)
        var disc = SIMD3<Float>.zero, ring = SIMD3<Float>.zero, nd: Float = 0, nr: Float = 0
        for y in 0..<h { for x in 0..<w {
            let d = hypot(Double(x) + 0.5 - cx, Double(y) + 0.5 - cy), i = (y * w + x) * 4
            if d < R { disc += SIMD3(out[i], out[i + 1], out[i + 2]); nd += 1 }
            else if d <= 1.05 * R, d >= 0.95 * R { ring += SIMD3(input[i], input[i + 1], input[i + 2]); nr += 1 }
        } }
        for c in 0..<3 { XCTAssertEqual(disc[c] / nd, ring[c] / nr, accuracy: 0.02 * ring[c] / nr, "channel \(c)") }
    }

    func testHealIsFlatForAConstantRingDifference() throws {
        // The right half is the left half moved 200 px, 0.05 darker: every d_k is 0.05, so heal must give back the destination.
        let w = 400, h = 200, cx = 100.0, cy = 100.0, R = 20.0
        let img = try image(w, h) { x, y in texture(x % 200 / 4, y / 4) + (x < 200 ? 0.05 : 0) }
        let spot = RetouchSpot(kind: .heal, x: cx / Double(w), y: cy / Double(h), sx: (cx + 200) / Double(w), sy: cy / Double(h), radius: R / Double(w))
        let (input, out) = try retouch([spot], img)
        var worst: Float = 0
        for y in 0..<h { for x in 0..<w where hypot(Double(x) + 0.5 - cx, Double(y) + 0.5 - cy) < R {
            let i = (y * w + x) * 4
            for c in 0..<3 { worst = max(worst, abs(out[i + c] - input[i + c]) / input[i + c]) }
        } }
        XCTAssertLessThan(worst, 0.005)
    }

    func testCloneCopies() throws {
        let w = 400, h = 200, img = try image(w, h, texture)
        let spot = RetouchSpot(kind: .clone, x: 100.5 / Double(w), y: 80.5 / Double(h), sx: 300.5 / Double(w), sy: 120.5 / Double(h), radius: 12.0 / Double(w))
        let (input, out) = try retouch([spot], img)
        let at = (80 * w + 100) * 4, from = (120 * w + 300) * 4
        XCTAssertNotEqual(Array(input[at..<at + 3]), Array(input[from..<from + 3]))
        XCTAssertEqual(Array(out[at..<at + 3]), Array(input[from..<from + 3]))
    }

    func testLaterSpotWins() throws {
        let w = 400, h = 200, img = try image(w, h, texture), r = 12.0 / Double(w)
        let a = RetouchSpot(kind: .clone, x: 100.5 / Double(w), y: 80.5 / Double(h), sx: 300.5 / Double(w), sy: 40.5 / Double(h), radius: r)
        let b = RetouchSpot(kind: .clone, x: 110.5 / Double(w), y: 80.5 / Double(h), sx: 300.5 / Double(w), sy: 150.5 / Double(h), radius: r)
        let (input, out) = try retouch([a, b], img)
        // (110, 80) is 10 px from a's centre, inside its disc, and b's centre.
        let at = (80 * w + 110) * 4, fromB = (150 * w + 300) * 4, fromA = (40 * w + 310) * 4
        XCTAssertNotEqual(Array(input[fromA..<fromA + 3]), Array(input[fromB..<fromB + 3]))
        XCTAssertEqual(Array(out[at..<at + 3]), Array(input[fromB..<fromB + 3]))
        let (_, reversed) = try retouch([b, a], img)
        XCTAssertNotEqual(Array(reversed[at..<at + 3]), Array(input[fromB..<fromB + 3]), "order matters")
    }

    func testSpotTilesEqualTheWholeFrame() async throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), w = 1600, h = 1200
        let (dev, id, url) = try await stored(width: w, height: h)
        func n(_ x: Double, _ y: Double) -> (Double, Double) { (x / Double(w), y / Double(h)) }
        let (ax, ay) = n(200, 300), (asx, asy) = n(1250, 300)           // its source two 512 px tiles away
        let (bx, by) = n(512, 700), (bsx, bsy) = n(650, 900)            // across the tile edge at x = 512
        let (cx, cy) = n(10, 1190), (csx, csy) = n(150, 1050)           // at the corner, partly outside
        var r = Recipe.neutral; r.film.grain = 0.5
        r.spots = [RetouchSpot(kind: .heal, x: ax, y: ay, sx: asx, sy: asy, radius: 0.02),
                   RetouchSpot(kind: .clone, x: bx, y: by, sx: bsx, sy: bsy, radius: 0.02),
                   RetouchSpot(kind: .heal, x: cx, y: cy, sx: csx, sy: csy, radius: 0.03)]
        let seed = Developer.seed(for: id)
        let img = try RawDecoder(gpu: gpu).decode(url, region: CGRect(x: 0, y: 0, width: w, height: h))
        let whole = gpu.read(try graph.render(img, recipe: r, seed: seed))
        var plain = r; plain.spots = []
        let unspotted = gpu.read(try graph.render(img, recipe: plain, seed: seed))
        for (x, y) in [(200, 300), (512, 700), (10, 1190)] {
            let i = (y * w + x) * 4
            XCTAssertNotEqual(Array(whole[i..<i + 3]), Array(unspotted[i..<i + 3]), "the spot at \(x), \(y) changes the picture")
        }
        let tiles = gpu.read(try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: seed, tile: 512))
        XCTAssertLessThanOrEqual(maxDiff(tiles, whole), 1e-3)
        var developed = [Float](repeating: -1, count: w * h * 4)
        for y in stride(from: 0, to: h, by: 512) { for x in stride(from: 0, to: w, by: 512) {
            let region = CGRect(x: x, y: y, width: min(512, w - x), height: min(512, h - y))
            let t = gpu.read(try await dev.tile(id, recipe: r, source: .processed, region: region)), tw = Int(region.width)
            for row in 0..<Int(region.height) {
                developed.replaceSubrange(((y + row) * w + x) * 4..<((y + row) * w + x + tw) * 4, with: t[row * tw * 4..<(row + 1) * tw * 4])
            }
        } }
        XCTAssertLessThanOrEqual(maxDiff(developed, whole), 1e-3)
    }

    func testHealIsFiniteAtTheRim() throws {
        // An export-sized spot, centred on a pixel centre: rim pixels sit almost on boundary angles, with rho almost 1.
        let w = 1600, h = 1200, img = try image(w, h, texture)
        for (cx, cy) in [(800.5, 600.5), (400.0, 300.0), (1200.25, 700.75)] {
            let spot = RetouchSpot(kind: .heal, x: cx / Double(w), y: cy / Double(h), sx: (cx - 300) / Double(w), sy: cy / Double(h), radius: 160.0 / Double(w))
            let (_, out) = try retouch([spot], img)
            XCTAssertEqual(out.filter { !$0.isFinite }.count, 0, "at \(cx), \(cy)")
        }
    }

    func testSpotTilesEqualTheWholeFrameAtADecodedScale() throws {
        // A picture opened at half size, as Developer.render tiles one larger than its whole-frame cap.
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu)
        let half = try image(800, 600) { x, y in texture(x / 2, y / 2) }
        let img = LinearImage(texture: half.texture, fullSize: CGSize(width: 1600, height: 1200))
        var r = Recipe.neutral; r.film.grain = 0.5
        r.spots = [RetouchSpot(kind: .heal, x: 200 / 1600, y: 300 / 1200, sx: 1250 / 1600, sy: 300 / 1200, radius: 0.02),
                   RetouchSpot(kind: .clone, x: 512 / 1600, y: 700 / 1200, sx: 650 / 1600, sy: 900 / 1200, radius: 0.02),
                   RetouchSpot(kind: .heal, x: 10 / 1600, y: 1190 / 1200, sx: 150 / 1600, sy: 1050 / 1200, radius: 0.03)]
        var plain = r; plain.spots = []
        let whole = gpu.read(try graph.render(img, recipe: r, seed: 3))
        XCTAssertGreaterThan(maxDiff(whole, gpu.read(try graph.render(img, recipe: plain, seed: 3))), 0.01, "the spots show")
        let tiles = gpu.read(try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: 3, tile: 256))
        XCTAssertLessThanOrEqual(maxDiff(tiles, whole), 1e-3)

        // Turned and straightened. Unspotted, a crop at this scale already differs between tiles and whole by up to ~0.9/255,
        // so this checks that the spots add nothing to that: (tiles - whole) with spots against the same without.
        var crop = Crop(aspect: .fourFive, quarterTurns: 1, straighten: 3)
        crop.rect = CropGeometry.centredRect(aspect: .fourFive, turned: false,
                                             transformedSize: CropGeometry(crop: crop, fullSize: img.fullSize).transformedSize)
        let g = CropGeometry(crop: crop, fullSize: img.fullSize)
        r.crop = crop; plain.crop = crop
        func both(_ recipe: Recipe) throws -> (whole: [Float], tiles: [Float]) {
            let w = try graph.render(img, recipe: recipe, seed: 3, geometry: g)
            let t = try graph.renderInTiles(img, recipe: recipe, asShot: .d65, grain: true, seed: 3, tile: 256, geometry: g)
            XCTAssertGreaterThan(w.height, 256, "more than one row of tiles")
            XCTAssertEqual(t.width, w.width); XCTAssertEqual(t.height, w.height)
            return (gpu.read(w), gpu.read(t))
        }
        let spotted = try both(r), unspotted = try both(plain)
        XCTAssertGreaterThan(maxDiff(spotted.whole, unspotted.whole), 0.01, "the spots show in the crop")
        XCTAssertLessThanOrEqual(maxDiff(zip(spotted.tiles, spotted.whole).map { $0 - $1 }, zip(unspotted.tiles, unspotted.whole).map { $0 - $1 }), 1e-3)
    }

    func testSpotOutsideTheFrameIsSkipped() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(400, 200, texture)
        var r = Recipe.neutral
        r.spots = [RetouchSpot(kind: .heal, x: 0.75, y: 0.5, sx: 0.25, sy: 0.5, radius: 0.02)]     // at (300, 100), radius 8
        func tile(_ rect: CGRect) throws {
            let part = try graph.crop(img.texture, to: MTLRegionMake2D(Int(rect.minX), Int(rect.minY), Int(rect.width), Int(rect.height)))
            _ = try graph.render(LinearImage(texture: part, fullSize: img.fullSize), recipe: r, frame: rect, sourceFrame: rect,
                                 patches: { _ in (img.texture, .zero) })
        }
        RetouchPass.dispatches.withLock { $0 = 0 }
        try tile(CGRect(x: 0, y: 0, width: 200, height: 200))
        XCTAssertEqual(RetouchPass.dispatches.withLock { $0 }, 0)
        try tile(CGRect(x: 200, y: 0, width: 200, height: 200))
        XCTAssertEqual(RetouchPass.dispatches.withLock { $0 }, 2, "a ring and a spot")
    }

    // MARK: support

    /// The pass alone on the whole picture: the input and the retouched copy, read back.
    private func retouch(_ spots: [RetouchSpot], _ img: LinearImage) throws -> (input: [Float], output: [Float]) {
        let gpu = try GPU.shared(), pass = try RetouchPass(gpu: gpu), cb = try XCTUnwrap(gpu.developQueue.makeCommandBuffer())
        let out = try pass.encode(spots, source: img.texture, sourceFrame: CGRect(origin: .zero, size: img.fullSize), fullSize: img.fullSize,
                                  patches: nil, on: cb)
        cb.commit(); cb.waitUntilCompleted()
        XCTAssertNil(cb.error)
        return (gpu.read(img.texture), gpu.read(out))
    }

    /// Detail in every pixel, so a copy from anywhere else shows.
    private func texture(_ x: Int, _ y: Int) -> SIMD3<Float> {
        SIMD3(0.1 + Float((x * 7 + y * 13) % 61) / 100, 0.1 + Float((x * 3 + y * 29) % 47) / 100, 0.1 + Float((x * y) % 37) / 100)
    }

    private func image(_ w: Int, _ h: Int, _ f: (Int, Int) -> SIMD3<Float>) throws -> LinearImage {
        let gpu = try GPU.shared(), t = try gpu.texture(width: w, height: h)
        var px = [Float16](repeating: 1, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let c = f(x, y), i = (y * w + x) * 4
            px[i] = Float16(c.x); px[i + 1] = Float16(c.y); px[i + 2] = Float16(c.z)
        } }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        return LinearImage(texture: t, fullSize: CGSize(width: w, height: h))
    }

    private func maxDiff(_ a: [Float], _ b: [Float], file: StaticString = #filePath, line: UInt = #line) -> Float {
        XCTAssertEqual(a.count, b.count, file: file, line: line)
        // max() drops NaN, so a NaN would otherwise pass.
        XCTAssertTrue(a.allSatisfy(\.isFinite), "first has NaN or inf", file: file, line: line)
        XCTAssertTrue(b.allSatisfy(\.isFinite), "second has NaN or inf", file: file, line: line)
        return zip(a, b).map { abs($0 - $1) }.max() ?? 0
    }

    /// A processed negative of the texture pattern, as in RenderGraphMaskTests.
    private func stored(width: Int, height: Int) async throws -> (Developer, UUID, URL) {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory()), dir = try temporaryDirectory()
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<height { for x in 0..<width {
            let c = texture(x / 3, y / 3), i = (y * width + x) * 4
            px[i] = UInt8(min(c.x, 1) * 255); px[i + 1] = UInt8(min(c.y, 1) * 255); px[i + 2] = UInt8(min(c.z, 1) * 255)
        } }
        let src = dir.appendingPathComponent("p.tiff")
        let dest = CGImageDestinationCreateWithURL(src as CFURL, UTType.tiff.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: src])
        return (try Developer(gpu: gpu, store: store), n.id, try await store.url(for: .processed, of: n.id))
    }
}
