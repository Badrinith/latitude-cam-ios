import XCTest
import Metal
import CoreGraphics
import simd
import ImageIO
import UniformTypeIdentifiers
@testable import LatitudeKit

/// The light leak, dust and scratches, date stamp and border in the render graph (plan 6D, Task 2).
final class RenderGraphEffectsTests: XCTestCase {
    private let day = StampDate(StampDate.gregorian.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 12))!)!

    func testNeutralEffectsAreBitExact() async throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200, pattern)
        var r = Recipe.neutral; r.effects.unknown = ["later": .number(1)]
        XCTAssertTrue(r.effects.isNeutral)
        XCTAssertFalse(SpatialPass.needed(r))
        var on = r; on.effects.dateStamp = true       // the stamp on, but no date: nothing to print
        let plain = try graph.render(img, recipe: r, seed: 3, stamp: nil, picture: nil)
        for (recipe, stamp) in [(r, day), (on, nil)] as [(Recipe, StampDate?)] {
            let new = try graph.render(img, recipe: recipe, seed: 3, stamp: stamp)
            XCTAssertEqual(new.width, plain.width); XCTAssertEqual(new.height, plain.height)
            XCTAssertEqual(gpu.read(new), gpu.read(plain))
            // In tiles of 128, so the bottom-right tile is partial (44 x 72).
            let oldTiles = try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: 3, tile: 128)
            let newTiles = try graph.renderInTiles(img, recipe: recipe, asShot: .d65, grain: true, seed: 3, tile: 128, stamp: stamp)
            XCTAssertEqual(gpu.read(newTiles), gpu.read(oldTiles))
        }
        // Through the developer, which reads the stamp from the negative: the bottom-right partial tile is the plain tile.
        let (dev, id, url) = try await stored(width: 1300, height: 1100)
        let session = try await dev.session(id, recipe: r, source: .processed)
        let region = CGRect(x: 1024, y: 1024, width: 276, height: 76)
        let tile = gpu.read(try session.tile(region))
        let plainTile = gpu.read(try graph.render(try RawDecoder(gpu: gpu).decode(url, region: region), recipe: .neutral, frame: region,
                                                  seed: Developer.seed(for: id)))
        XCTAssertEqual(tile, plainTile)
    }

    func testEachEffectChangesOnlyWhereItShould() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200, pattern), w = 300, h = 200
        var base = Recipe.neutral; base.film.grain = 0
        let neutral = gpu.read(try graph.render(img, recipe: base, seed: 3))
        func with(_ e: Effects) throws -> [Float] {
            var r = base; r.effects = e
            return gpu.read(try graph.render(img, recipe: r, seed: 3, stamp: day))
        }
        func px(_ a: [Float], _ x: Int, _ y: Int) -> SIMD3<Float> { let i = (y * w + x) * 4; return SIMD3(a[i], a[i + 1], a[i + 2]) }
        func change(_ a: [Float], _ x: Int, _ y: Int) -> Float { abs(px(a, x, y) - px(neutral, x, y)).max() }

        // Leak: from the right edge. Its exponential tail reaches the left tenth at about 5e-4 of display light, so that
        // side is held to a 1/255 step rather than bit-equal; the right tenth must move far more.
        let leak = try with(Effects(leak: 1))
        var right: Float = 0, left: Float = 0
        for y in 0..<h { for x in 0..<30 { left = max(left, change(leak, x, y)); right = max(right, change(leak, w - 1 - x, y)) } }
        XCTAssertGreaterThan(right, 0.1)
        XCTAssertLessThanOrEqual(left, 1.0 / 255)

        // Border: every pixel within 3% of the short edge, and the centre untouched.
        let edge = 0.03 * 200.0
        func inBorder(_ x: Int, _ y: Int) -> Bool {
            min(min(Double(x) + 0.5, Double(w - x) - 0.5), min(Double(y) + 0.5, Double(h - y) - 0.5)) < edge
        }
        for (border, test) in [(FilmBorder.white, { (v: Float) in v >= 0.9 }), (.black, { (v: Float) in v <= 0.02 })] {
            let out = try with(Effects(border: border))
            for y in 0..<h { for x in 0..<w {
                if inBorder(x, y) { XCTAssertTrue(test(px(out, x, y).min()) && test(px(out, x, y).max()), "\(border) \(x),\(y)") }
                if x >= 30 && x < w - 30 && y >= 30 && y < h - 30 { XCTAssertEqual(px(out, x, y), px(neutral, x, y)) }
            } }
        }

        // Dust: some marks, and none of them darkens a channel.
        let dust = try with(Effects(dust: 1))
        var marked = 0
        for i in 0..<(w * h * 4) where i % 4 != 3 { XCTAssertGreaterThanOrEqual(dust[i], neutral[i] - 1.0 / 255) }
        for y in 0..<h { for x in 0..<w where change(dust, x, y) > 1.0 / 255 { marked += 1 } }
        XCTAssertGreaterThan(marked, 0)

        // Date stamp: only in the bottom-right 40% x 15%, and orange where it shows.
        let stamp = try with(Effects(dateStamp: true))
        var orange = 0
        for y in 0..<h { for x in 0..<w where change(stamp, x, y) > 0 {
            XCTAssertTrue(Double(x) >= 0.6 * Double(w) && Double(y) >= 0.85 * Double(h), "stamp at \(x),\(y)")
            if change(stamp, x, y) > 0.05 {
                let c = px(stamp, x, y)
                XCTAssertTrue(c.x > c.y && c.y > c.z, "\(c) at \(x),\(y)")
                orange += 1
            }
        } }
        XCTAssertGreaterThan(orange, 20)
    }

    func testEffectTilesEqualTheWholeFrame() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200, pattern)
        var crop = Crop(aspect: .fourFive, quarterTurns: 1)
        crop.rect = CropGeometry.centredRect(aspect: .fourFive, turned: false,
                                             transformedSize: CropGeometry(crop: crop, fullSize: img.fullSize).transformedSize)
        let g = CropGeometry(crop: crop, fullSize: img.fullSize)
        for border in [FilmBorder.black, .white] {
            var r = Recipe.neutral; r.crop = crop; r.film.grain = 0.5
            r.effects = Effects(leak: 1, dust: 1, border: border, dateStamp: true)
            let whole = try graph.render(img, recipe: r, seed: 3, geometry: g, stamp: day)
            let tiles = try graph.renderInTiles(img, recipe: r, asShot: .d65, grain: true, seed: 3, tile: 128, geometry: g, stamp: day)
            XCTAssertGreaterThan(whole.height, 128, "more than one row of tiles")
            XCTAssertEqual(tiles.width, whole.width); XCTAssertEqual(tiles.height, whole.height)
            XCTAssertEqual(gpu.read(tiles), gpu.read(whole), "\(border)")
        }
    }

    func testEditorPlacesEffectsOnTheCropWindow() throws {
        let gpu = try GPU.shared(), img = try image(300, 200, pattern)
        let open = OpenNegative(image: img, asShot: .d65, seed: 3, stamp: day)
        let dev = try Developer(gpu: gpu, store: try NegativeStore(root: try temporaryDirectory()))
        var r = Recipe.neutral; r.film.grain = 0
        r.crop = Crop(rect: CGRect(x: 0.25, y: 0, width: 0.5, height: 1))
        r.effects = Effects(leak: 0.5, border: .white, dateStamp: true)
        func canvas(_ r: Recipe) throws -> [Float] {
            let t = try gpu.texture(width: 300, height: 200), cb = try XCTUnwrap(gpu.developQueue.makeCommandBuffer())
            try dev.encode(open, recipe: r, into: t, on: cb, crop: false)
            cb.commit(); cb.waitUntilCompleted()
            return gpu.read(t)
        }
        let edited = try canvas(r)
        let cropped = try dev.render(open, recipe: r)
        XCTAssertEqual(cropped.width, 150); XCTAssertEqual(cropped.height, 200)
        let out = gpu.read(cropped)
        var worst: Float = 0
        for y in 0..<200 { for x in 0..<150 { for c in 0..<3 {
            worst = max(worst, abs(edited[(y * 300 + x + 75) * 4 + c] - out[(y * 150 + x) * 4 + c]))
        } } }
        XCTAssertLessThanOrEqual(worst, 1.0 / 255)
        var plain = r; plain.effects = Effects()
        let before = try canvas(plain)
        for y in 0..<200 { for x in Array(0..<75) + Array(225..<300) { for c in 0..<4 {
            XCTAssertEqual(edited[(y * 300 + x) * 4 + c], before[(y * 300 + x) * 4 + c], "\(x),\(y)")
        } } }
    }

    /// The editor's window against the export with a turned, flipped, straightened 4:5 crop and glow: the glow's blur must be
    /// sized on the window, not the canvas. The two sample the source a fraction of a pixel apart, so the mean is held, not the worst.
    func testEditorMatchesTheExportOnATurnedStraightenedCrop() throws {
        let gpu = try GPU.shared(), w = 600, h = 400
        // Smooth, with bright blobs for the glow to spread, so a sub-pixel offset alone changes little.
        let img = try image(w, h) { x, y in
            let fx = Float(x), fy = Float(y)
            var v = SIMD3<Float>(0.1 + fx / 3000, 0.08 + fy / 3000, 0.06)
            for (cx, cy) in [(200, 150), (420, 250), (300, 300)] as [(Float, Float)] {
                v += SIMD3(repeating: 6 * exp(-((fx - cx) * (fx - cx) + (fy - cy) * (fy - cy)) / 200))
            }
            return v
        }
        let open = OpenNegative(image: img, asShot: .d65, seed: 3, stamp: day)
        let dev = try Developer(gpu: gpu, store: try NegativeStore(root: try temporaryDirectory()))
        var crop = Crop(aspect: .fourFive, quarterTurns: 1, flipped: true, straighten: 3)
        crop.rect = CropGeometry.centredRect(aspect: .fourFive, turned: false,
                                             transformedSize: CropGeometry(crop: crop, fullSize: img.fullSize).transformedSize)
        var r = Recipe.neutral; r.film.grain = 0; r.crop = crop
        r.effects = Effects(leak: 0.5, glow: 1, border: .black, dateStamp: true)
        let g = CropGeometry(crop: r.crop, fullSize: img.fullSize), box = g.uncropped().outputSize
        let cw = Int(box.width), ch = Int(box.height)
        let t = try gpu.texture(width: cw, height: ch), cb = try XCTUnwrap(gpu.developQueue.makeCommandBuffer())
        try dev.encode(open, recipe: r, into: t, on: cb, crop: false)
        cb.commit(); cb.waitUntilCompleted()
        let edited = gpu.read(t), cropped = try dev.render(open, recipe: r), out = gpu.read(cropped)
        let ow = cropped.width, oh = cropped.height
        let window = CGRect(x: g.crop.rect.minX * box.width, y: g.crop.rect.minY * box.height,
                            width: g.crop.rect.width * box.width, height: g.crop.rect.height * box.height)
        var sum: Float = 0, n = 0
        for y in 0..<oh { for x in 0..<ow {
            let cx = Int((window.minX + (Double(x) + 0.5) * window.width / Double(ow)).rounded(.down))
            let cy = Int((window.minY + (Double(y) + 0.5) * window.height / Double(oh)).rounded(.down))
            guard cx >= 0, cy >= 0, cx < cw, cy < ch else { continue }
            for c in 0..<3 { sum += abs(edited[(cy * cw + cx) * 4 + c] - out[(y * ow + x) * 4 + c]) }
            n += 3
        } }
        let mean = sum / Float(n)
        print("editor against export, mean difference: \(mean * 255)/255")
        // Measured 0.16/255 when the blurs follow the window, 0.96/255 when they follow the canvas.
        XCTAssertLessThanOrEqual(mean, 0.4 / 255)
    }

    /// Dust is sized on the picture, so a small render shows on average what the full one does scaled down.
    func testDustWeighsTheSameAtEveryScale() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), full = CGSize(width: 2400, height: 1600)
        var off = Recipe.neutral; off.film.grain = 0
        var on = off; on.effects.dust = 1
        func meanChange(_ k: Int) throws -> Float {
            let grey = try image(2400 / k, 1600 / k) { _, _ in SIMD3(repeating: 0.18) }
            let img = LinearImage(texture: grey.texture, fullSize: full)
            let a = gpu.read(try graph.render(img, recipe: off, seed: 3)), b = gpu.read(try graph.render(img, recipe: on, seed: 3))
            var sum: Float = 0
            for i in 0..<a.count where i % 4 != 3 { sum += b[i] - a[i] }
            return sum / Float(a.count / 4 * 3)
        }
        // The mean of the full render's change is the mean of its 8x downsample's.
        let big = try meanChange(1), small = try meanChange(8)
        print("dust mean change, full \(big), 1/8 \(small)")
        XCTAssertGreaterThan(big, 0)
        XCTAssertLessThanOrEqual(abs(small - big), 0.25 * big)
    }

    func testStampSitsBottomRightAtEveryScale() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), full = CGSize(width: 1200, height: 800)
        var crop = Crop(aspect: .fourFive, quarterTurns: 1)
        crop.rect = CropGeometry.centredRect(aspect: .fourFive, turned: false, transformedSize: CropGeometry(crop: crop, fullSize: full).transformedSize)
        let g = CropGeometry(crop: crop, fullSize: full)
        var off = Recipe.neutral; off.crop = crop; off.film.grain = 0
        var on = off; on.effects.dateStamp = true
        func box(_ k: Int) throws -> SIMD4<Double> {
            let grey = try image(1200 / k, 800 / k) { _, _ in SIMD3(repeating: 0.18) }
            let img = LinearImage(texture: grey.texture, fullSize: full)
            let a = try graph.render(img, recipe: off, geometry: g, stamp: day), b = try graph.render(img, recipe: on, geometry: g, stamp: day)
            let pa = gpu.read(a), pb = gpu.read(b), w = a.width, h = a.height
            var lo = SIMD2(Int.max, Int.max), hi = SIMD2(-1, -1)
            for y in 0..<h { for x in 0..<w {
                let i = (y * w + x) * 4
                guard pb[i] - pa[i] > 0.1, pb[i] > pb[i + 1], pb[i + 1] > pb[i + 2] else { continue }
                lo = simd_min(lo, SIMD2(x, y)); hi = simd_max(hi, SIMD2(x + 1, y + 1))
            } }
            XCTAssertGreaterThanOrEqual(hi.x, 0, "a stamp at 1/\(k)")
            return SIMD4(Double(lo.x) / Double(w), Double(lo.y) / Double(h), Double(hi.x) / Double(w), Double(hi.y) / Double(h))
        }
        let big = try box(1), small = try box(4)
        XCTAssertGreaterThan(big.x, 0.5); XCTAssertGreaterThan(big.y, 0.85)
        XCTAssertLessThan(big.z, 1); XCTAssertLessThan(big.w, 1)
        XCTAssertLessThanOrEqual(abs(big - small).max(), 0.01, "\(big) \(small)")
    }

    func testAbsurdEffectsRenderAsClamped() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), img = try image(300, 200, pattern)
        for e in [Effects(leak: 1e300, dust: -1e9), Effects(leak: .nan)] {
            var absurd = Recipe.neutral; absurd.effects = e
            var clamped = absurd; clamped.effects = e.clamped()
            let a = gpu.read(try graph.render(img, recipe: absurd, seed: 3, stamp: day))
            XCTAssertEqual(a, gpu.read(try graph.render(img, recipe: clamped, seed: 3, stamp: day)))
            XCTAssertTrue(a.allSatisfy(\.isFinite))
        }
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

    /// A processed negative of the pattern, shot today, as a 16-bit TIFF so it reads back as written.
    private func stored(width: Int, height: Int) async throws -> (Developer, UUID, URL) {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory()), dir = try temporaryDirectory()
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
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
        return (try Developer(gpu: gpu, store: store), n.id, try await store.url(for: .processed, of: n.id))
    }
}
