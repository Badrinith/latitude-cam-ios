import XCTest
import ImageIO
import CoreGraphics
import Metal
import Synchronization
import UniformTypeIdentifiers
@testable import LatitudeKit

final class ExporterTests: XCTestCase {
    private func setUp(_ name: String = "sensor.dng", _ layer: Layer = .sensorRAW) async throws -> (Exporter, Developer, UUID, GPU) {
        let (ex, dev, id, gpu, _) = try await setUpWithStore(name, layer)
        return (ex, dev, id, gpu)
    }
    private func setUpWithStore(_ name: String = "sensor.dng", _ layer: Layer = .sensorRAW) async throws -> (Exporter, Developer, UUID, GPU, NegativeStore) {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [layer], processed: false, photosAssetID: nil)
        try await store.add(n, files: [layer: try fixture(name)])
        let dev = try Developer(gpu: gpu, store: store)
        return (Exporter(developer: dev, gpu: gpu), dev, n.id, gpu, store)
    }
    func testExportIsFullSizeP3AndTenBit() async throws {
        let (ex, dev, id, _) = try await setUp(), out = try temporaryDirectory().appendingPathComponent("a.heic")
        let size = try await ex.export(id, to: out)
        let full = try await dev.fullSize(id)
        XCTAssertEqual(size, full)
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil)), img = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
        XCTAssertEqual(CGSize(width: img.width, height: img.height), full)
        XCTAssertEqual(img.colorSpace?.name, CGColorSpace.displayP3)
        XCTAssertGreaterThanOrEqual(img.bitsPerComponent, 10)
    }
    func testACroppedExportIsTheCropsSizeAndUpright() async throws {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        var r = Recipe.neutral; r.crop = Crop(quarterTurns: 1, straighten: 5)
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: r, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: try ProcessedNegativeTests.greyHEIF(119, w: 1200, h: 900, in: try temporaryDirectory())])
        let dev = try Developer(gpu: gpu, store: store), out = try temporaryDirectory().appendingPathComponent("a.jpg")
        let size = try await Exporter(developer: dev, gpu: gpu).export(n.id, source: .processed, format: .jpeg, to: out)
        let expected = CropGeometry(crop: r.crop, fullSize: CGSize(width: 1200, height: 900)).outputSize
        XCTAssertEqual(size, expected)
        XCTAssertGreaterThan(size.height, size.width)                  // turned
        let fullSize = try await dev.fullSize(n.id, source: .processed); XCTAssertEqual(fullSize, expected)
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
        XCTAssertEqual(props[kCGImagePropertyOrientation] as? Int, 1)
        XCTAssertEqual(props[kCGImagePropertyPixelWidth] as? Int, Int(expected.width))
    }
    func testTilesMeetWithNoSeam() async throws {
        // A column either side of the first tile boundary must differ no more than neighbours elsewhere do.
        let (ex, _, id, _) = try await setUp(), out = try temporaryDirectory().appendingPathComponent("a.jpg")
        var r = Recipe.neutral; r.film.grain = 1
        try await ex.export(id, recipe: r, format: .jpeg, to: out)
        let img = try XCTUnwrap(CGImageSourceCreateImageAtIndex(try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil)), 0, nil))
        let data = try XCTUnwrap(img.dataProvider?.data as Data?), bpr = img.bytesPerRow, bpp = img.bitsPerPixel / 8
        func step(_ x: Int) -> Double { var s = 0.0; for y in stride(from: 0, to: img.height, by: 7) {
            s += abs(Double(data[y * bpr + x * bpp]) - Double(data[y * bpr + (x - 1) * bpp])) }; return s }
        let seam = step(Exporter.tileEdge), usual = (step(Exporter.tileEdge - 40) + step(Exporter.tileEdge + 40)) / 2
        XCTAssertLessThan(seam, usual * 1.5 + 50)
    }
    func testProgressCountsEveryTileOnce() async throws {
        let (ex, dev, id, _) = try await setUp(), out = try temporaryDirectory().appendingPathComponent("a.jpg")
        let full = try await dev.fullSize(id), e = CGFloat(Exporter.tileEdge)
        let expected = Int((full.width / e).rounded(.up)) * Int((full.height / e).rounded(.up))
        let seen = Counter()
        try await ex.export(id, format: .jpeg, to: out) { done, total in seen.add(done, total) }
        XCTAssertEqual(seen.calls, expected); XCTAssertEqual(seen.lastTotal, expected); XCTAssertEqual(seen.lastDone, expected)
    }
    func testProRaw48MegapixelsExportsWithoutAFullSizeFloatTexture() async throws {
        let (ex, _, id, gpu) = try await setUp("proraw.dng", .proRAW), out = try temporaryDirectory().appendingPathComponent("big.heic")
        gpu.resetLargestEdge()
        let size = try await ex.export(id, source: .proRAW, to: out)
        XCTAssertGreaterThan(size.width * size.height, 40_000_000)
        XCTAssertLessThanOrEqual(gpu.largestEdgeRequested, Exporter.tileEdge)   // no working texture was ever bigger than one tile
    }
    func testBadPixelsBecomeInRangeSamples() {
        let cases: [(Float, UInt16)] = [(.nan, 0), (.infinity, 65535), (-.infinity, 0), (-0.5, 0), (0, 0), (0.5, 32768), (1, 65535), (1.5, 65535)]
        var halves: [Float16] = cases.flatMap { [Float16($0.0), 0, 0, 1] }
        var out = [UInt16](repeating: 9, count: cases.count * 3)
        halves.withUnsafeMutableBufferPointer { h in out.withUnsafeMutableBytes {
            Exporter.copy(h, width: cases.count, height: 1, into: $0.baseAddress!, bytesPerRow: cases.count * 6)
        } }
        for (i, (v, want)) in cases.enumerated() {
            XCTAssertEqual(Int(out[i * 3]), Int(want), accuracy: 1, "\(v)")
            XCTAssertEqual(out[i * 3 + 1], 0)
        }
    }
    func testScratchSpaceThatCannotBeReservedThrows() {
        XCTAssertThrowsError(try MappedRaster(byteCount: 100_000_000_000_000)) { XCTAssertEqual($0 as? ExportError, .noScratchSpace) }
    }
    func testExportReplacesAnExistingFile() async throws {
        let (ex, _, id, _) = try await setUp(), dir = try temporaryDirectory(), out = dir.appendingPathComponent("a.jpg")
        try Data("old".utf8).write(to: out)
        try await ex.export(id, format: .jpeg, to: out)
        XCTAssertNotNil(CGImageSourceCreateImageAtIndex(try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil)), 0, nil))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["a.jpg"])   // no temporary left
    }
    func testFailedWriteLeavesTheExistingFileAlone() async throws {
        let (ex, _, id, _) = try await setUp(), dir = try temporaryDirectory(), out = dir.appendingPathComponent("a.jpg")
        try Data("old".utf8).write(to: out)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path) }
        do { try await ex.export(id, format: .jpeg, to: out); XCTFail("wrote into a read-only folder") }
        catch { XCTAssertEqual(error as? ExportError, .couldNotWrite) }
        XCTAssertEqual(try Data(contentsOf: out), Data("old".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["a.jpg"])
    }
    func testExportToAMissingFolderThrows() async throws {
        let (ex, _, id, _) = try await setUp(), dir = try temporaryDirectory()
        let out = dir.appendingPathComponent("missing").appendingPathComponent("a.jpg"), sibling = dir.appendingPathComponent("b.jpg")
        try Data("old".utf8).write(to: sibling)
        do { try await ex.export(id, format: .jpeg, to: out); XCTFail("wrote into a missing folder") }
        catch { XCTAssertEqual(error as? ExportError, .couldNotWrite) }
        XCTAssertEqual(try Data(contentsOf: sibling), Data("old".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["b.jpg"])
    }
    func testCancelledExportThrowsAndWritesNothing() async throws {
        let (ex, _, id, _) = try await setUp(), out = try temporaryDirectory().appendingPathComponent("a.jpg")
        let task = Task { try await ex.export(id, format: .jpeg, to: out) }
        task.cancel()
        do { _ = try await task.value; XCTFail("a cancelled export finished") } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: out.path))
    }

    // MARK: one session per export (final fix items 1 and 2)

    func testSavingANewRecipeDuringAnExportDoesNotChangeTheFile() async throws {
        let (ex, _, id, _, store) = try await setUpWithStore(), dir = try temporaryDirectory()
        let during = dir.appendingPathComponent("during.jpg"), plain = dir.appendingPathComponent("plain.jpg")
        let bright = { var r = Recipe.neutral; r.exposure = 2; return r }()
        try await ex.export(id, format: .jpeg, to: during) { done, _ in
            guard done == 1 else { return }
            // Test only: hold this export until the save has landed, so every later tile is made after it.
            let saved = DispatchSemaphore(value: 0)
            Task.detached { try? await store.setRecipe(bright, for: id); saved.signal() }
            saved.wait()
        }
        let saved = try await store.negative(id).recipe
        XCTAssertEqual(saved, bright)                            // the save did land during the export
        try await ex.export(id, recipe: .neutral, format: .jpeg, to: plain)
        XCTAssertEqual(try Data(contentsOf: during), try Data(contentsOf: plain))
    }
    func testTheRawFileIsOpenedOncePerExport() async throws {
        let (ex, _, id, _) = try await setUp(), out = try temporaryDirectory().appendingPathComponent("a.jpg")
        let before = RawDecoder.filesOpened.withLock { $0 }
        try await ex.export(id, format: .jpeg, to: out)
        XCTAssertEqual(RawDecoder.filesOpened.withLock { $0 } - before, 1)
    }

    /// The ProRAW memory check above, on the sensor fixture, so it runs without proraw.dng (final fix item 9).
    func testSensorExportMakesNoTextureBiggerThanATile() async throws {
        let (ex, _, id, gpu) = try await setUp(), out = try temporaryDirectory().appendingPathComponent("a.jpg")
        gpu.resetLargestEdge()
        let size = try await ex.export(id, format: .jpeg, to: out)
        XCTAssertGreaterThan(max(size.width, size.height), CGFloat(Exporter.tileEdge))   // the picture is bigger than a tile
        XCTAssertLessThanOrEqual(gpu.largestEdgeRequested, Exporter.tileEdge)
    }

    // MARK: exported pixels (final fix item 5)

    /// Mean R, G, B of `rect` in a decoded file, as Display P3 display values 0...1.
    private func means(_ image: CGImage, _ rect: CGRect) throws -> SIMD3<Double> {
        let crop = try XCTUnwrap(image.cropping(to: rect)), w = crop.width, h = crop.height
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        var px = [Float](repeating: 0, count: w * h * 4)
        try px.withUnsafeMutableBytes { buf in
            let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            let ctx = try XCTUnwrap(CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 32, bytesPerRow: w * 16, space: space, bitmapInfo: info))
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return Self.means(px, count: w * h)
    }
    private static func means(_ rgba: [Float], count: Int) -> SIMD3<Double> {
        var sum = SIMD3<Double>()
        for i in 0..<count { sum += SIMD3(Double(rgba[i * 4]), Double(rgba[i * 4 + 1]), Double(rgba[i * 4 + 2])) }
        return sum / Double(count)
    }
    func testExportedPixelsMatchTheDevelopedPicture() async throws {
        let (ex, dev, id, gpu) = try await setUp(), dir = try temporaryDirectory()
        var r = Recipe.neutral; r.film.grain = 0
        let full = try await dev.fullSize(id), W = Int(full.width), H = Int(full.height), e = Exporter.tileEdge, side = 64
        XCTAssertGreaterThan(W, e + 400); XCTAssertGreaterThan(H, 2 * e + 400)     // the patches below land in different tiles
        let patches = [
            CGRect(x: 96, y: 96, width: side, height: side),                    // first tile
            CGRect(x: e + 300, y: 600, width: side, height: side),              // second column
            CGRect(x: W - 100, y: e + 300, width: side, height: side),          // last column, second row
            CGRect(x: e - 32, y: 2 * e - 32, width: side, height: side),        // across a tile corner: four tiles
            CGRect(x: 400, y: H - 120, width: side, height: side),              // last row of tiles
            CGRect(x: W / 2, y: H - 70, width: side, height: side),             // last row, near the bottom edge
            CGRect(x: W - 70, y: H - 300, width: side, height: side),           // last row, last column
        ]
        var reference: [SIMD3<Double>] = []
        for p in patches { reference.append(Self.means(gpu.read(try await dev.tile(id, recipe: r, region: p)), count: side * side)) }
        // The test can only catch a red/blue swap if some patch has red and blue well apart.
        XCTAssertGreaterThan(reference.map { abs($0.x - $0.z) }.max() ?? 0, 0.1)

        for (format, name, tolerance) in [(ExportFormat.heif10, "a.heic", 0.02), (.jpeg, "a.jpg", 0.03)] {
            let out = dir.appendingPathComponent(name)
            try await ex.export(id, recipe: r, format: format, to: out)
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil)), 0, nil))
            for (p, want) in zip(patches, reference) {
                let got = try means(image, p)
                for c in 0..<3 { XCTAssertEqual(got[c], want[c], accuracy: tolerance, "\(name) patch \(p) channel \(c)") }
            }
        }
    }

    // MARK: destinations (plan 4B task 2)

    /// A flat HEIF in `space`, `w`×`h`, from components 0...1; needs no fixture.
    private func colourHEIF(_ rgb: [CGFloat], space: CFString = CGColorSpace.sRGB, w: Int, h: Int, in dir: URL) throws -> URL {
        let cs = try XCTUnwrap(CGColorSpace(name: space))
        let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.setFillColor(try XCTUnwrap(CGColor(colorSpace: cs, components: rgb + [1])))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let url = dir.appendingPathComponent("c-\(UUID().uuidString).heic")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, try XCTUnwrap(ctx.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }
    private func syntheticExporter(_ rgb: [CGFloat], space: CFString = CGColorSpace.sRGB, w: Int = 3000, h: Int = 2000) async throws -> (Exporter, UUID) {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: try colourHEIF(rgb, space: space, w: w, h: h, in: try temporaryDirectory())])
        return (Exporter(developer: try Developer(gpu: gpu, store: store), gpu: gpu), n.id)
    }
    private func readBack(_ url: URL) throws -> CGImage {
        try XCTUnwrap(CGImageSourceCreateImageAtIndex(try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil)), 0, nil))
    }
    func testWebIsSRGBJPEGAt2048() async throws {
        let (ex, id) = try await syntheticExporter([0.5, 0.4, 0.3]), out = try temporaryDirectory().appendingPathComponent("w.jpg")
        let r = try await ex.export(id, source: .processed, options: .web, to: out)
        let img = try readBack(out)
        XCTAssertEqual(img.colorSpace?.name, CGColorSpace.sRGB)
        XCTAssertEqual(max(img.width, img.height), 2048)
        XCTAssertEqual(r.size, CGSize(width: img.width, height: img.height))
        XCTAssertEqual(img.width, 2048); XCTAssertEqual(img.height, 1365, accuracy: 1)
    }
    func testPrintIsSixteenBitTIFF() async throws {
        let (ex, id) = try await syntheticExporter([0.5, 0.4, 0.3], w: 600, h: 400), out = try temporaryDirectory().appendingPathComponent("p.tif")
        let r = try await ex.export(id, source: .processed, options: .print, to: out)
        let img = try readBack(out)
        XCTAssertEqual(img.bitsPerComponent, 16)
        XCTAssertEqual(img.colorSpace?.name, CGColorSpace.displayP3)
        XCTAssertEqual(r.size, CGSize(width: 600, height: 400))
        XCTAssertEqual(r.outOfRange, 0)
    }
    func testAPortraitKeepsItsAspectAndLongEdge() async throws {
        let (ex, id) = try await syntheticExporter([0.5, 0.4, 0.3], w: 1200, h: 1800), out = try temporaryDirectory().appendingPathComponent("p.jpg")
        let r = try await ex.export(id, source: .processed, options: ExportOptions(space: .sRGB, format: .jpeg, longEdge: 900, fit: .keepHue), to: out)
        let img = try readBack(out)
        XCTAssertEqual(img.height, 900); XCTAssertEqual(img.width, 600)
        XCTAssertEqual(r.size, CGSize(width: 600, height: 900))
    }
    func testALongEdgeLargerThanTheSourceDoesNotUpscale() async throws {
        let (ex, id) = try await syntheticExporter([0.5, 0.4, 0.3], w: 600, h: 400), out = try temporaryDirectory().appendingPathComponent("s.jpg")
        let r = try await ex.export(id, source: .processed, options: .web, to: out)
        XCTAssertEqual(r.size, CGSize(width: 600, height: 400))
    }
    func testASaturatedFrameReportsOutOfRange() async throws {
        // Pure Display P3 green: well outside sRGB, inside P3.
        let (ex, id) = try await syntheticExporter([0, 1, 0], space: CGColorSpace.displayP3, w: 600, h: 400), dir = try temporaryDirectory()
        let web = try await ex.export(id, source: .processed, options: .web, to: dir.appendingPathComponent("a.jpg"))
        let wide = try await ex.export(id, source: .processed, options: .wideColour, to: dir.appendingPathComponent("a.heic"))
        XCTAssertGreaterThan(web.outOfRange, 0.5)
        XCTAssertLessThan(wide.outOfRange, web.outOfRange)
    }

    /// Plan 7B ruling 6: mattes given through `ExportOptions` reach every tile, under a turn and a straighten, as the editor's
    /// whole-frame render has them; the partial last row and column of tiles included.
    func testMattesInTheExportMatchTheEditorsRender() async throws {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        var subject = Mask(kind: .subject); subject.local.exposure = 1
        var r = Recipe.neutral; r.film.grain = 0; r.crop = Crop(quarterTurns: 1, straighten: 3); r.masks = [subject]
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: r, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: try colourHEIF([0.4, 0.35, 0.3], w: 2600, h: 1700, in: try temporaryDirectory())])
        let dev = try Developer(gpu: gpu, store: store)
        // The source's left half, at a tenth of its size.
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: 260, height: 170, mipmapped: false)
        d.storageMode = .shared
        let matte = try XCTUnwrap(gpu.device.makeTexture(descriptor: d))
        var px = [Float16](repeating: 0, count: 260 * 170)
        for y in 0..<170 { for x in 0..<130 { px[y * 260 + x] = 1 } }
        px.withUnsafeBytes { matte.replace(region: MTLRegionMake2D(0, 0, 260, 170), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: 520) }
        let mattes = MaskMattes(subject: matte)

        let out = try temporaryDirectory().appendingPathComponent("m.tif")
        var options = ExportOptions.print; options.mattes = mattes
        try await Exporter(developer: dev, gpu: gpu).export(n.id, source: .processed, options: options, to: out)
        let image = try readBack(out), W = image.width, H = image.height, e = Exporter.tileEdge
        XCTAssertGreaterThan(H, 2 * e); XCTAssertGreaterThan(W, e)
        XCTAssertNotEqual(W % e, 0); XCTAssertNotEqual(H % e, 0)

        let open = try await dev.open(n.id, source: .processed, longEdge: 2600)
        let editor = gpu.read(try dev.render(open, recipe: r, mattes: mattes))
        var plainRecipe = r; plainRecipe.masks = []
        let plain = gpu.read(try dev.render(open, recipe: plainRecipe))
        func mean(_ rgba: [Float], _ p: CGRect) -> SIMD3<Double> {
            var sum = SIMD3<Double>()
            for y in Int(p.minY)..<Int(p.maxY) { for x in Int(p.minX)..<Int(p.maxX) {
                let i = (y * W + x) * 4; sum += SIMD3(Double(rgba[i]), Double(rgba[i + 1]), Double(rgba[i + 2]))
            } }
            return sum / Double(p.width * p.height)
        }
        XCTAssertEqual(editor.count, W * H * 4)
        let side = 32.0, w = Double(W), h = Double(H)
        let patches = [CGRect(x: w / 2, y: 200, width: side, height: side), CGRect(x: w / 2, y: h - 200, width: side, height: side),
                       CGRect(x: w - 60, y: h - 60, width: side, height: side),            // the partial bottom-right tile
                       CGRect(x: 300, y: Double(e) + 100, width: side, height: side), CGRect(x: w - 200, y: 2 * Double(e) + 50, width: side, height: side)]
        var lifted = 0, untouched = 0
        for p in patches {
            let want = mean(editor, p), got = try means(image, p), before = mean(plain, p)
            for c in 0..<3 { XCTAssertEqual(got[c], want[c], accuracy: 0.01, "patch \(p) channel \(c)") }
            if want.y > before.y + 0.05 { lifted += 1 } else if abs(want.y - before.y) < 1e-3 { untouched += 1 }
        }
        XCTAssertGreaterThan(lifted, 0, "the matte selects some patches"); XCTAssertGreaterThan(untouched, 0, "and not others")
    }
}
final class Counter: @unchecked Sendable {   // test-only; guarded by the lock
    private let lock = NSLock(); private(set) var calls = 0, lastDone = 0, lastTotal = 0
    func add(_ d: Int, _ t: Int) { lock.lock(); calls += 1; lastDone = d; lastTotal = t; lock.unlock() }
}
