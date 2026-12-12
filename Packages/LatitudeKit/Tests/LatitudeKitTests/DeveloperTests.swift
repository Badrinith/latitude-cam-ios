import XCTest
import Metal
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import LatitudeKit

final class DeveloperTests: XCTestCase {
    private func stored(_ layer: Layer = .sensorRAW, _ name: String = "sensor.dng") async throws -> (Developer, NegativeStore, UUID, GPU) {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [layer], processed: false, photosAssetID: nil)
        try await store.add(n, files: [layer: try fixture(name)])
        return (try Developer(gpu: gpu, store: store), store, n.id, gpu)
    }
    func testPreviewIsTheAskedSize() async throws {
        let (dev, _, id, _) = try await stored()
        let t = try await dev.preview(id, longEdge: 400)
        XCTAssertEqual(max(t.width, t.height), 400)
    }
    func testEditorPathAndExportPathAgree() async throws {
        // Spec §15: one renderer. A full-size tile averaged down must match the same part of the preview.
        let (dev, _, id, gpu) = try await stored()
        var r = Recipe.neutral; r.film.grain = 0; r.exposure = 0.5
        let full = try await dev.fullSize(id), scale = 8
        let previewTexture = try await dev.preview(id, recipe: r, longEdge: Int(max(full.width, full.height)) / scale)
        let preview = gpu.read(previewTexture)
        let pw = previewTexture.width   // the decoder rounds the short edge, so the real width, not full.width / scale
        let region = CGRect(x: 1024, y: 1024, width: 512, height: 512)
        let tile = gpu.read(try await dev.tile(id, recipe: r, region: region))
        var worst: Float = 0
        for y in 0..<(512 / scale) { for x in 0..<(512 / scale) {
            var sum: Float = 0
            for dy in 0..<scale { for dx in 0..<scale { sum += tile[((y*scale+dy) * 512 + x*scale+dx) * 4 + 1] } }
            let p = preview[((1024 / scale + y) * pw + 1024 / scale + x) * 4 + 1]
            worst = max(worst, abs(sum / Float(scale * scale) - p))
        } }
        XCTAssertLessThan(worst, 0.03)
    }
    /// A preview past the editor's size runs the Detail pre-pass in tiles: never on more than a tile plus its halo, and the same picture as the whole frame.
    func testALargePreviewWithDetailRunsThePrePassInTilesAndMatchesTheWholeFrame() throws {
        let gpu = try GPU.shared(), w = 2600, h = 1700, full = CGSize(width: 5200, height: 3400)
        var px = [Float16](repeating: 0, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let edge: Float = (x / 97 + y / 61) % 2 == 0 ? 0.6 : 0.2, grain = Float((x &* 7919 &+ y &* 104729) % 64) / 640
            for c in 0..<3 { px[(y * w + x) * 4 + c] = Float16(edge + grain + Float(c) * 0.02) }
            px[(y * w + x) * 4 + 3] = 1
        } }
        let t = try gpu.texture(width: w, height: h)
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        let open = OpenNegative(image: LinearImage(texture: t, fullSize: full), asShot: .d65, seed: 5)
        let dev = try Developer(gpu: gpu, store: try NegativeStore(root: try temporaryDirectory())), graph = try RenderGraph(gpu: gpu)
        var detail = Recipe.neutral; detail.film.grain = 0.5
        detail.detail = Detail(sharpen: 1, clarity: 1, texture: -0.5, dehaze: 0.6, noise: 1, colourNoise: 1)
        var warped = detail; warped.optics.distortion = 0.7; warped.optics.fringe = 1
        for (name, r) in [("detail", detail), ("detail+warp", warped)] {
            let whole = gpu.read(try graph.render(open.image, recipe: r, asShot: .d65, seed: 5))
            SpatialPass.largestEdge.withLock { $0 = 0 }
            let tiled = gpu.read(try dev.render(open, recipe: r))
            let reach = SpatialPass.largestEdge.withLock { $0 }
            // A tile's halo at this scale is at most the full-size halo, plus 2 px; a warp's source margin adds a few more.
            let halo = SpatialPass.halo(r, fullSize: full) + 2
            print("prepass largest edge \(name): \(reach)")
            XCTAssertLessThanOrEqual(reach, Developer.tileEdge + 2 * halo + 64, name)
            XCTAssertLessThan(reach, w, name)
            XCTAssertEqual(tiled.count, whole.count)
            XCTAssertLessThanOrEqual(zip(tiled, whole).map { abs($0 - $1) }.max() ?? 1, 2.0 / 255, name)
        }
    }
    func testAPictureNoLargerThanTheEditorsIsStillOneWholePass() throws {
        let gpu = try GPU.shared(), t = try gpu.texture(width: 2048, height: 64)
        let open = OpenNegative(image: LinearImage(texture: t, fullSize: CGSize(width: 4096, height: 128)), asShot: .d65, seed: 1)
        let dev = try Developer(gpu: gpu, store: try NegativeStore(root: try temporaryDirectory()))
        var r = Recipe.neutral; r.detail.sharpen = 1
        SpatialPass.largestEdge.withLock { $0 = 0 }
        _ = try dev.render(open, recipe: r)
        XCTAssertEqual(SpatialPass.largestEdge.withLock { $0 }, 2048)
    }
    func testTilesMatchTheWholeFrame() async throws {
        // Detail is spatial: a tile is rendered with a halo, so its pixels must agree with the same pixels of the whole frame.
        // The second recipe warps too, so each tile reads a source region that is not its own.
        let (dev, _, id, gpu) = try await stored()
        var detail = Recipe.neutral; detail.film.grain = 0
        detail.detail = Detail(sharpen: 1, clarity: 1, texture: -0.5, dehaze: 0.6, noise: 1, colourNoise: 1)
        var warped = detail; warped.optics.distortion = 0.7; warped.optics.fringe = 1
        let full = try await dev.fullSize(id), w = Int(full.width), h = Int(full.height)
        for (name, r) in [("detail", detail), ("detail+warp", warped)] {
            let session = try await dev.session(id, recipe: r)
            let whole = gpu.read(try session.tile(CGRect(origin: .zero, size: full)))
            for region in [CGRect(x: 1024, y: 1024, width: 512, height: 512), CGRect(x: w - 512, y: h - 512, width: 512, height: 512)] {
                let tile = gpu.read(try session.tile(region)), x0 = Int(region.minX), y0 = Int(region.minY)
                var worst: Float = 0
                for y in 0..<512 { for x in 0..<512 { for c in 0..<3 {
                    worst = max(worst, abs(tile[(y * 512 + x) * 4 + c] - whole[((y0 + y) * w + x0 + x) * 4 + c]))
                } } }
                XCTAssertLessThanOrEqual(worst, 2.0 / 255, "\(name) \(region)")
            }
        }
    }
    func testRecipeChangesThePictureAndTheSavedRecipeIsTheDefault() async throws {
        let (dev, store, id, gpu) = try await stored()
        let plain = gpu.read(try await dev.preview(id, longEdge: 128))
        var bright = Recipe.neutral; bright.exposure = 1
        try await store.setRecipe(bright, for: id)
        let saved = gpu.read(try await dev.preview(id, longEdge: 128))
        XCTAssertGreaterThan(saved.reduce(0, +), plain.reduce(0, +))
    }
    func testPreviewWithNoSizeIsOutOfBoundsBeforeTouchingTheStore() async throws {
        let dev = try Developer(gpu: .shared(), store: try NegativeStore(root: try temporaryDirectory()))
        for edge in [0, -1] {
            do { _ = try await dev.preview(UUID(), longEdge: edge); XCTFail("expected outOfBounds") }
            catch { XCTAssertEqual(error as? RawError, .outOfBounds) }   // an unknown id would otherwise be unknownNegative
        }
    }
    func testMissingLayerFileThrowsLayerMissing() async throws {
        let (dev, store, id, _) = try await stored()
        try FileManager.default.removeItem(at: try await store.url(for: .sensorRAW, of: id))
        do { _ = try await dev.preview(id, longEdge: 128); XCTFail("expected layerMissing") }
        catch { XCTAssertEqual(error as? StoreError, .layerMissing(.sensorRAW)) }
    }
    func testAskingForALayerThatWasNeverSavedThrowsLayerMissing() async throws {
        let (dev, _, id, _) = try await stored()
        do { _ = try await dev.preview(id, source: .proRAW, longEdge: 128); XCTFail("expected layerMissing") }
        catch { XCTAssertEqual(error as? StoreError, .layerMissing(.proRAW)) }
    }

    // MARK: grain seed from the negative's id (final fix item 8)

    func testTheSeedDependsOnlyOnTheID() throws {
        let id = try XCTUnwrap(UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF"))
        XCTAssertEqual(Developer.seed(for: id), Developer.seed(for: id))
        XCTAssertEqual(Developer.seed(for: id), 0xED00_0B90)        // FNV-1a, checked by hand; pinned: the same id gives the same grain in every build and launch
        XCTAssertNotEqual(Developer.seed(for: id), Developer.seed(for: UUID()))
    }
    func testTwoNegativesOfTheSameFileGetDifferentGrain() async throws {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        var r = Recipe.neutral; r.film.grain = 1
        var ids: [UUID] = []
        for _ in 0..<2 {
            let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: r, layers: [.sensorRAW], processed: false, photosAssetID: nil)
            try await store.add(n, files: [.sensorRAW: try fixture("sensor.dng")]); ids.append(n.id)
        }
        let dev = try Developer(gpu: gpu, store: store)
        let a = gpu.read(try await dev.tile(ids[0], region: CGRect(x: 512, y: 512, width: 128, height: 128)))
        let again = gpu.read(try await dev.tile(ids[0], region: CGRect(x: 512, y: 512, width: 128, height: 128)))
        let b = gpu.read(try await dev.tile(ids[1], region: CGRect(x: 512, y: 512, width: 128, height: 128)))
        XCTAssertTrue(a == again, "the same negative gave different grain")   // booleans: a failure must not print the photo's pixels
        XCTAssertTrue(a != b, "two negatives share one grain field")
    }

    // MARK: the editor's develop path (plan 3A, Task 3)

    /// A small colourful processed negative (a HEIF the camera might have made), with every tool on and grain on.
    private func storedHEIF(w: Int = 96, h: Int = 64) async throws -> (Developer, UUID, GPU) {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for y in 0..<h { for x in 0..<w {
            ctx.setFillColor(CGColor(colorSpace: cs, components: [CGFloat(x) / CGFloat(w), CGFloat(y) / CGFloat(h), CGFloat((x + y) % 17) / 16, 1])!)
            ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
        } }
        let url = try temporaryDirectory().appendingPathComponent("ramp.heic")
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: url])
        return (try Developer(gpu: gpu, store: store), n.id, gpu)
    }
    private var everyTool: Recipe {
        var r = Recipe.neutral
        r.contrast = 0.4; r.highlights = -0.6; r.shadows = 0.5; r.whites = 0.3; r.blacks = -0.2
        r.temperature = 7500; r.tint = 0.2; r.vibrance = 0.5; r.saturation = -0.3; r.film.grain = 1
        return r
    }
    func testOpenThenRenderEqualsPreview() async throws {
        let (dev, id, gpu) = try await storedHEIF()
        let open = try await dev.open(id, source: .processed, longEdge: 256)
        let preview = try await dev.preview(id, recipe: everyTool, source: .processed, longEdge: 256)
        XCTAssertEqual(gpu.read(try dev.render(open, recipe: everyTool)), gpu.read(preview))
    }
    func testEditorPathMatchesExportPath() async throws {
        // Spec §15: one renderer. The editor's whole frame at full size must match the export's tile of the whole frame.
        let (dev, id, gpu) = try await storedHEIF()
        let full = try await dev.fullSize(id, source: .processed)
        let editor = gpu.read(try dev.render(try await dev.open(id, source: .processed, longEdge: Int(max(full.width, full.height))), recipe: everyTool))
        let export = gpu.read(try await dev.session(id, recipe: everyTool, source: .processed).tile(CGRect(origin: .zero, size: full)))
        XCTAssertEqual(editor.count, export.count)
        let worst = zip(editor, export).map { abs($0 - $1) }.max() ?? 1
        XCTAssertLessThanOrEqual(worst, 1 / 1023)
    }
    /// The date stamp reaches the picture from the negative's `shotAt` through every entry point: the preview (`open`), the export's
    /// tiles (`session`) and a scaled copy.
    func testTheStampPrintsTheNegativesDayEverywhere() async throws {
        let w = 1500, h = 1500, cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(colorSpace: cs, components: [0.4, 0.4, 0.4, 1])!)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let url = try temporaryDirectory().appendingPathComponent("grey.tiff")
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.tiff.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let shot = try XCTUnwrap(StampDate.gregorian.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 12)))
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: shot, recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: url])
        let dev = try Developer(gpu: gpu, store: store)
        var r = Recipe.neutral; r.film.grain = 0; r.effects.dateStamp = true

        /// Orange pixels in the bottom-right 40% x 15% of the picture, and none elsewhere. `t` sits at `at` in a picture `size` big.
        func orange(_ t: MTLTexture, _ name: String, at: CGPoint = .zero, of size: CGSize? = nil) -> Int {
            let px = gpu.read(t), tw = t.width, th = t.height, size = size ?? CGSize(width: tw, height: th)
            var inside = 0, outside = 0
            for y in 0..<th { for x in 0..<tw {
                let i = (y * tw + x) * 4
                guard px[i] - px[i + 2] > 0.1, px[i] > px[i + 1], px[i + 1] > px[i + 2] else { continue }
                if Double(x) + at.x >= 0.6 * size.width && Double(y) + at.y >= 0.85 * size.height { inside += 1 } else { outside += 1 }
            } }
            XCTAssertEqual(outside, 0, name)
            return inside
        }
        let preview = try await dev.preview(n.id, recipe: r, source: .processed, longEdge: 750)
        XCTAssertGreaterThan(orange(preview, "preview"), 20, "preview")
        let region = CGRect(x: 1024, y: 1024, width: 476, height: 476)
        let tile = try await dev.session(n.id, recipe: r, source: .processed).tile(region)
        XCTAssertGreaterThan(orange(tile, "export tile", at: region.origin, of: CGSize(width: w, height: h)), 20, "export tile")
        let open = try await dev.open(n.id, source: .processed, longEdge: 1500)
        XCTAssertEqual(open.stamp, StampDate(shot))
        let cb = try XCTUnwrap(gpu.developQueue.makeCommandBuffer())
        let small = try open.scaled(toLongEdge: 750, gpu: gpu, on: cb)
        cb.commit(); await cb.completed()
        XCTAssertEqual(small.stamp, open.stamp)
        XCTAssertGreaterThan(orange(try dev.render(small, recipe: r), "scaled"), 20, "scaled")
    }

    /// The recipe's lens-correction flag reaches the decoder from every entry point. The file is only opened, not judged.
    func testTheRecipesLensCorrectionFlagReachesTheDecoder() async throws {
        let (dev, _, id, _) = try await stored()
        for flag in [false, true, false] {
            var r = Recipe.neutral; r.optics.lensCorrection = flag
            RawDecoder.lastLensCorrection.withLock { $0 = nil }
            _ = try await dev.preview(id, recipe: r, longEdge: 64)
            XCTAssertEqual(RawDecoder.lastLensCorrection.withLock { $0 }, flag, "preview")
            RawDecoder.lastLensCorrection.withLock { $0 = nil }
            _ = try await dev.session(id, recipe: r)
            XCTAssertEqual(RawDecoder.lastLensCorrection.withLock { $0 }, flag, "session")
            RawDecoder.lastLensCorrection.withLock { $0 = nil }
            _ = try await dev.fullSize(id, lensCorrection: flag)
            XCTAssertEqual(RawDecoder.lastLensCorrection.withLock { $0 }, flag, "fullSize")
        }
    }
    func testOpenReadsTheAsShotWhite() async throws {
        let (dev, _, id, gpu) = try await stored()
        let open = try await dev.open(id, source: .sensorRAW, longEdge: 256)
        XCTAssertEqual(open.asShot, try RawDecoder(gpu: gpu).asShot(try fixture("sensor.dng")))
    }
    func testBestSourceIsSensorRAWThenProRAWThenProcessed() {
        func best(_ layers: Set<Layer>) -> Source {
            .best(for: Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: layers, processed: false, photosAssetID: nil))
        }
        XCTAssertEqual(best([.processed, .proRAW, .sensorRAW]), .sensorRAW)
        XCTAssertEqual(best([.processed, .proRAW]), .proRAW)
        XCTAssertEqual(best([.processed]), .processed)
    }
    func testExportGetsTheRawsAsShotWhite() async throws {
        let (dev, _, id, gpu) = try await stored()
        var r = Recipe.neutral; r.film.grain = 0; r.temperature = 3200; r.tint = 0.3
        let url = try fixture("sensor.dng"), decoder = try RawDecoder(gpu: gpu), region = CGRect(x: 1024, y: 1024, width: 64, height: 64)
        let tile = gpu.read(try await dev.session(id, recipe: r).tile(region))
        let by = gpu.read(try RenderGraph(gpu: gpu).render(try decoder.decode(url, region: region), recipe: r, asShot: try decoder.asShot(url),
                                                           frame: region, seed: Developer.seed(for: id)))
        XCTAssertEqual(tile.count, by.count)
        XCTAssertLessThanOrEqual(zip(tile, by).map { abs($0 - $1) }.max() ?? 1, 1 / 1023)
    }

    func testAScaledNegativeIsFilteredNotPointSampled() throws {
        let gpu = try GPU.shared(), n = 512, t = try gpu.texture(width: n, height: n)
        var px = [Float16](repeating: 1, count: n * n * 4)          // a one-pixel checkerboard of black and white
        for y in 0..<n { for x in 0..<n where (x + y) % 2 == 0 { for c in 0..<3 { px[(y * n + x) * 4 + c] = 0 } } }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: n * 8) }
        let open = OpenNegative(image: LinearImage(texture: t, fullSize: CGSize(width: 4032, height: 4032)), asShot: .d65, seed: 7)
        let cb = try XCTUnwrap(gpu.developQueue.makeCommandBuffer())
        let small = try open.scaled(toLongEdge: 64, gpu: gpu, on: cb)
        cb.commit(); cb.waitUntilCompleted()
        XCTAssertEqual(small.image.width, 64); XCTAssertEqual(small.image.height, 64)
        XCTAssertEqual(small.image.fullSize, open.image.fullSize); XCTAssertEqual(small.seed, 7); XCTAssertEqual(small.asShot, WhitePoint.d65)
        let out = gpu.read(small.image.texture)
        for i in stride(from: 0, to: out.count, by: 4) { XCTAssertEqual(out[i], 0.5, accuracy: 0.1) }   // a point sample would be 0 or 1; the corners ring a little
        let cb2 = try XCTUnwrap(gpu.developQueue.makeCommandBuffer())
        XCTAssertTrue(try open.scaled(toLongEdge: 1024, gpu: gpu, on: cb2).image.texture === t, "never scaled up")
    }
    func testChosenPrefersTheStoredSource() {
        var n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.sensorRAW, .proRAW], processed: false, photosAssetID: nil)
        XCTAssertEqual(Source.chosen(for: n), .sensorRAW)
        n.source = .proRAW
        XCTAssertEqual(Source.chosen(for: n), .proRAW)
    }
    func testChosenFallsBackWithoutItsLayer() {
        var n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        n.source = .proRAW
        XCTAssertEqual(Source.chosen(for: n), .sensorRAW)
    }
}
